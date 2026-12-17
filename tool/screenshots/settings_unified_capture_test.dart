// kovalink_unified_ui_1217: review captures of the 앱 tab in the approved
// unified style, its choice sheet, and the kovapilot / 설치 안내 tabs under the
// same theme. In-memory settings and an example registered comma only; no
// endpoint is contacted. '연결됨' is set on the controller for the picture.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/app/kova_routes.dart';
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
      addTearDown(gateway.dispose);
      addTearDown(settings.dispose);
      addTearDown(link.dispose);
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
            home: KovaPage(
              title: '설정',
              child: SettingsScreen(
                controller: gateway,
                settings: settings,
                link: link,
                initialTab: SettingsTab.app,
                onOpenConnect: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await saveBoundary(tester, boundary, '${name}_app_0');
      final list = find.byType(Scrollable).last;
      for (var page = 1; page <= 6; page++) {
        await tester.drag(list, Offset(0, -(size.height - 200)));
        await tester.pumpAndSettle();
        await saveBoundary(tester, boundary, '${name}_app_$page');
      }
      final unit = find.byKey(const ValueKey('setting-unit'));
      await tester.ensureVisible(unit);
      await tester.pumpAndSettle();
      await tester.tap(unit);
      await tester.pumpAndSettle();
      await saveBoundary(tester, boundary, '${name}_sheet');
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      for (final (label, shot) in [
        ('kovapilot', 'kovapilot'),
        ('설치 안내', 'install'),
      ]) {
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, label))
            .onPressed!();
        await tester.pumpAndSettle();
        await saveBoundary(tester, boundary, '${name}_$shot');
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
