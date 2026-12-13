// Section enforcement average (gateway `sectionAverage`, kovapilot 1단계 =
// 보기만): JSON reading, display text, scene HUD and camera HUD placement.
// New file (kova_sectionavgapp_1213); existing tests are unchanged.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/features/road_view/hud/drive_hud.dart';
import 'package:kovalink/src/features/road_view/hud/section_average_line.dart';
import 'package:kovalink/src/models/display_units.dart';
import 'package:kovalink/src/models/road_scene.dart';
import 'package:kovalink/src/services/demo_drive_scenario.dart';

import 'telemetry_freshness_test.dart' as live;

/// The CONTRACT example (tmp/sectionavgimpl_1213/CONTRACT.md).
Map<String, dynamic> contract({Map<String, Object?> change = const {}}) => {
  'limitKph': 80,
  'targetAverageKph': 78,
  'averageKph': 83.4,
  'averageSource': 'car',
  'remainingM': 3000,
  'elapsedS': 120.0,
  'traveledM': 2000.0,
  'targetKph': 97,
  'state': 'ok',
  'applied': false,
  ...change,
};

const _v2 = {
  'source': 'carrotV2',
  'appVersion': '11.2.3.3740',
  'lastReceivedAgeMs': 250,
  'guidanceActive': true,
  'offRoute': false,
};

const _turn = {
  'maneuver': 'turnLeft',
  'distanceMeters': 300.0,
  'roadName': '테헤란로',
  'mainText': '역삼역 좌회전',
  'nextManeuver': 'slightRight',
  'nextDistanceMeters': 1200.0,
  'remainingDistanceMeters': 12300.0,
  'remainingSeconds': 840,
};

const _absent = Object();

/// A gateway frame; [section] = [_absent] leaves the key out.
Map<String, dynamic> frame({
  Object? section = _absent,
  bool nav = true,
  int ms = 1000,
}) => {
  'schemaVersion': 2,
  'monotonicTimeNanos': ms * 1000000,
  'speedMps': 22.2,
  'setSpeedMps': 27.8,
  'engaged': true,
  'gear': 'drive',
  'leftBlinker': false,
  'rightBlinker': false,
  'brakeActive': false,
  'speedLimitKph': 80,
  if (nav) 'navigation': _v2,
  if (nav) 'tbt': _turn,
  'plannedPath': [
    for (final x in [0, 30, 100]) {'x': x, 'y': 0},
  ],
  'objects': <Object>[],
  if (!identical(section, _absent)) 'sectionAverage': section,
};

RoadScene scene({Object? section = _absent, bool nav = true}) =>
    RoadScene.fromJson(frame(section: section, nav: nav));

String? text(RoadScene scene, {SpeedUnit unit = SpeedUnit.kph}) =>
    SectionAverageParts.of(scene, unit)?.text;

Future<void> pumpHud(
  WidgetTester tester,
  RoadScene scene, {
  required Size size,
  required bool fresh,
  bool night = false,
  double textScale = 1,
  bool showNumbers = true,
  SpeedUnit unit = SpeedUnit.kph,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: DriveHud(
          scene: scene,
          compact: size.width < 680,
          freshStyle: fresh,
          night: night,
          unit: unit,
          showNumbers: showNumbers,
        ),
      ),
    ),
  );
  await tester.pump();
}

/// Every instrument the section average must neither cover nor move.
Map<String, Rect> instruments(WidgetTester tester, {required bool fresh}) {
  final finders = <String, Finder>{
    'speed': find.byKey(const ValueKey('speed-number')),
    'signal': find.byType(SignalPill),
    'route': find.byKey(const ValueKey('tbt-card')),
    'support': find.byKey(const ValueKey('drive-vehicle-support-chip')),
    if (fresh) ...{
      'set': find.byKey(const ValueKey('fresh-set-speed')),
      'gear': find.byKey(const ValueKey('gear-plate')),
      'limit': find.byKey(const ValueKey('fresh-speed-limit')),
    } else ...{
      'set': find.byType(SetSpeedSign),
      'limit': find.byType(SpeedLimitSign),
      'gear': find.byType(GearRow),
    },
  };
  return {
    for (final entry in finders.entries)
      if (entry.value.evaluate().isNotEmpty)
        entry.key: tester.getRect(entry.value.first),
  };
}

Finder sectionFinder() => find.byWidgetPredicate(
  (widget) =>
      widget.key == const ValueKey('section-average-line') ||
      widget.key == const ValueKey('section-average-stack') ||
      widget.key == const ValueKey('section-average-row'),
);

