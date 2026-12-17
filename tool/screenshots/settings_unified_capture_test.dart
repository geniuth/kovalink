// kovalink_unified_ui_1217 / kovalink_mockup_1217: review captures of the
// settings screens of the approved 시안 01 — the summary (앱 설정), 더 많은 앱
// 설정, 콤마 설정 웹 and 설치 안내 with the bottom bar, the choice sheet and the
// 앱 정보 sheet. Flutter's own rendering in a test (real fonts), not the APK
// on a phone. In-memory settings and an example registered comma only; no
// endpoint is contacted. '연결됨' is set on the controller for the picture.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/app/kovalink_app.dart';
import 'package:kovalink/src/features/settings/settings_screen.dart';
import 'package:kovalink/src/network/comma_registry.dart';
import 'package:kovalink/src/network/gateway_pin.dart';
import 'package:kovalink/src/services/comma_link.dart';
import 'package:kovalink/src/services/gateway_controller.dart';
import 'package:kovalink/src/settings/app_settings.dart';
import 'shot_support.dart';

void main() {
  for (final (name, size, scale) in [
    ('mockup390', const Size(390, 844), 1.0),
    ('phone412', const Size(412, 915), 1.0),
    ('narrow320', const Size(320, 640), 1.0),
    ('largefont2', const Size(320, 640), 2.0),
    ('landscape915', const Size(915, 412), 1.0),
  ]) {
    testWidgets('unified settings capture $name', (tester) async {
      await tester.runAsync(loadReviewFonts);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final gateway = GatewayController()..mode = GatewayMode.live;
      final settings = SettingsController(store: MemorySettingsStore());
      final link = CommaLink(
        settings: settings,
        tokens: MemoryCommaTokenStore(),
      );
      // Disposed after the tree is gone (end of the test), not by tear-down.
      await tester.runAsync(
        () => settings.update(
          (s) => s.copyWith(
            registeredComma: RegisteredComma(
              pin: GatewayPin.ofSpki(utf8.encode('capture example')),
              host: '192.168.0.5',
            ),
          ),
        ),
      );
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: KovaLinkApp.theme(Brightness.light),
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
                  link: link,
                  initialTab: SettingsTab.app,
                  onOpenConnect: () {},
                  onOpenRoadView: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final list = find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      );
      Future<void> pages(String shot) async {
        await saveBoundary(tester, boundary, '${shot}_0');
        for (var page = 1; page <= 6; page++) {
          final position = tester.state<ScrollableState>(list.first).position;
          if (position.pixels >= position.maxScrollExtent - 1) break;
          await tester.drag(
            find.byType(ListView).first,
            Offset(0, -(size.height - 260)),
          );
          await tester.pumpAndSettle();
          await saveBoundary(tester, boundary, '${shot}_$page');
        }
        tester.state<ScrollableState>(list.first).position.jumpTo(0);
        await tester.pumpAndSettle();
      }

      Future<void> tapKey(String key) async {
        final target = find.byKey(ValueKey(key));
        await tester.scrollUntilVisible(target, 200, scrollable: list.first);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await pages('${name}_home');
      // The choice sheet.
      await tapKey('setting-unit');
      await saveBoundary(tester, boundary, '${name}_sheet');
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      tester.state<ScrollableState>(list.first).position.jumpTo(0);
      await tester.pumpAndSettle();
      // 앱 정보.
      await tapKey('settings-open-app-info');
      await saveBoundary(tester, boundary, '${name}_appinfo');
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      tester.state<ScrollableState>(list.first).position.jumpTo(0);
      await tester.pumpAndSettle();
      for (final (key, shot) in [
        ('settings-open-more', 'more'),
        ('settings-open-kovaweb', 'kovapilot'),
        ('settings-open-install', 'install'),
      ]) {
        await tapKey(key);
        if (shot == 'more') {
          await pages('${name}_more');
        } else {
          await saveBoundary(tester, boundary, '${name}_$shot');
        }
        await tester.tap(find.byKey(const ValueKey('settings-back')));
        await tester.pumpAndSettle();
        tester.state<ScrollableState>(list.first).position.jumpTo(0);
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      link.dispose();
      gateway.dispose();
      settings.dispose();
    });
  }
}
