import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/features/road_view/hud/drive_hud.dart';
import 'package:kovalink/src/features/road_view/hud/lane_guidance_strip.dart';
import 'package:kovalink/src/models/road_scene.dart';

import '../tool/screenshots/shot_support.dart';
import 'lane_guidance_strip_test.dart' as fixtures;

const variants = <List<LaneDirection>>[
  [LaneDirection.straight, LaneDirection.left],
  [LaneDirection.straight, LaneDirection.right],
  [],
  LaneDirection.values,
];
const directionLabels = ['직진, 좌회전', '직진, 우회전', '방향 정보 없음', '직진, 좌회전, 우회전, 유턴'];

void main() {
  testWidgets('overflow pinned navigation retains compact width and height', (
    t,
  ) async {
    t.view.physicalSize = const Size(915, 412);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final scene = RoadScene.fromJson({
      ...fixtures.frames['picture'] as Map<String, dynamic>,
      'laneGuidance': [
        {
          'directions': ['straight', 'left'],
          'recommended': true,
        },
        {
          'directions': ['straight', 'right'],
          'recommended': false,
        },
      ],
    });
    await t.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(3)),
          child: child!,
        ),
        home: Scaffold(
          body: DriveHud(
            scene: scene,
            compact: true,
            freshStyle: true,
            projectedEgo: const Rect.fromLTWH(400, 260, 100, 100),
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('fresh-pinned-maneuver')), findsOneWidget);
    expect(
      t.getSize(find.byKey(const ValueKey('vehicle-lane-guidance'))),
      const Size(68, 28),
    );
    expect(
      t.getSize(find.byKey(const ValueKey('lane-guidance-strip'))),
      const Size(56, 24),
    );
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  for (final count in [2, 4, 16]) {
    for (final width in [96.0, 244.0, 380.0]) {
      for (final prominent in [false, true]) {
        testWidgets(
          'compact navigation $count lanes width=$width prominent=$prominent',
          (t) async {
            final semantics = t.ensureSemantics();
            final lanes = List.generate(
              count,
              (i) => LaneGuide(
                directions: variants[i % variants.length],
                recommended: i.isEven,
              ),
            );
            final boundary = GlobalKey();
            await loadReviewFonts();
            Future<void> pump(List<LaneGuide> value) => t.pumpWidget(
              MaterialApp(
                home: Scaffold(
                  body: Center(
                    child: RepaintBoundary(
                      key: boundary,
                      child: Directionality(
                        textDirection: TextDirection.rtl,
                        child: SizedBox(
                          width: width,
                          child: LaneGuidanceStrip(
                            lanes: value,
                            dense: prominent,
                            prominent: prominent,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await pump(lanes);
            final bounds = t.getRect(
              find.byKey(const ValueKey('lane-guidance-strip')),
            );
            expect(bounds.height, 24);
            expect(bounds.width, math.min(width, count * 28));
            var right = bounds.left;
            for (var i = 0; i < count; i++) {
              final finder = find.byKey(ValueKey('guidance-lane-$i'));
              expect(finder, findsOneWidget);
              final rect = t.getRect(finder);
              expect(rect.left, greaterThanOrEqualTo(right));
              expect(rect.right, lessThanOrEqualTo(bounds.right));
              expect(rect.width, greaterThan(0));
              right = rect.right;
              expect(
                find.bySemanticsLabel(
                  '왼쪽부터 ${i + 1}번째 차로, ${directionLabels[i % 4]}, ${i.isEven ? '권장 차로' : '일반 차로'}',
                ),
                findsOneWidget,
              );
              final decoration =
                  t.widget<Container>(finder).decoration! as BoxDecoration;
              expect(
                decoration.color,
                i.isEven ? HudColors.blue : const Color(0x1F15191E),
              );
              expect(
                find.byKey(ValueKey('lane-recommendation-$i')),
                i.isEven ? findsOneWidget : findsNothing,
              );
              expect(
                find.byKey(ValueKey('lane-combined-arrow-$i')),
                i % 4 < 2 ? findsOneWidget : findsNothing,
              );
            }
            for (final icon in t.widgetList<Icon>(find.byType(Icon))) {
              expect(icon.size, 16);
            }
            for (final paint in t.widgetList<CustomPaint>(
              find.byWidgetPredicate(
                (w) =>
                    w is CustomPaint &&
                    w.key.toString().contains('lane-combined-arrow'),
              ),
            )) {
              expect(paint.size, const Size(19.2, 16));
            }
            expect(find.byType(Scrollable), findsNothing);
            expect(t.takeException(), isNull);
            if (Platform.environment['COMPACT_LANE_SHOTS'] == '1' &&
                prominent &&
                width == 244) {
              await saveBoundary(
                t,
                boundary,
                'compact-navigation-$count-lanes',
                pixelRatio: 3,
              );
            }
            await pump([]);
            expect(
              find.byKey(const ValueKey('lane-guidance-strip')),
              findsNothing,
            );
            expect(find.byKey(const ValueKey('guidance-lane-0')), findsNothing);
            expect(t.takeException(), isNull);
            semantics.dispose();
          },
        );
      }
    }
  }
}
