import 'dart:math' as math;

class Point2 {
  const Point2(this.dx, this.dy);
  final double dx, dy;
  static const zero = Point2(0, 0);
  Point2 operator +(Point2 b) => Point2(dx + b.dx, dy + b.dy);
  Point2 operator -(Point2 b) => Point2(dx - b.dx, dy - b.dy);
  Point2 operator *(double s) => Point2(dx * s, dy * s);
  Point2 operator /(double s) => Point2(dx / s, dy / s);
  double get distanceSquared => dx * dx + dy * dy;
  double get distance => math.sqrt(distanceSquared);
  @override
  bool operator ==(Object other) =>
      other is Point2 && dx == other.dx && dy == other.dy;
  @override
  int get hashCode => Object.hash(dx, dy);
}

class Bounds2 {
  const Bounds2.fromLTRB(this.left, this.top, this.right, this.bottom);
  final double left, top, right, bottom;
  double get width => right - left;
  double get height => bottom - top;
  bool overlaps(Bounds2 b) =>
      left < b.right && b.left < right && top < b.bottom && b.top < bottom;
}
