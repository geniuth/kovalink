// kovalink_unified_ui_1217 (janpoo 12/17 16:03 approved the checker's unified
// settings concept): the 앱 tab reads 내 콤마 연결 → 콤마 설정 웹 열기 →
// 화면과 로드뷰 → 추가 설정. Only order and look changed: every setting from
// before is still there with its key and still changes the same value, and
// the two new buttons only do what the kovapilot tab and 장치 연결 already
// did. No network here.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/app/kovalink_app.dart';
import 'package:kovalink/src/features/settings/app_version_footer.dart';
import 'package:kovalink/src/features/settings/settings_screen.dart';
import 'package:kovalink/src/network/comma_registry.dart';
import 'package:kovalink/src/network/gateway_pin.dart';
import 'package:kovalink/src/network/gateway_session.dart';
import 'package:kovalink/src/network/kovapilot_endpoints.dart';
import 'package:kovalink/src/services/comma_link.dart';
import 'package:kovalink/src/services/gateway_controller.dart';
import 'package:kovalink/src/settings/app_settings.dart';

// The controllers are disposed by _unmount once the screen is gone. A test
// that fails early leaves them alive, so the next test's pump never meets a
// disposed controller (no knock-on failures).
Future<(GatewayController, SettingsController)> _pump(
  WidgetTester tester, {
  ValueChanged<SettingsTab>? onTabSelected,
  VoidCallback? onOpenConnect,
  Size size = const Size(900, 4200),
  double textScale = 1,
  CommaLink Function(SettingsController settings)? makeLink,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final gateway = GatewayController();
  final settings = SettingsController(store: MemorySettingsStore());
  final link = makeLink?.call(settings);
  await tester.pumpWidget(
    MaterialApp(
      theme: KovaLinkApp.theme(Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: SettingsScreen(
          controller: gateway,
          settings: settings,
          initialTab: SettingsTab.app,
          onTabSelected: onTabSelected,
          onOpenConnect: onOpenConnect,
          link: link,
        ),
      ),
    ),
  );
  await tester.pump();
  return (gateway, settings);
}

Future<void> _unmount(
  WidgetTester tester,
  GatewayController gateway,
  SettingsController settings,
) async {
  await tester.pumpWidget(const SizedBox.shrink());
  gateway.dispose();
  settings.dispose();
}

double _top(WidgetTester tester, Finder finder) => tester.getTopLeft(finder).dy;

final _list = find.descendant(
  of: find.byType(ListView),
  matching: find.byType(Scrollable),
);

String? _lineText(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const ValueKey('settings-connection-comma')))
    .data;

/// A CommaLink holding [held] as its session, the way CommaLink keeps the
/// last session after the connection ends. It opens nothing.
class _HeldLink extends CommaLink {
  _HeldLink(SettingsController settings, this.held)
    : super(settings: settings, tokens: MemoryCommaTokenStore());

  final GatewaySession held;

  @override
  GatewaySession? get session => held;
}

