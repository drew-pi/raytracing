#!/usr/bin/env python3
"""Smoke-test or benchmark the real-scene CPU/CUDA grid sequentially."""

import argparse
import csv
import hashlib
import json
import math
import shutil
import statistics
import subprocess
import sys
import time
from datetime import datetime, timezone
from itertools import product
from pathlib import Path

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "benchmark-results"
BACKENDS = ("cpu", "cuda")
PRECISIONS = ("float", "double")
RATIOS = (0.5, 1, 2, 4, 8)
LEAVES = (1, 3, 6)
TIMES = (
    "scene_ms",
    "prepare_ms",
    "build_ms",
    "export_ms",
    "upload_ms",
    "render_ms",
    "readback_ms",
)
CPU_FLAGS = "-O3 -DNDEBUG -march=native -fno-math-errno -fno-trapping-math"


def config_id(backend, precision, ratio, leaf):
    return f"{backend}-{precision}-ratio-{ratio:g}-leaf-{leaf}"


def cases():
    # The first double/default trial doubles as the reference (no extra render).
    references = [(backend, "double", 2, 3) for backend in BACKENDS]
    return references + [
        case
        for case in product(BACKENDS, PRECISIONS, RATIOS, LEAVES)
        if case not in references
    ]


def write_json(path, value):
    temp = path.with_suffix(path.suffix + ".tmp")
    temp.write_text(json.dumps(value, indent=2, allow_nan=False) + "\n")
    temp.replace(path)


def read_json(path):
    return json.loads(path.read_text())


def invoke(command, log, timeout):
    start = time.monotonic()
    with log.open("w") as stderr:
        try:
            proc = subprocess.run(
                command,
                cwd=ROOT,
                text=True,
                errors="replace",
                stdout=subprocess.PIPE,
                stderr=stderr,
                timeout=timeout,
            )
        except (OSError, subprocess.TimeoutExpired) as exc:
            stderr.write(f"\n{exc}\n")
            return None, str(exc), time.monotonic() - start
    elapsed = time.monotonic() - start
    if proc.returncode:
        with log.open("a") as stderr:
            stderr.write(proc.stdout)
        return None, f"exit status {proc.returncode}; see {log.name}", elapsed
    return proc.stdout, None, elapsed


def build_variants(args, output):
    builds = output / "build-logs"
    builds.mkdir(exist_ok=True)
    variants = {}
    compiler = shutil.which(args.cxx) or args.cxx
    for backend, precision in product(BACKENDS, PRECISIONS):
        variant = f"{backend}-{precision}"
        # Changing a compiler in an existing CMake cache can reset Release and precision.
        settings = [compiler, CPU_FLAGS] if backend == "cpu" else [
            compiler, shutil.which("nvcc"), args.cuda_arch, args.cuda_host_compiler]
        signature = hashlib.sha256(json.dumps(settings).encode()).hexdigest()[:12]
        directory = ROOT / "build" / "grid" / f"{variant}-{signature}"
        target = f"raytracer_grid_{backend}"
        configure = [
            "cmake",
            "-S",
            str(ROOT / backend),
            "-B",
            str(directory),
            "-DCMAKE_BUILD_TYPE=Release",
            f"-DRAYTRACER_GRID_PRECISION={precision}",
            f"-DCMAKE_CXX_COMPILER={compiler}",
        ]
        if backend == "cpu":
            configure += [
                "-DCMAKE_INTERPROCEDURAL_OPTIMIZATION=ON",
                f"-DCMAKE_CXX_FLAGS_RELEASE={CPU_FLAGS}",
            ]
        else:
            configure += [
                f"-DCMAKE_CUDA_ARCHITECTURES={args.cuda_arch}",
                "-DCMAKE_CUDA_FLAGS_RELEASE=-O3 -DNDEBUG",
            ]
            if args.cuda_host_compiler:
                configure += [f"-DCMAKE_CUDA_HOST_COMPILER={args.cuda_host_compiler}"]
        compile_cmd = [
            "cmake",
            "--build",
            str(directory),
            "--config",
            "Release",
            "--target",
            target,
            "--parallel",
        ]
        entry = {"commands": [configure, compile_cmd]}
        for stage, command in (("configure", configure), ("build", compile_cmd)):
            log = builds / f"{variant}-{stage}.log"
            stdout, error, _ = invoke(command, log, args.timeout)
            if stdout:
                with log.open("a") as file:
                    file.write(stdout)
            if error:
                entry["error"] = f"{stage}: {error}"
                break
        else:
            executable = directory / target
            if not executable.is_file():
                entry["error"] = f"Missing executable: {executable}"
            else:
                with executable.open("rb") as binary:
                    entry.update(
                        executable=str(executable),
                        sha256=hashlib.file_digest(binary, "sha256").hexdigest(),
                    )
        variants[variant] = entry
        print(f"Build {variant}: {entry.get('error', 'OK')}", flush=True)
    return variants


