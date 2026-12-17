import 'package:flutter/material.dart';
import 'dart:ui' show Tristate;
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/app/kovalink_app.dart';
import 'package:kovalink/src/features/settings/settings_screen.dart';
import 'package:kovalink/src/services/gateway_controller.dart';
import 'package:kovalink/src/settings/app_settings.dart';

import 'support/settings_nav.dart';

// kovalink_mockup_1217 (janpoo 12/17 21:50, 승인 시안 01): the pinned top tab
// strip became the summary's detail screens. What stays pinned while the body
// scrolls is the bottom bar (연결 · 로드뷰 · 설정) and, on a detail screen, its
// header with the way back. Same sizes, text scales and both brightnesses.
// kovaweb_fullview_1218 (janpoo 12/18 07:47): 콤마 설정 웹 has neither - one bar
// with the way back stays pinned over a body that reaches the bottom.

enum _Screen { home, more, kovapilot, install }

Finder get _bar => find.byKey(const ValueKey('settings-nav'));
Finder get _detailHeader =>
    find.byKey(const ValueKey('settings-detail-header'));
Finder get _webBar => find.byKey(const ValueKey('kova-settings-header'));
Finder _item(String key) => find.byKey(ValueKey('settings-nav-$key'));
Finder _body(_Screen screen) => find.byKey(
  PageStorageKey(switch (screen) {
    _Screen.home => 'settings-scroll-app',
    _Screen.more => 'settings-scroll-app-more',
    _Screen.kovapilot => 'settings-scroll-kovapilot',
    _Screen.install => 'settings-scroll-install',
  }),
);
ScrollPosition _position(WidgetTester tester, _Screen screen) =>
    tester.widget<ListView>(_body(screen)).controller!.position;

Future<void> _open(WidgetTester tester, _Screen screen) async {
  switch (screen) {
    case _Screen.home:
      await settingsHome(tester);
    case _Screen.more:
      await openMoreSettings(tester);
    case _Screen.kovapilot:
      await openSettingsTab(tester, SettingsTab.kovapilot);
    case _Screen.install:
      await openSettingsTab(tester, SettingsTab.install);
  }
  await tester.pumpAndSettle();
}

