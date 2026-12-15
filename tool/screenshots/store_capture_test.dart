// Real production widgets, deterministic demo data; no device/network access.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/app/kovalink_app.dart';
import 'package:kovalink/src/app/kovalink_home.dart';
import 'package:kovalink/src/app/kova_routes.dart';
import 'package:kovalink/src/features/settings/settings_screen.dart';
import 'package:kovalink/src/features/road_view/scene3d/scene_palette.dart';
import 'package:kovalink/src/services/demo_drive_scenario.dart';
import 'package:kovalink/src/services/gateway_controller.dart';
import 'package:kovalink/src/settings/app_settings.dart';
import 'shot_support.dart';

void main() {
  for (final name in [
    '01-road-day',
    '02-road-night',
    '03-settings',
    '04-road-city',
  ]) {
    testWidgets('store $name', (t) async {
      await t.runAsync(loadReviewFonts);
      t.view.physicalSize = const Size(432, 768);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final gateway = GatewayController()
        ..mode = GatewayMode.demo
        ..scene = DemoDriveScenario(
          route: name.contains("city") ? DemoRoute.city : DemoRoute.highway,
        ).sceneAt(Duration(seconds: name.contains("city") ? 29 : 75));
      final settings = SettingsController(
        store: MemorySettingsStore(),
        initial: AppSettings(
          demoMode: true,
          sceneTheme: name.contains('night')
              ? SceneTheme.night
              : SceneTheme.clear,
        ),
      );
      addTearDown(gateway.dispose);
      addTearDown(settings.dispose);
      final key = GlobalKey();
      await t.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: KovaLinkApp.theme(Brightness.light),
          home: RepaintBoundary(
            key: key,
            child: name.contains('road')
                ? KovaLinkHome(controller: gateway, settings: settings)
                : KovaPage(
                    title: '설정',
                    child: SettingsScreen(
                      controller: gateway,
                      settings: settings,
                      initialTab: name.contains('guide')
                          ? SettingsTab.install
                          : SettingsTab.app,
                    ),
                  ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await saveBoundary(t, key, name, pixelRatio: 2.5);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
