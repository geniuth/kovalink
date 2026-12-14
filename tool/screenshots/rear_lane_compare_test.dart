import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/features/road_view/fresh_road/fresh_road_painter.dart';
import 'package:kovalink/src/features/road_view/scene3d/road_world_painter.dart';
import 'package:kovalink/src/models/road_scene.dart';
import 'rear_lane_baseline_1214.dart';

Future<ui.Image> render(CustomPainter painter, Size size) async {
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), size);
  final picture = recorder.endRecording();
  final image = await picture.toImage(size.width.toInt(), size.height.toInt());
  picture.dispose();
  return image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final size in [const Size(540, 960), const Size(960, 540)]) {
    for (final night in [false, true]) {
      for (final style in [
        LaneLineStyle.solid,
        LaneLineStyle.dashed,
        LaneLineStyle.doubleSolid,
      ]) {
        for (final odo in [0.0, 7.99, 8.01, double.nan]) {
          test('comparison $size $night $style $odo', () async {
            final lines = [
              for (final y in [-1.8, 1.8])
                LaneLine(
                  style: style,
                  points: [
                    ScenePoint(forwardMeters: 0, leftMeters: y),
                    ScenePoint(forwardMeters: 8, leftMeters: y + .3),
                    ScenePoint(forwardMeters: 40, leftMeters: y + 5),
                  ],
                ),
            ];
            RoadScene scene(List<LaneLine> lanes) => RoadScene(
              monotonicTimeNanos: 1,
              speedMps: 10,
              setSpeedMps: 10,
              steeringAngleDegrees: 0,
              engaged: true,
              plannedPath: const [],
              leftLane: const [],
              rightLane: const [],
              objects: const [],
              laneLines: lanes,
              odometerMeters: odo,
            );
            for (final mode in ['normal', 'empty', 'hidden', 'transparent']) {
              final raw = scene(
                mode == 'empty'
                    ? []
                    : mode == 'transparent'
                    ? [
                        for (final line in lines)
                          line.withGeometry(line.points, fade: 0),
                      ]
                    : lines,
              );
              final layers = SceneLayers(lanes: mode != 'hidden');
              final before = await render(
                BaselineRoadPainter(scene: raw, night: night, layers: layers),
                size,
              );
              final after = await render(
                FreshRoadPainter(scene: raw, night: night, layers: layers),
                size,
              );
              final a = (await before.toByteData())!.buffer.asUint8List();
              final b = (await after.toByteData())!.buffer.asUint8List();
              if (mode != 'normal') {
                expect(b, orderedEquals(a), reason: 'no invented lanes $mode');
              } else {
                expect(
                  b,
                  isNot(orderedEquals(a)),
                  reason: 'rear lane paint visible',
                );
                // Upper half contains the measured forward lane. Dash phase and
                // forward geometry must remain byte-identical away from join.
                final upper =
                    size.width.toInt() * (size.height * .65).floor() * 4;
                expect(b.sublist(0, upper), orderedEquals(a.sublist(0, upper)));
                if (odo == 0 && style == LaneLineStyle.solid) {
                  final dir =
                      Platform.environment['KOVA_SHOT_DIR'] ??
                      'build/rear-compare';
                  for (final item in [('before', before), ('after', after)]) {
                    final data = await item.$2.toByteData(
                      format: ui.ImageByteFormat.png,
                    );
                    final f = File(
                      '$dir/${size.width.toInt()}-${night ? 'night' : 'day'}-${item.$1}.png',
                    );
                    f.parent.createSync(recursive: true);
                    f.writeAsBytesSync(data!.buffer.asUint8List());
                  }
                }
              }
              before.dispose();
              after.dispose();
            }
          });
        }
      }
    }
  }
}
