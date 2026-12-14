import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/features/road_view/fresh_road/fresh_lane_display.dart';
import 'package:kovalink/src/features/road_view/fresh_road/fresh_road_painter.dart';
import 'package:kovalink/src/models/road_scene.dart';

ScenePoint pt(double x, [double y = 1.8]) =>
    ScenePoint(forwardMeters: x, leftMeters: y);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'rear extension preserves every raw point and nearest lateral position',
    () {
      final raw = [pt(0), pt(4, 1.9), pt(20, 4)];
      final out = freshLaneDisplayPoints(raw);
      expect(raw.length, 3);
      expect(out.first.forwardMeters, -12);
      expect(out.first.leftMeters, 1.8);
      for (var i = 0; i < raw.length; i++) {
        expect(identical(out[i + 1], raw[i]), isTrue);
      }
      expect(freshLaneDisplayPoints(out), same(out));
    },
  );
  test('no invented lines across absent invalid or unordered input', () {
    for (final raw in <List<ScenePoint>>[
      [],
      [pt(0)],
      [pt(0), pt(0)],
      [pt(2), pt(1)],
      [pt(double.nan), pt(2)],
      [pt(0), pt(2, double.infinity)],
      [pt(-20), pt(0)],
    ]) {
      expect(freshLaneDisplayPoints(raw), same(raw));
    }
  });
  test('all lanes including distant starts extend and retain height', () {
    for (final x in [5.0, 6.0, 20.0, 100.0]) {
      final first = ScenePoint(forwardMeters: x, leftMeters: 5.4, upMeters: .7);
      final raw = [
        first,
        ScenePoint(forwardMeters: x + 8, leftMeters: 5.5, upMeters: .8),
      ];
      final out = freshLaneDisplayPoints(raw);
      expect(out.first.forwardMeters, -12);
      expect(out.first.leftMeters, 5.4);
      expect(out.first.upMeters, .7);
      expect(out[1], same(first));
      expect(raw.length, 2);
    }
    final already = [pt(-12), pt(0)];
    expect(freshLaneDisplayPoints(already), same(already));
    final invalid = [
      ScenePoint(forwardMeters: 0, leftMeters: 1, upMeters: double.nan),
      pt(8),
    ];
    expect(freshLaneDisplayPoints(invalid), same(invalid));
  });
  test('partly rear observed lane keeps its existing points', () {
    final raw = [pt(-4, -1.8), pt(2, -1.6)];
    final out = freshLaneDisplayPoints(raw);
    expect(out.first.forwardMeters, -12);
    expect(out.first.leftMeters, -1.8);
    expect(out.skip(1), orderedEquals(raw));
  });
  for (final night in [false, true]) {
    for (final style in LaneLineStyle.values) {
      test(
        'render rear extension $night $style without raw mutation',
        () async {
          final left = [pt(0), pt(8, 1.8), pt(40, 5)];
          final right = [pt(0, -1.8), pt(8, -1.8), pt(40, 1.4)];
          final scene = RoadScene(
            monotonicTimeNanos: 1,
            speedMps: 10,
            setSpeedMps: 10,
            steeringAngleDegrees: 0,
            engaged: true,
            plannedPath: const [],
            leftLane: left,
            rightLane: right,
            objects: const [],
            laneLines: [
              LaneLine(points: left, style: style),
              LaneLine(points: right, style: style),
            ],
          );
          final recorder = ui.PictureRecorder();
          FreshRoadPainter(
            scene: scene,
            night: night,
          ).paint(Canvas(recorder), const Size(540, 960));
          final picture = recorder.endRecording();
          final image = await picture.toImage(540, 960);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          expect(data, isNotNull);
          expect(left.first.forwardMeters, 0);
          expect(right.length, 3);
          final dir = Platform.environment['KOVA_SHOT_DIR'];
          if (dir != null) {
            final f = File(
              '$dir/rear-${night ? 'night' : 'day'}-${style.name}.png',
            );
            f.parent.createSync(recursive: true);
            f.writeAsBytesSync(data!.buffer.asUint8List());
          }
          image.dispose();
          picture.dispose();
        },
      );
    }
  }
}