const _sizes = [
  Size(1200, 900),
  Size(412, 915),
  Size(320, 640),
  Size(915, 412),
  Size(640, 336),
];

void main() {
  group('sectionAverage JSON', () {
    test('reads every CONTRACT field', () {
      final section = scene(section: contract()).sectionAverage!;
      expect(section.limitKph, 80);
      expect(section.targetAverageKph, 78);
      expect(section.averageKph, 83.4);
      expect(section.averageSource, SectionAverageSource.car);
      expect(section.remainingMeters, 3000);
      expect(section.elapsedSeconds, 120);
      expect(section.traveledMeters, 2000);
      expect(section.targetKph, 97);
      expect(section.state, SectionAverageState.ok);
      expect(section.applied, isFalse);
      final comma = scene(
        section: contract(change: {'averageSource': 'comma', 'applied': true}),
      ).sectionAverage!;
      expect(comma.averageSource, SectionAverageSource.comma);
      expect(comma.applied, isTrue);
    });

    test('absent key: no section average, every other field unchanged', () {
      final without = scene();
      final withKey = scene(section: contract());
      expect(without.sectionAverage, isNull);
      expect(withKey.sectionAverage, isNotNull);
      for (final s in [without, withKey]) {
        expect(s.speedMps, 22.2);
        expect(s.setSpeedMps, 27.8);
        expect(s.engaged, isTrue);
        expect(s.gear, VehicleGear.drive);
        expect(s.speedLimitKph, 80);
        expect(s.navigation?.source, NavigationSource.carrotV2);
        expect(s.tbt?.distanceMeters, 300);
        expect(s.plannedPath, hasLength(3));
        expect(s.objects, isEmpty);
        expect(s.roadAlerts, isEmpty);
        expect(s.clusterLaneChange, isNull);
        expect(s.autoLaneChange, isNull);
      }
    });

    test('malformed object: only the section average is dropped', () {
      for (final value in <Object?>[null, 'ok', 3, true, <Object>[], {}]) {
        final s = scene(section: value);
        expect(s.sectionAverage, isNull, reason: '$value');
        expect(s.speedMps, 22.2);
        expect(s.speedLimitKph, 80);
        expect(s.tbt, isNotNull);
      }
    });

    test('no usable limit: no section average', () {
      for (final value in <Object?>[null, '80', -80, 0, double.nan, true]) {
        expect(
          scene(section: contract(change: {'limitKph': value})).sectionAverage,
          isNull,
          reason: '$value',
        );
      }
      final missing = contract()..remove('limitKph');
      expect(scene(section: missing).sectionAverage, isNull);
    });

    test('a malformed field reads as unknown on its own', () {
      final bad = <String, Object?>{
        'targetAverageKph': 0,
        'averageKph': '83.4',
        'remainingM': -3000,
        'elapsedS': double.infinity,
        'traveledM': <Object>[],
        'targetKph': false,
      };
      for (final entry in bad.entries) {
        final section = scene(
          section: contract(change: {entry.key: entry.value}),
        ).sectionAverage!;
        final values = {
          'targetAverageKph': section.targetAverageKph,
          'averageKph': section.averageKph,
          'remainingM': section.remainingMeters,
          'elapsedS': section.elapsedSeconds,
          'traveledM': section.traveledMeters,
          'targetKph': section.targetKph,
        };
        for (final key in values.keys) {
          expect(
            values[key] == null,
            key == entry.key,
            reason: '${entry.key}=${entry.value} → $key',
          );
        }
        expect(section.limitKph, 80);
        expect(section.state, SectionAverageState.ok);
      }
      // JSON null is the CONTRACT's "unknown".
      final nulls = scene(
        section: contract(
          change: {
            'averageKph': null,
            'averageSource': null,
            'remainingM': null,
            'elapsedS': null,
            'traveledM': null,
            'targetKph': null,
          },
        ),
      ).sectionAverage!;
      expect(nulls.averageKph, isNull);
      expect(nulls.averageSource, isNull);
      expect(nulls.remainingMeters, isNull);
      expect(nulls.elapsedSeconds, isNull);
      expect(nulls.traveledMeters, isNull);
      expect(nulls.targetKph, isNull);
    });

    test('state names, unknown names and malformed state', () {
      final cases = <Object?, SectionAverageState>{
        'ok': SectionAverageState.ok,
        'cannot_meet': SectionAverageState.cannotMeet,
        'start_unknown': SectionAverageState.startUnknown,
        'unknown': SectionAverageState.unknown,
        'lowering': SectionAverageState.unknown,
        'OK': SectionAverageState.unknown,
        'cannotMeet': SectionAverageState.unknown,
        3: SectionAverageState.unknown,
        null: SectionAverageState.unknown,
      };
      for (final entry in cases.entries) {
        expect(
          scene(
            section: contract(change: {'state': entry.key}),
          ).sectionAverage!.state,
          entry.value,
          reason: '${entry.key}',
        );
      }
      final missing = contract()..remove('state');
      expect(
        scene(section: missing).sectionAverage!.state,
        SectionAverageState.unknown,
      );
    });

    test('applied only for JSON true; unknown source reads as null', () {
      for (final value in <Object?>['true', 1, null]) {
        expect(
          scene(
            section: contract(change: {'applied': value}),
          ).sectionAverage!.applied,
          isFalse,
        );
      }
      for (final value in <Object?>['app', 'CAR', 1]) {
        expect(
          scene(
            section: contract(change: {'averageSource': value}),
          ).sectionAverage!.averageSource,
          isNull,
        );
      }
    });

    test('smoothed geometry keeps the section average', () {
      final s = scene(section: contract());
      final smoothed = s.withGeometry(
        plannedPath: s.plannedPath,
        laneLines: s.laneLines,
        roadEdges: s.roadEdges,
      );
      expect(smoothed.sectionAverage, same(s.sectionAverage));
    });

    test('the demo drive has no section scene and sends no section', () {
      for (final route in DemoRoute.values) {
        final demo = DemoDriveScenario(route: route);
        for (var second = 0; second <= 90; second += 3) {
          expect(
            demo.sceneAt(Duration(seconds: second)).sectionAverage,
            isNull,
          );
        }
      }
    });
  });

  group('sectionAverage text', () {
    test('ok: average, remaining and a faint target', () {
      final parts = SectionAverageParts.of(
        scene(section: contract()),
        SpeedUnit.kph,
      )!;
      expect(parts.text, '구간 평균 83 · 남은 3.0 km · 목표 97');
      expect(parts.dimTarget, isTrue);
      final applied = SectionAverageParts.of(
        scene(section: contract(change: {'applied': true})),
        SpeedUnit.kph,
      )!;
      expect(applied.text, '구간 평균 83 · 남은 3.0 km · 목표 97');
      expect(applied.dimTarget, isFalse);
    });

    test('unknown parts are left out', () {
      expect(
        text(scene(section: contract(change: {'averageKph': null}))),
        '구간 80 · 남은 3.0 km · 목표 97',
      );
      expect(
        text(scene(section: contract(change: {'remainingM': null}))),
        '구간 평균 83 · 목표 97',
      );
      expect(
        text(scene(section: contract(change: {'targetKph': null}))),
        '구간 평균 83 · 남은 3.0 km',
      );
      expect(
        text(scene(section: contract(change: {'remainingM': 545.4}))),
        '구간 평균 83 · 남은 545 m · 목표 97',
      );
      expect(
        text(scene(section: contract(change: {'averageKph': 83.5}))),
        '구간 평균 84 · 남은 3.0 km · 목표 97',
      );
    });

    test('cannot_meet puts 못 맞춤 in the target place, not faint', () {
      final parts = SectionAverageParts.of(
        scene(section: contract(change: {'state': 'cannot_meet'})),
        SpeedUnit.kph,
      )!;
      expect(parts.text, '구간 평균 83 · 남은 3.0 km · 못 맞춤');
      expect(parts.dimTarget, isFalse);
      expect(
        text(
          scene(
            section: contract(
              change: {'state': 'cannot_meet', 'targetKph': null},
            ),
          ),
        ),
        '구간 평균 83 · 남은 3.0 km · 못 맞춤',
      );
    });

    test('start_unknown shows the average without a target', () {
      expect(
        text(scene(section: contract(change: {'state': 'start_unknown'}))),
        '구간 평균 83 · 남은 3.0 km',
      );
      expect(
        text(
          scene(
            section: contract(
              change: {'state': 'start_unknown', 'remainingM': null},
            ),
          ),
        ),
        '구간 평균 83',
      );
    });

    test('unknown and unknown state names show the limit only', () {
      for (final state in ['unknown', 'lowering', 7]) {
        expect(
          text(scene(section: contract(change: {'state': state}))),
          '구간 80',
          reason: '$state',
        );
      }
    });

    test('mph converts the speeds, distances stay metric', () {
      expect(
        text(scene(section: contract()), unit: SpeedUnit.mph),
        '구간 평균 52 · 남은 3.0 km · 목표 60',
      );
      expect(
        text(
          scene(section: contract(change: {'state': 'unknown'})),
          unit: SpeedUnit.mph,
        ),
        '구간 50',
      );
    });

    test('nothing without the key or with stale telemetry', () {
      expect(text(scene()), isNull);
      expect(text(RoadScene.unavailable), isNull);
      final live = scene(section: contract());
      final stale = RoadScene(
        monotonicTimeNanos: live.monotonicTimeNanos,
        speedMps: live.speedMps,
        setSpeedMps: live.setSpeedMps,
        steeringAngleDegrees: 0,
        engaged: true,
        telemetryFresh: false,
        plannedPath: const [],
        leftLane: const [],
        rightLane: const [],
        objects: const [],
        sectionAverage: live.sectionAverage,
      );
      expect(text(stale), isNull);
    });
  });

  group('scene HUD (road view)', () {
    for (final size in _sizes) {
      for (final scale in [1.0, 1.5, 2.0]) {
        testWidgets(
          'shown without moving or covering instruments ${size.width.toInt()}x${size.height.toInt()} x$scale',
          (tester) async {
            await pumpHud(
              tester,
              scene(),
              size: size,
              fresh: true,
              textScale: scale,
            );
            expect(sectionFinder(), findsNothing);
            final before = instruments(tester, fresh: true);
            await pumpHud(
              tester,
              scene(section: contract()),
              size: size,
              fresh: true,
              textScale: scale,
            );
            expect(tester.takeException(), isNull);
            expect(sectionFinder(), findsOneWidget);
            final narrow = size.width < 680 && size.height >= size.width;
            expect(
              find.byKey(
                ValueKey(
                  narrow ? 'section-average-stack' : 'section-average-line',
                ),
              ),
              findsOneWidget,
            );
            final after = instruments(tester, fresh: true);
            expect(after, before, reason: 'no instrument moves');
            final box = tester.getRect(sectionFinder());
            expect(
              (Offset.zero & size).contains(box.topLeft) &&
                  (Offset.zero & size).contains(box.bottomRight),
              isTrue,
              reason: '$box on $size',
            );
            for (final entry in after.entries) {
              expect(
                box.overlaps(entry.value),
                isFalse,
                reason: '${entry.key} ${entry.value} vs $box',
              );
            }
            for (final part in ['구간 평균 83', '남은 3.0 km', '목표 97']) {
              expect(find.text(part), findsOneWidget);
            }
          },
        );
      }
    }

    for (final night in [false, true]) {
      testWidgets('target is faint while not applied (night $night)', (
        tester,
      ) async {
        final ink = night ? const Color(0xffeef1f5) : const Color(0xff202832);
        final muted = night ? const Color(0xff9aa5b3) : const Color(0xff7a8490);
        Color? target() => tester
            .widget<Text>(find.byKey(const ValueKey('section-average-target')))
            .style
            ?.color;
        Color? head() =>
            tester.widget<Text>(find.text('구간 평균 83')).style?.color;
        await pumpHud(
          tester,
          scene(section: contract()),
          size: const Size(1200, 900),
          fresh: true,
          night: night,
        );
        expect(target(), muted);
        expect(head(), ink);
        await pumpHud(
          tester,
          scene(section: contract(change: {'applied': true})),
          size: const Size(1200, 900),
          fresh: true,
          night: night,
        );
        expect(target(), ink);
      });
    }

    testWidgets('cannot_meet, start_unknown and unknown texts', (tester) async {
      await pumpHud(
        tester,
        scene(section: contract(change: {'state': 'cannot_meet'})),
        size: const Size(412, 915),
        fresh: true,
      );
      expect(find.text('못 맞춤'), findsOneWidget);
      expect(find.text('목표 97'), findsNothing);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('section-average-target')))
            .style
            ?.color,
        const Color(0xff202832),
      );
      await pumpHud(
        tester,
        scene(section: contract(change: {'state': 'start_unknown'})),
        size: const Size(412, 915),
        fresh: true,
      );
      expect(find.text('구간 평균 83'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('section-average-target')),
        findsNothing,
      );
      await pumpHud(
        tester,
        scene(section: contract(change: {'state': 'unknown'})),
        size: const Size(1200, 900),
        fresh: true,
      );
      expect(find.text('구간 80'), findsOneWidget);
      expect(find.text('구간 평균 83'), findsNothing);
      expect(find.text('남은 3.0 km'), findsNothing);
    });

    testWidgets('hidden with the HUD numbers and without fresh telemetry', (
      tester,
    ) async {
      await pumpHud(
        tester,
        scene(section: contract()),
        size: const Size(1200, 900),
        fresh: true,
        showNumbers: false,
      );
      expect(sectionFinder(), findsNothing);
      await pumpHud(
        tester,
        RoadScene.unavailable,
        size: const Size(1200, 900),
        fresh: true,
      );
      expect(sectionFinder(), findsNothing);
    });
  });

  group('camera HUD', () {
    for (final size in _sizes) {
      for (final scale in [1.0, 1.5, 2.0]) {
        testWidgets(
          'row clear of every instrument ${size.width.toInt()}x${size.height.toInt()} x$scale',
          (tester) async {
            await pumpHud(
              tester,
              scene(),
              size: size,
              fresh: false,
              textScale: scale,
            );
            expect(sectionFinder(), findsNothing);
            final before = instruments(tester, fresh: false);
            await pumpHud(
              tester,
              scene(section: contract()),
              size: size,
              fresh: false,
              textScale: scale,
            );
            expect(tester.takeException(), isNull);
            expect(
              find.byKey(const ValueKey('section-average-row')),
              findsOneWidget,
            );
            final after = instruments(tester, fresh: false);
            final short = HudLayout.isShort(size);
            final rise = SectionAverageRow.heightFor(scale) + HudLayout.gap;
            for (final key in before.keys) {
              expect(
                after[key],
                key == 'route' && !short
                    ? before[key]!.translate(0, rise)
                    : before[key],
                reason: key,
              );
            }
            final row = tester.getRect(
              find.byKey(const ValueKey('section-average-row')),
            );
            expect(
              (Offset.zero & size).contains(row.topLeft) &&
                  (Offset.zero & size).contains(row.bottomRight),
              isTrue,
              reason: '$row on $size',
            );
            for (final entry in after.entries) {
              expect(
                row.overlaps(entry.value),
                isFalse,
                reason: '${entry.key} ${entry.value} vs $row',
              );
            }
            expect(
              tester
                  .widget<Text>(
                    find.byKey(const ValueKey('section-average-target')),
                  )
                  .style
                  ?.color,
              HudColors.muted,
            );
          },
        );
      }
    }

    test('layout without a section row is unchanged', () {
      for (final size in _sizes) {
        final plain = HudLayout(
          size,
          compact: size.width < 680,
          showNumbers: true,
        );
        final none = HudLayout(
          size,
          compact: size.width < 680,
          showNumbers: true,
          sectionRowHeight: 0,
        );
        final row = HudLayout(
          size,
          compact: size.width < 680,
          showNumbers: true,
          sectionRowHeight: 24,
        );
        expect(none.navigationArea, plain.navigationArea);
        expect(none.signalRow, plain.signalRow);
        expect(none.cockpitArea, plain.cockpitArea);
        expect(row.signalRow, plain.signalRow);
        expect(row.cockpitArea, plain.cockpitArea);
        if (HudLayout.isShort(size)) {
          expect(row.navigationArea, plain.navigationArea);
        } else {
          expect(
            row.navigationArea,
            plain.navigationArea.translate(0, 24 + HudLayout.gap),
          );
          expect(row.sectionRow.top, plain.navigationArea.top);
          expect(row.sectionRow.height, 24);
        }
      }
    });
  });

  group('sectionAverage live gateway', () {
    test(
      'each frame owns it; missing key, timeout, disconnect clear it',
      () async {
        final (c, ws) = await live.connect();
        await live.send(c, ws, frame(section: contract(), ms: 100));
        expect(c.scene.sectionAverage?.targetKph, 97);
        expect(text(c.scene), '구간 평균 83 · 남은 3.0 km · 목표 97');
        await live.send(c, ws, frame(ms: 150));
        expect(c.scene.sectionAverage, isNull);
        expect(text(c.scene), isNull);
        await live.send(
          c,
          ws,
          frame(section: contract(change: {'state': 'cannot_meet'}), ms: 200),
        );
        expect(text(c.scene), '구간 평균 83 · 남은 3.0 km · 못 맞춤');
        final expired = Completer<void>();
        c.addListener(() {
          if (c.telemetryStale && !expired.isCompleted) expired.complete();
        });
        await expired.future.timeout(const Duration(seconds: 3));
        expect(c.scene.sectionAverage, isNull);
        expect(text(c.scene), isNull);
        await live.send(c, ws, frame(section: contract(), ms: 1500));
        expect(c.scene.sectionAverage, isNotNull);
        c.disconnect();
        expect(c.scene.sectionAverage, isNull);
      },
    );
  });
}
