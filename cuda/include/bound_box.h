#pragma once

#include <concepts>
#include <ray.h>

#include <interval.h>

template <std::floating_point T> class BoundingBox {

private:
  Interval<T> x, y, z;

  [[nodiscard]] __host__ __device__ static constexpr T smaller(T a,
                                                               T b) noexcept {
    return a < b ? a : b;
  }

  [[nodiscard]] __host__ __device__ static constexpr T larger(T a,
                                                              T b) noexcept {
    return a > b ? a : b;
  }

  // Give flat triangles nonzero depth.
  __host__ __device__ constexpr void pad(T delta) noexcept {
    Interval<T> *axes[3] = {&x, &y, &z};
    for (auto *axis : axes) {
      if (axis->size() < delta) {
        axis->minimum -= delta / T{2};
        axis->maximum += delta / T{2};
      }
    }
  }

public:
  __host__ __device__ constexpr BoundingBox<T>() noexcept {}

  __host__ __device__ constexpr BoundingBox<T>(const Interval<T> &x,
                                               const Interval<T> &y,
                                               const Interval<T> &z) noexcept
      : x(x), y(y), z(z) {}

  __host__ __device__ constexpr BoundingBox<T>(const point3<T> p1,
                                               const point3<T> p2) noexcept {
    // p1 and p2 are extrema for the bounding box

    x = (p1.x() <= p2.x()) ? Interval(p1.x(), p2.x())
                           : Interval(p2.x(), p1.x());
    y = (p1.y() <= p2.y()) ? Interval(p1.y(), p2.y())
                           : Interval(p2.y(), p1.y());
    z = (p1.z() <= p2.z()) ? Interval(p1.z(), p2.z())
                           : Interval(p2.z(), p1.z());
  }

  __host__ __device__ constexpr BoundingBox(const point3<T> &p1,
                                            const point3<T> &p2,
                                            const point3<T> &p3) noexcept
      : x(smaller(smaller(p1.x(), p2.x()), p3.x()),
          larger(larger(p1.x(), p2.x()), p3.x())),
        y(smaller(smaller(p1.y(), p2.y()), p3.y()),
          larger(larger(p1.y(), p2.y()), p3.y())),
        z(smaller(smaller(p1.z(), p2.z()), p3.z()),
          larger(larger(p1.z(), p2.z()), p3.z())) {
    pad(T(1e-4));
  }

  __host__
      __device__ constexpr BoundingBox<T>(const BoundingBox<T> box1,
                                          const BoundingBox<T> box2) noexcept {
    x = Interval(box1.x_axis(), box2.x_axis());
    y = Interval(box1.y_axis(), box2.y_axis());
    z = Interval(box1.z_axis(), box2.z_axis());
  }

  __host__ __device__ constexpr BoundingBox(const BoundingBox<T> &box,
                                            const point3<T> &point) noexcept
      : x(smaller(box.x.min(), point.x()), larger(box.x.max(), point.x())),
        y(smaller(box.y.min(), point.y()), larger(box.y.max(), point.y())),
        z(smaller(box.z.min(), point.z()), larger(box.z.max(), point.z())) {}

  __host__ __device__ constexpr BoundingBox(const point3<T> &point,
                                            const BoundingBox<T> &box) noexcept
      : BoundingBox(box, point) {}

  __host__ __device__ constexpr const Interval<T> &
  get_axis(int n) const noexcept {
    if (n == 1)
      return y;
    if (n == 2)
      return z;
    return x;
  }

  [[nodiscard]] __host__ __device__ constexpr const Interval<T> &
  x_axis() const noexcept {
    return x;
  }

  [[nodiscard]] __host__ __device__ constexpr const Interval<T> &
  y_axis() const noexcept {
    return y;
  }

  [[nodiscard]] __host__ __device__ constexpr const Interval<T> &
  z_axis() const noexcept {
    return z;
  }

  [[nodiscard]] __host__ __device__ constexpr const point3<T>
  centroid() const noexcept {
    return point3<T>(x.mid(), y.mid(), z.mid());
  }

  [[nodiscard]] __host__ __device__ constexpr const T
  surface_area() const noexcept {

    T front = x.size() * y.size();
    T back = front;

    T bottom = x.size() * z.size();
    T top = bottom;

    T side = y.size() * z.size();
    T second_side = side;

    return front + back + bottom + top + side + second_side;
  }

  [[nodiscard]] __host__ __device__ constexpr int longest_axis() const {

    if (x.size() > y.size()) {
      return x.size() > z.size() ? 0 : 2;
    }

    return y.size() > z.size() ? 1 : 2;
  }

  [[nodiscard]] __host__ __device__ constexpr T
  minimum(int axis) const noexcept {
    assert(axis >= 0 && axis < 3);
    return get_axis(axis).min();
  }

  [[nodiscard]] __host__ __device__ constexpr T
  maximum(int axis) const noexcept {
    assert(axis >= 0 && axis < 3);
    return get_axis(axis).max();
  }

  [[nodiscard]] __host__ __device__ constexpr T
  extent(int axis) const noexcept {
    return maximum(axis) - minimum(axis);
  }

  __host__ __device__ constexpr bool
  hit(const Ray<T> &ray, Interval<T> interval,
      const vec3<T> axis_direction_inv) const noexcept {

    for (int axis = 0; axis < 3; axis++) {
      const Interval<T> &a = get_axis(axis);

      const T origin = ray.origin()[axis];
      const T direction = ray.direction()[axis];

      // need to check direction not 0 because later dividing by 0
      if (direction == T{0}) {
        // if outside of the interval, will never reach the box since direction
        // is 0
        if (!a.contains(origin)) {
          return false;
        }

        // if inside the bounding box for this axis, need to check all others
        continue;
      }

      T t0 = (a.min() - origin) * axis_direction_inv[axis];
      T t1 = (a.max() - origin) * axis_direction_inv[axis];

      // lower bound can only increase, upper bound can only decrease
      interval.minimum = larger(interval.min(), smaller(t0, t1));
      interval.maximum = smaller(interval.max(), larger(t0, t1));

      if (interval.maximum < interval.minimum)
        return false;
    }

    return interval.maximum >= interval.minimum;
  }

  [[nodiscard]] __host__ __device__ static constexpr BoundingBox<T>
  empty() noexcept {
    return BoundingBox<T>(Interval<T>::empty(), Interval<T>::empty(),
                          Interval<T>::empty());
  }

  [[nodiscard]] __host__ __device__ static constexpr BoundingBox<T>
  universe() noexcept {
    return BoundingBox<T>(Interval<T>::universe(), Interval<T>::universe(),
                          Interval<T>::universe());
  }
};
