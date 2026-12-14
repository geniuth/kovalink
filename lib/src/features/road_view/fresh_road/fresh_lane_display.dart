import '../../../models/road_scene.dart';

/// Cosmetic rear continuation of an observed near-ego lane, not a rear
/// detection or a control input. Keep every observed point unchanged.
/// Holding the nearest lateral position avoids inventing curvature behind ego.
/// Policy: extend only lines starting within 5m ahead, down to -12m.
/// This is display decoration, not an estimate of unseen lane geometry.
List<ScenePoint> freshLaneDisplayPoints(List<ScenePoint> points) {
  if (points.length < 2) return points;
  final first = points.first;
  bool valid(ScenePoint p) =>
      p.forwardMeters.isFinite && p.leftMeters.isFinite && p.upMeters.isFinite;
  if (!valid(first) || first.forwardMeters <= -12 || first.forwardMeters > 5) {
    return points;
  }
  for (var i = 1; i < points.length; i++) {
    if (!valid(points[i]) ||
        points[i].forwardMeters <= points[i - 1].forwardMeters) {
      return points;
    }
  }
  return [
    ScenePoint(
      forwardMeters: -12,
      leftMeters: first.leftMeters,
      upMeters: first.upMeters,
    ),
    ...points,
  ];
}