Future<void> _pump(
  WidgetTester tester,
  GatewayController gateway,
  SettingsController settings, {
  required Size size,
  required double scale,
  required Brightness brightness,
  SettingsTab? initialTab = SettingsTab.app,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  await tester.pumpWidget(
    MaterialApp(
      theme: KovaLinkApp.theme(brightness),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      // As the app's settings page (KovaLinkPages.settingsPage).
      home: Scaffold(
        body: SafeArea(
          bottom: false,
          child: SettingsScreen(
            controller: gateway,
            settings: settings,
            initialTab: initialTab,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'restored large install screen shows its header and the bar; a rebuild '
    'keeps the body where the user left it',
    (tester) async {
      final gateway = GatewayController();
      final settings = SettingsController(
        store: MemorySettingsStore(),
        initial: const AppSettings(lastSettingsTab: SettingsTab.install),
      );
      addTearDown(gateway.dispose);
      addTearDown(settings.dispose);
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await _pump(
        tester,
        gateway,
        settings,
        size: const Size(320, 640),
        scale: 3,
        brightness: Brightness.dark,
        initialTab: null,
      );
      expect(_body(_Screen.install), findsOneWidget);
      expect(_detailHeader, findsOneWidget);
      expect(
        find.byKey(const ValueKey('settings-back')).hitTestable(),
        findsOneWidget,
      );
      for (final key in ['connect', 'road-view', 'settings']) {
        expect(_item(key).hitTestable(), findsOneWidget, reason: key);
      }
      await tester.drag(_body(_Screen.install), const Offset(0, -240));
      await tester.pumpAndSettle();
      final panned = _position(tester, _Screen.install).pixels;
      expect(panned, greaterThan(0));
      await settings.update(
        (value) => value.copyWith(showScenery: !value.showScenery),
      );
      await tester.pumpAndSettle();
      expect(_position(tester, _Screen.install).pixels, closeTo(panned, .01));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  for (final size in [
    const Size(320, 640),
    const Size(412, 915),
    const Size(640, 288),
  ]) {
    for (final scale in [1.0, 2.0, 3.0]) {
      for (final brightness in Brightness.values) {
        testWidgets('pinned settings bar ${size.width}x${size.height} '
            'scale$scale ${brightness.name}', (tester) async {
          final gateway = GatewayController();
          final settings = SettingsController(store: MemorySettingsStore());
          addTearDown(gateway.dispose);
          addTearDown(settings.dispose);
          addTearDown(tester.view.reset);
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final semantics = tester.ensureSemantics();
          await _pump(
            tester,
            gateway,
            settings,
            size: size,
            scale: scale,
            brightness: brightness,
          );
          // The product intentionally retains its paper palette at night.
          expect(
            Theme.of(tester.element(find.byType(SettingsScreen))).brightness,
            Brightness.light,
          );
          final barRect = tester.getRect(_bar);
          expect(
            barRect.height,
            lessThan(100),
            reason: 'single compact row, not stacked items',
          );
          expect(barRect.bottom, closeTo(size.height, .01));
          for (final key in ['connect', 'road-view', 'settings']) {
            final item = _item(key);
            expect(item.hitTestable(), findsOneWidget, reason: key);
            final itemSize = tester.getSize(item);
            expect(itemSize.width, greaterThanOrEqualTo(48), reason: key);
            expect(itemSize.height, greaterThanOrEqualTo(48), reason: key);
            expect(
              tester
                  .getSemantics(
                    find
                        .ancestor(of: item, matching: find.byType(Semantics))
                        .first,
                  )
                  .getSemanticsData()
                  .flagsCollection
                  .isSelected,
              key == 'settings' ? Tristate.isTrue : isNot(Tristate.isTrue),
              reason: key,
            );
          }
          for (final screen in _Screen.values) {
            await _open(tester, screen);
            final web = screen == _Screen.kovapilot;
            final header = web ? _webBar : _detailHeader;
            expect(_body(screen), findsOneWidget, reason: screen.name);
            expect(
              header,
              screen == _Screen.home ? findsNothing : findsOneWidget,
              reason: screen.name,
            );
            if (web) {
              expect(_detailHeader, findsNothing, reason: screen.name);
              expect(_bar, findsNothing, reason: screen.name);
            }
            final headerRect = screen == _Screen.home
                ? null
                : tester.getRect(header);
            final bodyRect = tester.getRect(_body(screen));
            if (headerRect != null) {
              expect(
                bodyRect.top,
                greaterThanOrEqualTo(headerRect.bottom - .01),
                reason: screen.name,
              );
            }
            expect(
              bodyRect.bottom,
              web
                  ? closeTo(size.height, .01)
                  : lessThanOrEqualTo(barRect.top + .01),
              reason: screen.name,
            );
            expect(
              bodyRect.height,
              greaterThan(80),
              reason: 'short landscape still gives ${screen.name} a viewport',
            );
            final before = _position(tester, screen).pixels;
            await tester.drag(_body(screen), const Offset(0, -320));
            await tester.pumpAndSettle();
            if (_position(tester, screen).maxScrollExtent > 0) {
              expect(
                _position(tester, screen).pixels,
                greaterThan(before),
                reason: screen.name,
              );
            }
            if (!web) {
              expect(
                tester.getRect(_bar),
                barRect,
                reason: 'body scrolling must not move the bar (${screen.name})',
              );
            }
            if (headerRect != null) {
              expect(
                tester.getRect(header),
                headerRect,
                reason: 'nor the header (${screen.name})',
              );
              expect(
                find.byKey(const ValueKey('settings-back')).hitTestable(),
                findsOneWidget,
                reason: screen.name,
              );
            }
            expect(
              _item('settings').hitTestable(),
              web ? findsNothing : findsOneWidget,
              reason: screen.name,
            );
            expect(tester.takeException(), isNull);
          }
          semantics.dispose();
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }
  }

  testWidgets('each settings screen keeps its scroll position', (tester) async {
    final gateway = GatewayController();
    final settings = SettingsController(store: MemorySettingsStore());
    addTearDown(gateway.dispose);
    addTearDown(settings.dispose);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await _pump(
      tester,
      gateway,
      settings,
      size: const Size(320, 640),
      scale: 2,
      brightness: Brightness.light,
    );
    await tester.drag(_body(_Screen.home), const Offset(0, -300));
    await tester.pumpAndSettle();
    // Where a person stops to tap the card's links (the helpers would scroll
    // further to an unbuilt link otherwise).
    final card = find.byKey(const ValueKey('settings-more-card'));
    await tester.scrollUntilVisible(
      card,
      100,
      scrollable: find
          .descendant(
            of: _body(_Screen.home),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    final homePosition = _position(tester, _Screen.home).pixels;
    expect(homePosition, greaterThan(0));
    for (final screen in [_Screen.install, _Screen.more]) {
      await _open(tester, screen);
      await tester.drag(_body(screen), const Offset(0, -300));
      await tester.pumpAndSettle();
      final position = _position(tester, screen).pixels;
      expect(position, greaterThan(0), reason: screen.name);
      await _open(tester, _Screen.home);
      expect(
        _position(tester, _Screen.home).pixels,
        closeTo(homePosition, 1),
        reason: 'back from ${screen.name}',
      );
      await _open(tester, screen);
      expect(
        _position(tester, screen).pixels,
        closeTo(position, 1),
        reason: screen.name,
      );
      await _open(tester, _Screen.home);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