void main() {
  testWidgets('app tab order: connection, comma web, display, more', (
    tester,
  ) async {
    final (gateway, settings) = await _pump(tester, onOpenConnect: () {});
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
    await _unmount(tester, gateway, settings);
  });

  testWidgets('every app setting is still there and changes the same value', (
    tester,
  ) async {
    final (gateway, settings) = await _pump(tester);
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
    await _unmount(tester, gateway, settings);
  });

  testWidgets('콤마 설정 웹 열기 is the kovapilot tab, as its tab button', (
    tester,
  ) async {
    final picked = <SettingsTab>[];
    final (gateway, settings) = await _pump(tester, onTabSelected: picked.add);
    await tester.tap(find.byKey(const ValueKey('settings-open-kovaweb')));
    await tester.pump();
    expect(picked, [SettingsTab.kovapilot]);
    expect(settings.value.lastSettingsTab, SettingsTab.kovapilot);
    await _unmount(tester, gateway, settings);
  });

  testWidgets('콤마 설정 웹 열기 on its own switches to the kovaweb tab', (
    tester,
  ) async {
    final (gateway, settings) = await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('settings-open-kovaweb')));
    await tester.pump();
    expect(find.byKey(const ValueKey('kova-settings-header')), findsOneWidget);
    expect(find.byKey(const ValueKey('kova-open-info')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-open-kovaweb')), findsNothing);
    expect(tester.takeException(), isNull);
    await _unmount(tester, gateway, settings);
  });

  testWidgets('장치 연결 관리 opens 장치 연결, and is absent without it', (tester) async {
    var opened = 0;
    final (g1, s1) = await _pump(tester, onOpenConnect: () => opened++);
    await tester.tap(find.byKey(const ValueKey('settings-open-connect')));
    await tester.pump();
    expect(opened, 1);
    await _unmount(tester, g1, s1);

    final (g2, s2) = await _pump(tester);
    expect(find.byKey(const ValueKey('settings-open-connect')), findsNothing);
    expect(
      find.byKey(const ValueKey('settings-connection-card')),
      findsOneWidget,
    );
    await _unmount(tester, g2, s2);
  });

  testWidgets('the connection badge follows the telemetry mode', (
    tester,
  ) async {
    final (gateway, settings) = await _pump(tester);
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
    await _unmount(tester, gateway, settings);
  });

  for (final scale in [2.0, 3.0]) {
    testWidgets('the whole app tab fits a 320 px phone at text x$scale', (
      tester,
    ) async {
      final (gateway, settings) = await _pump(
        tester,
        onOpenConnect: () {},
        size: const Size(320, 640),
        textScale: scale,
      );
      expect(tester.takeException(), isNull);
      for (var page = 0; page < 40; page++) {
        await tester.drag(find.byType(ListView), const Offset(0, -400));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'page $page');
      }
      expect(find.byType(AppVersionFooter), findsOneWidget);
      await _unmount(tester, gateway, settings);
    });
  }

  // kovalink_unified_ui_1217 review (checker 17:13): CommaLink.registered is
  // null both with nothing saved and while another comma is live; the card
  // reads the saved list, so a saved comma is never shown as "none".
  group('내 콤마 line', () {
    final a = RegisteredComma(
      pin: GatewayPin.ofSpki(utf8.encode('comma a')),
      host: '192.168.0.5',
    );
    final b = RegisteredComma(
      pin: GatewayPin.ofSpki(utf8.encode('comma b')),
      host: '192.168.0.6',
    );
    final stranger = GatewayPin.ofSpki(utf8.encode('comma c'));

    test('nothing saved, with or without a live session', () {
      expect(connectionCommaLine(const []), '등록한 콤마가 아직 없어요.');
      expect(
        connectionCommaLine(const [], live: true, livePin: stranger),
        '등록한 콤마가 아직 없어요. 지금 연결은 등록 안 된 콤마예요.',
      );
    });

    test('saved: the preferred comma, live or not', () {
      expect(connectionCommaLine([a]), '등록한 콤마 · 192.168.0.5');
      expect(
        connectionCommaLine([a], live: true, livePin: a.pin),
        '등록한 콤마 · 192.168.0.5',
      );
      expect(connectionCommaLine([a, b]), '등록한 콤마 · 192.168.0.5 외 1대');
    });

    test('saved, another comma live (CommaLink.registered is null then)', () {
      expect(
        connectionCommaLine([a, b], live: true, livePin: b.pin),
        '등록한 콤마 · 192.168.0.5 외 1대 · 지금 연결은 등록한 다른 콤마',
      );
      expect(
        connectionCommaLine([a], live: true, livePin: stranger),
        '등록한 콤마 · 192.168.0.5 · 지금 연결은 등록 안 된 콤마',
      );
      expect(
        connectionCommaLine([a], live: true),
        '등록한 콤마 · 192.168.0.5 · 지금 연결은 등록 안 된 콤마',
      );
    });

    testWidgets('no CommaLink: a saved comma still shows', (tester) async {
      final (gateway, settings) = await _pump(tester);
      expect(_lineText(tester), '등록한 콤마가 아직 없어요.');
      await tester.runAsync(
        () => settings.update((s) => s.copyWith(registeredComma: a)),
      );
      await tester.pump();
      expect(_lineText(tester), '등록한 콤마 · 192.168.0.5');
      await _unmount(tester, gateway, settings);
    });

    testWidgets('CommaLink without a session: the saved comma, not none', (
      tester,
    ) async {
      CommaLink? link;
      final (gateway, settings) = await _pump(
        tester,
        makeLink: (s) =>
            link = CommaLink(settings: s, tokens: MemoryCommaTokenStore()),
      );
      expect(_lineText(tester), '등록한 콤마가 아직 없어요.');
      await tester.runAsync(
        () => settings.update(
          (s) => s.copyWith(registeredComma: a, otherCommas: [b]),
        ),
      );
      await tester.pump();
      expect(link!.session, isNull);
      expect(link!.registered?.pin, a.pin);
      expect(_lineText(tester), '등록한 콤마 · 192.168.0.5 외 1대');
      await _unmount(tester, gateway, settings);
      link!.dispose();
    });

    // kovalink_unified_ui_1217 review 2 (checker 18:10): a CommaLink keeps
    // its session after the connection ends (GatewayController.disconnect
    // and a dropped socket change only the telemetry, a failed open keeps
    // the last session), so the line says 지금 연결 only while the badge
    // reads 연결됨 and the live address is that session's comma.
    test('liveSession: the session only while the telemetry is live to it', () {
      final c = GatewaySession(
        endpoints: const KovapilotEndpoints(host: '192.168.0.7', secure: true),
        localNetworkPin: stranger,
      );
      addTearDown(c.close);
      final gateway = GatewayController();
      addTearDown(gateway.dispose);
      expect(liveSession(gateway, null), isNull);
      expect(liveSession(gateway, c), isNull);
      gateway
        ..mode = GatewayMode.live
        ..connectedEndpoint = c.endpoints.telemetry;
      expect(liveSession(gateway, c), same(c));
      gateway.connectedEndpoint = a.endpoints.telemetry;
      expect(liveSession(gateway, c), isNull, reason: 'live to another comma');
      gateway.connectedEndpoint = null;
      expect(liveSession(gateway, c), isNull, reason: 'no live address');
      gateway.connectedEndpoint = c.endpoints.telemetry;
      for (final mode in [
        GatewayMode.connecting,
        GatewayMode.demo,
        GatewayMode.disconnected,
        GatewayMode.error,
      ]) {
        gateway.mode = mode;
        expect(liveSession(gateway, c), isNull, reason: '$mode');
      }
      gateway.mode = GatewayMode.live;
      expect(liveSession(gateway, c), same(c));
      c.close();
      expect(liveSession(gateway, c), isNull, reason: 'closed session');
    });

    testWidgets('a session left after the connection ends is not 지금 연결', (
      tester,
    ) async {
      final c = GatewaySession(
        endpoints: const KovapilotEndpoints(host: '192.168.0.7', secure: true),
        localNetworkPin: stranger,
      );
      addTearDown(c.close);
      _HeldLink? link;
      final (gateway, settings) = await _pump(
        tester,
        makeLink: (s) => link = _HeldLink(s, c),
      );
      final badge = find.byKey(const ValueKey('settings-connection-state'));
      String label() => tester
          .widget<Text>(find.descendant(of: badge, matching: find.byType(Text)))
          .data!;
      Future<void> telemetry(GatewayMode mode, String? endpoint) async {
        gateway
          ..mode = mode
          ..connectedEndpoint = endpoint
          ..notifyListeners();
        await tester.pump();
      }

      expect(_lineText(tester), '등록한 콤마가 아직 없어요.');
      await telemetry(GatewayMode.live, c.endpoints.telemetry);
      expect(label(), '연결됨');
      expect(_lineText(tester), '등록한 콤마가 아직 없어요. 지금 연결은 등록 안 된 콤마예요.');
      gateway.disconnect();
      await tester.pump();
      expect(label(), '연결 안 됨');
      expect(link!.session, same(c));
      expect(_lineText(tester), '등록한 콤마가 아직 없어요.');

      await tester.runAsync(
        () => settings.update((s) => s.copyWith(registeredComma: a)),
      );
      await telemetry(GatewayMode.live, c.endpoints.telemetry);
      expect(_lineText(tester), '등록한 콤마 · 192.168.0.5 · 지금 연결은 등록 안 된 콤마');
      // A dropped socket (GatewayController._handleDisconnect) leaves error
      // and no live address; the session is still held.
      await telemetry(GatewayMode.error, null);
      expect(label(), '연결 오류');
      expect(link!.session, same(c));
      expect(_lineText(tester), '등록한 콤마 · 192.168.0.5');
      for (final mode in [GatewayMode.connecting, GatewayMode.demo]) {
        await telemetry(mode, c.endpoints.telemetry);
        expect(_lineText(tester), '등록한 콤마 · 192.168.0.5', reason: '$mode');
      }
      // Live again, to the saved comma, while the old session stays.
      await telemetry(GatewayMode.live, a.endpoints.telemetry);
      expect(label(), '연결됨');
      expect(_lineText(tester), '등록한 콤마 · 192.168.0.5');
      await _unmount(tester, gateway, settings);
      link!.dispose();
    });
  });

  // kovalink_unified_ui_1217 review: 320 px with larger text. A choice keeps
  // its value on the right only while label and value fit on one line, the
  // brightness slider still moves, and nothing overflows.
  for (final (scale, oneLine) in [(1.0, true), (1.5, false), (2.0, false)]) {
    testWidgets('320 px text x$scale: choices and the brightness slider', (
      tester,
    ) async {
      final (gateway, settings) = await _pump(
        tester,
        size: const Size(320, 640),
        textScale: scale,
      );
      for (final key in ['setting-scene-theme', 'setting-unit']) {
        final choice = find.byKey(ValueKey(key));
        await tester.scrollUntilVisible(choice, 120, scrollable: _list);
        final tile = tester.widget<ListTile>(
          find.descendant(of: choice, matching: find.byType(ListTile)),
        );
        expect(tile.trailing is Icon, !oneLine, reason: key);
      }
      final slider = find.byKey(const ValueKey('setting-brightness'));
      await tester.scrollUntilVisible(slider, 120, scrollable: _list);
      // Let the list stop: a moving list keeps the pointer from the slider.
      await tester.pumpAndSettle();
      final before = settings.value.brightness;
      await tester.drag(slider, const Offset(-120, 0));
      await tester.pump();
      expect(settings.value.brightness, lessThan(before));
      expect(tester.takeException(), isNull);
      await _unmount(tester, gateway, settings);
    });
  }

  testWidgets('tabs: buttons with the selected state, 48 px, all reachable', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final (gateway, settings) = await _pump(
      tester,
      size: const Size(320, 640),
      textScale: 3,
    );
    for (final (tab, label) in [
      ('app', '앱'),
      ('kovapilot', 'kovapilot'),
      ('install', '설치 안내'),
    ]) {
      final finder = find.byKey(ValueKey('settings-tab-$tab'));
      await tester.ensureVisible(finder);
      await tester.pump();
      final size = tester.getSize(finder);
      expect(size.height, greaterThanOrEqualTo(48), reason: tab);
      expect(size.width, greaterThanOrEqualTo(48), reason: tab);
      expect(
        tester.getSemantics(finder),
        isSemantics(
          label: label,
          isButton: true,
          isSelected: tab == 'app',
          hasTapAction: true,
        ),
        reason: tab,
      );
    }
    await tester.tap(find.byKey(const ValueKey('settings-tab-install')));
    await tester.pump();
    expect(find.byKey(const ValueKey('install-address')), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
    await _unmount(tester, gateway, settings);
  });
}
