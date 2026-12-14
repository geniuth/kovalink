import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/features/road_view/fresh_road/fresh_road_painter.dart';
import 'package:kovalink/src/features/road_view/scene3d/road_world_painter.dart';
import 'package:kovalink/src/models/road_scene.dart';
import 'rear_lane_baseline_1214.dart';
import 'rear_lane_compare_test.dart' show render;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final size in [const Size(540, 960), const Size(960, 540)]) {
    for (final night in [false, true]) {
      test('every lane and edge extends $size night=$night', () async {
        List<ScenePoint> points(double y, double start) => [
          ScenePoint(forwardMeters: start, leftMeters: y),
          ScenePoint(forwardMeters: start + 8, leftMeters: y + .2),
          ScenePoint(forwardMeters: start + 40, leftMeters: y + 1),
        ];
        final lines = [
          for (final y in [-5.4, -1.8, 1.8, 5.4])
            LaneLine(
              points: points(y, y.abs() > 2 ? 12 : 0),
              style: y.abs() > 2 ? LaneLineStyle.dashed : LaneLineStyle.solid,
            ),
        ];
        final edges = [points(-7.2, 8), points(7.2, 8)];
        RoadScene scene(
          List<LaneLine> lanes,
          List<List<ScenePoint>> roadEdges,
        ) => RoadScene(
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
          roadEdges: roadEdges,
        );
        // Each adjacent lane and each road edge must independently contribute
        // new visible rear pixels, not merely the two ego-lane boundaries.
        for (var i = 0; i < 6; i++) {
          final raw = scene(
            i < 4 ? [lines[i]] : [],
            i >= 4 ? [edges[i - 4]] : [],
          );
          final before = await render(
            BaselineRoadPainter(scene: raw, night: night),
            size,
          );
          final after = await render(
            FreshRoadPainter(scene: raw, night: night),
            size,
          );
          final a = (await before.toByteData())!.buffer.asUint8List();
          final b = (await after.toByteData())!.buffer.asUint8List();
          final rear = size.width.toInt() * (size.height * .8).floor() * 4;
          expect(
            b.sublist(rear),
            isNot(orderedEquals(a.sublist(rear))),
            reason: 'rear pixels of line $i',
          );
          before.dispose();
          after.dispose();
        }
        for (final mode in ['all', 'hidden', 'empty']) {
          final raw = scene(
            mode == 'empty' ? [] : lines,
            mode == 'empty' ? [] : edges,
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
          if (mode != 'all') {
            expect(b, orderedEquals(a));
          } else {
            final upper = size.width.toInt() * (size.height * .4).floor() * 4;
            expect(
              b.sublist(0, upper),
              orderedEquals(a.sublist(0, upper)),
              reason: 'unchanged distant scene',
            );
            final dir =
                Platform.environment['KOVA_SHOT_DIR'] ?? 'build/rear-all';
            for (final item in [('before', before), ('after', after)]) {
              final bytes = await item.$2.toByteData(
                format: ui.ImageByteFormat.png,
              );
              final f = File(
                '$dir/${size.width.toInt()}-${night ? 'night' : 'day'}-${item.$1}.png',
              );
              f.parent.createSync(recursive: true);
              f.writeAsBytesSync(bytes!.buffer.asUint8List());
            }
          }
          before.dispose();
          after.dispose();
        }
        expect(lines[0].points.first.forwardMeters, 12);
        expect(edges[0].first.forwardMeters, 8);
        expect(lines.length, 4);
        expect(edges.length, 2);
      });
    }
  }
}
