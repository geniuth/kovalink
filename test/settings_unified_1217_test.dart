// kovalink_unified_ui_1217 (janpoo 12/17 16:03 approved the checker's unified
// settings concept): the 앱 tab reads 내 콤마 연결 → 콤마 설정 웹 열기 →
// 화면과 로드뷰 → 추가 설정. Only order and look changed: every setting from
// before is still there with its key and still changes the same value, and
// the two new buttons only do what the kovapilot tab and 장치 연결 already
// did. No network here.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/app/kovalink_app.dart';
import 'package:kovalink/src/features/settings/app_version_footer.dart';
import 'package:kovalink/src/features/settings/settings_screen.dart';
import 'package:kovalink/src/services/gateway_controller.dart';
import 'package:kovalink/src/settings/app_settings.dart';

Future<(GatewayController, SettingsController)> _pump(
  WidgetTester tester, {
  ValueChanged<SettingsTab>? onTabSelected,
  VoidCallback? onOpenConnect,
}) async {
  tester.view.physicalSize = const Size(900, 4200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final gateway = GatewayController();
  final settings = SettingsController(store: MemorySettingsStore());
  addTearDown(gateway.dispose);
  addTearDown(settings.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: KovaLinkApp.theme(Brightness.light),
      home: Scaffold(
        body: SettingsScreen(
          controller: gateway,
          settings: settings,
          initialTab: SettingsTab.app,
          onTabSelected: onTabSelected,
          onOpenConnect: onOpenConnect,
        ),
      ),
    ),
  );
  await tester.pump();
  return (gateway, settings);
}

double _top(WidgetTester tester, Finder finder) => tester.getTopLeft(finder).dy;

void main() {
  testWidgets('app tab order: connection, comma web, display, more', (
    tester,
  ) async {
    await _pump(tester, onOpenConnect: () {});
    final order = [
      find.byKey(const ValueKey('settings-app-heading')),
      find.byKey(const ValueKey('settings-connection-card')),
      find.byKey(const ValueKey('settings-open-kovaweb')),
      find.text('화면과 로드뷰'),
      find.byKey(const ValueKey('setting-scene-theme')),
      find.text('로드뷰 표시 항목'),
      find.byKey(const ValueKey('setting-lanes')),
      find.text('추가 설정'),
      find.text('정차 쇼룸'),
      find.byKey(const ValueKey('setting-demo')),
      find.byKey(const ValueKey('diagnostics-entry')),
      find.byType(AppVersionFooter),
    ];
    for (final finder in order) {
      expect(finder, findsOneWidget, reason: '$finder');
    }
    for (var i = 1; i < order.length; i++) {
      expect(
        _top(tester, order[i]),
        greaterThan(_top(tester, order[i - 1])),
        reason: '${order[i - 1]} above ${order[i]}',
      );
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('every app setting is still there and changes the same value', (
    tester,
  ) async {
    final (_, settings) = await _pump(tester);
    for (final key in [
      'setting-auto-connect',
      'setting-scene-theme',
      'setting-unit',
      'setting-brightness',
      'setting-keep-settings-screen-on',
      'setting-lanes',
      'setting-objects',
      'setting-path',
      'setting-navigation',
      'setting-hud',
      'setting-render-quality',
      'setting-demo',
      'setting-demo-route',
      'diagnostics-entry',
    ]) {
      expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
    }
    expect(find.byType(AppVersionFooter), findsOneWidget);
    for (final (key, read) in <(String, bool Function(AppSettings))>[
      ('setting-auto-connect', (s) => s.autoConnect),
      ('setting-keep-settings-screen-on', (s) => s.keepSettingsScreenOn),
      ('setting-lanes', (s) => s.showLanes),
      ('setting-objects', (s) => s.showObjects),
      ('setting-path', (s) => s.showPath),
      ('setting-navigation', (s) => s.showNavigation),
      ('setting-hud', (s) => s.showHud),
      ('setting-demo', (s) => s.demoMode),
    ]) {
      final before = read(settings.value);
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pump();
      expect(read(settings.value), !before, reason: key);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('콤마 설정 웹 열기 is the kovapilot tab, as its tab button', (
    tester,
  ) async {
    final picked = <SettingsTab>[];
    final (_, settings) = await _pump(tester, onTabSelected: picked.add);
    await tester.tap(find.byKey(const ValueKey('settings-open-kovaweb')));
    await tester.pump();
    expect(picked, [SettingsTab.kovapilot]);
    expect(settings.value.lastSettingsTab, SettingsTab.kovapilot);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('콤마 설정 웹 열기 on its own switches to the kovaweb tab', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('settings-open-kovaweb')));
    await tester.pump();
    expect(find.byKey(const ValueKey('kova-settings-header')), findsOneWidget);
    expect(find.byKey(const ValueKey('kova-open-info')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-open-kovaweb')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('장치 연결 관리 opens 장치 연결, and is absent without it', (tester) async {
    var opened = 0;
    await _pump(tester, onOpenConnect: () => opened++);
    await tester.tap(find.byKey(const ValueKey('settings-open-connect')));
    await tester.pump();
    expect(opened, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pump(tester);
    expect(find.byKey(const ValueKey('settings-open-connect')), findsNothing);
    expect(
      find.byKey(const ValueKey('settings-connection-card')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the connection badge follows the telemetry mode', (
    tester,
  ) async {
    final (gateway, _) = await _pump(tester);
    final badge = find.byKey(const ValueKey('settings-connection-state'));
    String label() => tester
        .widget<Text>(find.descendant(of: badge, matching: find.byType(Text)))
        .data!;
    expect(label(), '연결 안 됨');
    expect(find.text('등록한 콤마가 아직 없어요.'), findsOneWidget);
    for (final (mode, text) in [
      (GatewayMode.connecting, '연결 중'),
      (GatewayMode.live, '연결됨'),
      (GatewayMode.error, '연결 오류'),
      (GatewayMode.demo, '데모 주행 중'),
      (GatewayMode.disconnected, '연결 안 됨'),
    ]) {
      gateway.mode = mode;
      gateway.notifyListeners();
      await tester.pump();
      expect(label(), text, reason: '$mode');
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
