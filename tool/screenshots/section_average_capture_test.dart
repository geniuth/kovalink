// Section average review captures (kova_sectionavgapp_1213). Synthetic
// frames on the real home screen, not live evidence:
//
//   KOVA_SHOT_DIR=/path flutter test tool/screenshots/section_average_capture_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/app/kovalink_home.dart';
import 'package:kovalink/src/features/road_view/render_quality.dart';
import 'package:kovalink/src/features/road_view/scene3d/scene_theme.dart';
import 'package:kovalink/src/models/road_scene.dart';
import 'package:kovalink/src/services/auto_connect_controller.dart';
import 'package:kovalink/src/services/gateway_controller.dart';
import 'package:kovalink/src/settings/app_settings.dart';
import '../../test/section_average_test.dart' as fixture;
import '../../test/support/fake_auto_connect.dart';
import 'shot_support.dart';

double _bend(num x) => x * x * 0.0002;

/// Highway frame with lanes, edges, a lead car, TMAP guidance and the
/// CONTRACT section average ([change] overrides its fields).
Map<String, dynamic> _road(Map<String, Object?> change) => {
  ...fixture.frame(section: fixture.contract(change: change)),
  'roadType': 'highway',
  'plannedPath': [
    for (final x in [0, 20, 40, 60, 80, 100]) {'x': x, 'y': _bend(x)},
  ],
  'laneLines': [
    for (var i = 0; i < 4; i++)
      {
        'index': i,
        'probability': 1,
        'color': 'white',
        'style': i == 0 || i == 3 ? 'solid' : 'dashed',
        'points': [
          for (final x in [0, 20, 40, 60, 80, 100])
            {
              'x': x,
              'y': [5.4, 1.8, -1.8, -5.4][i] + _bend(x),
            },
        ],
      },
  ],
  'roadEdges': [
    for (final side in [7.2, -7.2])
      [
        for (final x in [0, 50, 100]) {'x': x, 'y': side + _bend(x)},
      ],
  ],
  'objects': [
    {
      'id': 1,
      'distanceMeters': 34.8,
      'leftMeters': 0.2,
      'relativeSpeedMps': -0.5,
      'kind': 'vehicle',
      'isLead': true,
    },
    {
      'id': 2,
      'distanceMeters': 52.0,
      'leftMeters': 3.7,
      'relativeSpeedMps': 1.2,
      'kind': 'vehicle',
    },
  ],
};

void main() {
  final shots = <(String, Map<String, Object?>, SceneTheme, Size, bool)>[
    (
      'sectionavg-1-ok-clear-915x412',
      {},
      SceneTheme.clear,
      Size(915, 412),
      false,
    ),
    (
      'sectionavg-2-cannotmeet-overcast-412x915',
      {'state': 'cannot_meet'},
      SceneTheme.overcast,
      Size(412, 915),
      false,
    ),
    (
      'sectionavg-3-startunknown-night-1200x900',
      {'state': 'start_unknown'},
      SceneTheme.night,
      Size(1200, 900),
      false,
    ),
    (
      'sectionavg-4-ok-camera-412x915',
      {},
      SceneTheme.clear,
      Size(412, 915),
      true,
    ),
  ];
  for (final (name, change, theme, size, camera) in shots) {
    testWidgets(name, (t) async {
      await loadReviewFonts();
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final controller = GatewayController()
        ..mode = GatewayMode.live
        ..lastTelemetryAt = DateTime.now()
        ..scene = RoadScene.fromJson(_road(change));
      final auto = AutoConnectController(
        target: FakeTarget(),
        probe: FakeProbe(),
        listNetworks: () async => [],
      );
      final settings = SettingsController(
        store: MemorySettingsStore(),
        initial: AppSettings(
          renderQuality: RenderQuality.saver,
          sceneTheme: theme,
        ),
      );
      addTearDown(controller.dispose);
      addTearDown(auto.dispose);
      addTearDown(settings.dispose);
      final key = GlobalKey();
      await t.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(padding: const EdgeInsets.only(top: 24, bottom: 24)),
            child: child!,
          ),
          home: RepaintBoundary(
            key: key,
            child: KovaLinkHome(
              controller: controller,
              settings: settings,
              autoConnect: auto,
            ),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 100));
      if (camera) {
        await t.tap(find.byTooltip('카메라 화면으로 바꾸기'));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(t.takeException(), isNull);
      final section = find.byWidgetPredicate(
        (w) =>
            w.key == const ValueKey('section-average-line') ||
            w.key == const ValueKey('section-average-stack') ||
            w.key == const ValueKey('section-average-row'),
      );
      expect(section, findsOneWidget);
      debugPrint('SECTION_RECT $name ${t.getRect(section)}');
      await saveBoundary(t, key, name);
      await t.pumpWidget(const SizedBox());
    });
  }
}