def trial_command(executable, ratio, leaf, workload):
    return [
        executable,
        "--root",
        str(ROOT),
        "--width",
        str(workload["width"]),
        "--samples",
        str(workload["samples"]),
        "--sah-ratio",
        str(ratio),
        "--leaf-threshold",
        str(leaf),
    ]


def relative_delta(actual, reference):
    return [abs(a - b) / max(abs(b), 1.0) for a, b in zip(actual, reference)]


def validate(data, precision, workload):
    for key in TIMES:
        if not math.isfinite(data[key]) or data[key] < 0:
            raise ValueError(f"invalid {key}")
    if (
        data["precision"] != precision
        or data["width"] != workload["width"]
        or data["height"] != max(1, workload["width"] * 3 // 4)
        or data["samples"] != workload["samples"]
    ):
        raise ValueError("trial workload or precision mismatch")
    if (
        not data["finite_pixels"]
        or len(data["checksum"]) != 3
        or not all(math.isfinite(c) and c > 0 for c in data["checksum"])
    ):
        raise ValueError("invalid RGB checksum or non-finite pixels")
    diag = data["diagnostics"]
    if diag["overflow_pixels"]:
        raise ValueError(f"CUDA traversal overflow in {diag['overflow_pixels']} pixels")
    if diag["nodes"] < 1 or not diag["leaf_sizes"] or diag["bvh_bytes"] < 1:
        raise ValueError("missing BVH statistics")
    bounces = diag["bounces"]
    if (
        not bounces
        or bounces[0]["rays"] != data["width"] * data["height"] * data["samples"]
        or any(
            b["rays"] < 0 or b["box_tests"] < b["rays"] or b["triangle_tests"] < 0
            for b in bounces
        )
    ):
        raise ValueError("invalid traversal counters")
    diag["totals"] = {
        key: sum(b[key] for b in bounces)
        for key in ("rays", "box_tests", "triangle_tests")
    }
    for b in [*bounces, diag["totals"]]:
        for key in ("box_tests", "triangle_tests"):
            b[f"{key}_per_ray"] = b[key] / b["rays"] if b["rays"] else None


def execute_trial(variant, case, index, folder, manifest, args):
    backend, precision, ratio, leaf = case
    path = folder / f"trial-{index:02}.json"
    if path.exists():
        previous = read_json(path)
        if previous["status"] == "pass":
            return previous
    record = {
        "backend": backend,
        "precision": precision,
        "sah_ratio": ratio,
        "leaf_threshold": leaf,
        "bins": 16,
        "cpu_workers": 16 if backend == "cpu" else None,
        "workload": manifest["workload"],
        "trial": index,
    }
    if "error" in variant:
        record.update(
            status="fail", error=variant["error"], build_commands=variant["commands"]
        )
    else:
        command = trial_command(
            variant["executable"], ratio, leaf, manifest["workload"]
        )
        record["command"] = command
        log = path.with_suffix(".log")
        stdout, error, seconds = invoke(command, log, args.timeout)
        record["wall_ms"] = seconds * 1000
        try:
            if error:
                raise ValueError(error)
            data = json.loads(stdout)
            json.dumps(data, allow_nan=False)
            record.update(data)
            validate(data, precision, manifest["workload"])
            reference = manifest["references"].get(backend)
            if case == (backend, "double", 2, 3) and index == 1 and reference is None:
                reference = data["checksum"]
            if reference is None:
                raise ValueError("double/default reference failed")
            delta = relative_delta(data["checksum"], reference)
            record["checksum_relative_delta"] = delta
            if max(delta) > manifest["tolerance"]:
                raise ValueError(
                    f"checksum outside tolerance: largest channel delta {max(delta):.3%}"
                )
            record["status"] = "pass"
        except (ValueError, TypeError, KeyError) as exc:
            record.update(status="fail", error=str(exc))
            if stdout:
                with log.open("a") as file:
                    file.write(stdout)
        if log.stat().st_size == 0:
            log.unlink()
    write_json(path, record)
    return record


def summarize(records):
    passed = [r for r in records if r["status"] == "pass"]
    result = {
        "status": "pass" if len(passed) == len(records) else "fail",
        "passed_trials": len(passed),
        "trials": len(records),
    }
    if passed:
        for key in (*TIMES, "wall_ms"):
            values = [r[key] for r in passed]
            result[key] = dict(
                min=min(values),
                median=statistics.median(values),
                average=statistics.mean(values),
                max=max(values),
            )
        result["checksum_average"] = [
            statistics.mean(channel)
            for channel in zip(*(r["checksum"] for r in passed))
        ]
    return result


def save_summaries(output, summaries):
    rows = []
    for (backend, precision, ratio, leaf), summary in summaries.items():
        identifier = config_id(backend, precision, ratio, leaf)
        peer = summaries.get(
            ("cuda" if backend == "cpu" else "cpu", precision, ratio, leaf), {}
        )
        if summary["status"] == peer.get("status") == "pass":
            cpu, cuda = (summary, peer) if backend == "cpu" else (peer, summary)
            summary["cpu_cuda_checksum_relative_delta"] = relative_delta(
                cuda["checksum_average"], cpu["checksum_average"]
            )
        write_json(output / "configurations" / identifier / "summary.json", summary)
        row = dict(
            configuration=identifier,
            backend=backend,
            precision=precision,
            sah_ratio=ratio,
            leaf_threshold=leaf,
            bins=16,
            status=summary["status"],
            passed_trials=summary["passed_trials"],
        )
        for stage in (*TIMES, "wall_ms"):
            for stat in ("min", "median", "average", "max"):
                row[f"{stage}_{stat}"] = summary.get(stage, {}).get(stat)
        for channel, delta in zip(
            "rgb", summary.get("cpu_cuda_checksum_relative_delta", [None] * 3)
        ):
            row[f"cpu_cuda_checksum_delta_{channel}"] = delta
        rows.append(row)
    with (output / "summary.csv").open("w", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


def profile(output, manifest, summaries, args):
    candidates = sorted(
        (s["render_ms"]["median"], case)
        for case, s in summaries.items()
        if case[0] == "cuda" and s["status"] == "pass"
    )
    captures = []
    ncu = shutil.which("ncu")
    if not ncu:
        return [{"status": "fail", "error": "ncu not found on PATH"}]
    for median, case in dict.fromkeys(candidates[:2] + candidates[-2:]):
        backend, precision, ratio, leaf = case
        identifier = config_id(*case)
        folder = output / "configurations" / identifier
        report = folder / "profile.ncu-rep"
        entry = dict(
            configuration=identifier,
            median_render_ms=median,
            report=str(report.relative_to(output)),
        )
        if not report.exists():
            cmd = [
                ncu,
                "--kernel-name",
                "regex:grid_render_kernel",
                "--launch-count",
                "1",
                "--section",
                "LaunchStats",
                "--section",
                "Occupancy",
                "--section",
                "MemoryWorkloadAnalysis",
                "--section",
                "WarpStateStats",
                "--export",
                str(report.with_suffix("")),
                "--force-overwrite",
            ]
            variant = manifest["builds"][f"{backend}-{precision}"]
            cmd += trial_command(
                variant["executable"], ratio, leaf, manifest["workload"]
            )
            log = folder / "profile.log"
            stdout, error, seconds = invoke(cmd, log, args.timeout)
            if stdout:
                with log.open("a") as file:
                    file.write(stdout)
            entry.update(command=cmd, wall_seconds=seconds)
            if error or not report.is_file():
                entry.update(
                    status="fail", error=error or "Nsight did not produce a report"
                )
                report.unlink(missing_ok=True)
        entry.setdefault("status", "pass")
        if entry["status"] == "pass" and not (folder / "profile-details.csv").is_file():
            log = folder / "profile-import.log"
            stdout, error, _ = invoke(
                [ncu, "--import", str(report), "--page", "details", "--csv"],
                log,
                args.timeout,
            )
            if stdout and not error:
                (folder / "profile-details.csv").write_text(stdout)
            else:
                entry["details_error"] = error or "No Nsight details exported"
        captures.append(entry)
        print(f"Nsight {identifier}: {entry['status']}", flush=True)
    return captures


def parse_args():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("smoke", "run"))
    parser.add_argument("--width", type=int, help="default: smoke 160, full 2400")
    parser.add_argument("--samples", type=int, help="default: smoke 1, full 768")
    parser.add_argument(
        "--tolerance",
        type=float,
        default=0.01,
        help="per-channel relative tolerance (default: 0.01)",
    )
    parser.add_argument("--timeout", type=int, default=1800, help="seconds per command")
    parser.add_argument("--cxx", default="g++")
    parser.add_argument("--cuda-arch", default="86")
    parser.add_argument(
        "--cuda-host-compiler",
        help="compatible compiler for nvcc, e.g. /usr/bin/g++-12",
    )
    parser.add_argument(
        "--smoke-results",
        type=Path,
        help="passing smoke folder (default: most recent passing smoke)",
    )
    parser.add_argument("--resume", type=Path, help="previous full run folder")
    parser.add_argument("--no-nsight", action="store_true")
    args = parser.parse_args()
    if (
        not math.isfinite(args.tolerance)
        or args.tolerance < 0
        or args.timeout <= 0
        or any(x is not None and x <= 0 for x in (args.width, args.samples))
    ):
        parser.error("invalid workload, tolerance, or timeout")
    return args


def main():
    args = parse_args()
    smoke = args.mode == "smoke"
    trials = 1 if smoke else 5
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S.%fZ")
    output = (
        args.resume.resolve() if args.resume else RESULTS / f"grid-{args.mode}-{stamp}"
    )
    if args.resume and (
        output.parent != RESULTS or not (output / "manifest.json").is_file()
    ):
        raise ValueError(
            "--resume must point to a previous run under benchmark-results"
        )
    old = read_json(output / "manifest.json") if args.resume else None
    asset = ROOT / "assets" / "xyzrgb_dragon.ply"
    stat = asset.stat()
    asset_identity = {
        "path": str(asset.relative_to(ROOT)),
        "bytes": stat.st_size,
        "mtime_ns": stat.st_mtime_ns,
    }
    if old and (old["mode"] != args.mode or old["asset"] != asset_identity):
        raise ValueError(
            "cannot resume a different run or after changing the scene asset"
        )
    workload = {
        "scene": "create_real_scene",
        "width": args.width or (160 if smoke else 2400),
        "samples": args.samples or (1 if smoke else 768),
    }
    if old:
        for arg in ("width", "samples"):
            if getattr(args, arg) is not None and old["workload"][arg] != workload[arg]:
                raise ValueError(f"cannot change {arg} when resuming")
        workload = old["workload"]
    if not args.resume:
        output.mkdir(parents=True)
    print(f"Results: {output}", flush=True)
    variants = build_variants(args, output)
    hashes = {key: value.get("sha256") for key, value in variants.items()}
    if old and hashes != old["binary_hashes"]:
        raise ValueError(
            "cannot resume with different binaries; run smoke again and start a new sweep"
        )
    if not smoke and not old:
        smoke_paths = (
            [args.smoke_results]
            if args.smoke_results
            else sorted(RESULTS.glob("grid-smoke-*"), reverse=True)
        )
        for path in smoke_paths:
            candidate = path / "manifest.json"
            if candidate.is_file():
                check = read_json(candidate)
                if (
                    check.get("mode") == "smoke"
                    and check.get("status") == "pass"
                    and check.get("binary_hashes") == hashes
                    and check.get("asset") == asset_identity
                ):
                    break
        else:
            raise ValueError(
                "no passing smoke for these four binaries and scene asset; run smoke first"
            )
    manifest = dict(
        mode=args.mode,
        status="running",
        workload=workload,
        asset=asset_identity,
        tolerance=old["tolerance"] if old else args.tolerance,
        trials=trials,
        bins=16,
        cpu_workers=16,
        diagnostics_in_render_timing=True,
        checksum="sum of linear RGB values per channel, accumulated in double",
        builds=variants,
        binary_hashes=hashes,
        references=old["references"] if old else {},
    )
    path = output / "manifest.json"
    write_json(path, manifest)
    summaries = {}
    for number, case in enumerate(cases(), 1):
        identifier = config_id(*case)
        folder = output / "configurations" / identifier
        folder.mkdir(parents=True, exist_ok=True)
        backend, precision, ratio, leaf = case
        records = []
        for i in range(1, trials + 1):
            record = execute_trial(
                variants[f"{backend}-{precision}"], case, i, folder, manifest, args
            )
            records.append(record)
            if (
                i == 1
                and case == (backend, "double", 2, 3)
                and record["status"] == "pass"
            ):
                manifest["references"][backend] = record["checksum"]
                write_json(path, manifest)
            detail = record.get("error", "")
            print(
                f"[{number:02}/60] {identifier} trial {i}/{trials}: {record['status']} {detail}",
                flush=True,
            )
        summaries[case] = summarize(records)
        write_json(folder / "summary.json", summaries[case])
    save_summaries(output, summaries)
    rankings = {}
    for stage in ("build_ms", "render_ms", "wall_ms"):
        for backend in BACKENDS:
            ranks = sorted((s[stage]["median"], config_id(*case))
                           for case, s in summaries.items()
                           if case[0] == backend and s["status"] == "pass")
            rankings[f"{backend}_{stage}"] = [dict(configuration=name, median_ms=value)
                                             for value, name in ranks]
    write_json(output / "rankings.json", rankings)
    manifest["passed_configurations"] = sum(
        s["status"] == "pass" for s in summaries.values()
    )
    manifest["status"] = "pass" if manifest["passed_configurations"] == 60 else "fail"
    write_json(path, manifest)
    if not smoke and not args.no_nsight:
        write_json(output / "nsight.json", profile(output, manifest, summaries, args))
    print(
        f"{manifest['passed_configurations']}/60 configurations passed: {output / 'summary.csv'}"
    )
    return 0 if manifest["status"] == "pass" else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError) as error:
        sys.exit(f"Grid search: {error}")
