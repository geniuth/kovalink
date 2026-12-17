// kovaweb_fullview_1218 (janpoo 12/18 07:47): review captures of 콤마 설정 웹 -
// one bar over the page - at phone sizes, with the system's bars marked as
// gray bands (status bar on top, navigation / gesture bar at the bottom, a
// camera cutout on the side; not drawn by the app), in three states: the page
// (a painted stand-in with a blue edge, not kovaweb itself), the page loading
// and a page that does not open (접속 시도). Flutter's own rendering in a
// test (real fonts), not the APK on a phone. In-memory settings and an
// example registered comma only; nothing is contacted. Runs on the code
// before this change as well (the 'before' captures).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/app/kovalink_app.dart';
import 'package:kovalink/src/features/settings/kovaweb_tab.dart';
import 'package:kovalink/src/features/settings/settings_screen.dart';
import 'package:kovalink/src/network/comma_registry.dart';
import 'package:kovalink/src/network/gateway_pin.dart';
import 'package:kovalink/src/services/comma_link.dart';
import 'package:kovalink/src/services/gateway_controller.dart';
import 'package:kovalink/src/settings/app_settings.dart';
import '../../test/support/kovaweb_page_fakes.dart';
import '../../test/support/settings_nav.dart';
import 'shot_support.dart';

/// Where the page is drawn: its edge in blue.
class _StandIn extends StatelessWidget {
  const _StandIn();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xFFE3F2FD),
      border: Border.all(color: const Color(0xFF1565C0), width: 3),
    ),
    child: const Center(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Text(
          'kovaweb 페이지가 들어가는 자리\n(시험용 대역, 실제 웹 화면 아님)',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFF0D47A1), fontSize: 16, height: 1.5),
        ),
      ),
    ),
  );
}

/// A system bar's area, marked; it takes no touches. Material gives its label
/// the app's text style (Korean font), as under the pages.
Widget _band(String label) => IgnorePointer(
  child: Material(
    color: const Color(0xB3000000),
    child: Center(
      child: Text(
        label,
        maxLines: 1,
        style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 11),
      ),
    ),
  ),
);

void main() {
  for (final (name, size, padding, scale) in [
    (
      'phone412',
      const Size(412, 915),
      const EdgeInsets.only(top: 24, bottom: 48),
      1.0,
    ),
    (
      'gesture393',
      const Size(393, 852),
      const EdgeInsets.only(top: 47, bottom: 34),
      1.0,
    ),
    (
      'narrow320',
      const Size(320, 640),
      const EdgeInsets.only(top: 24, bottom: 16),
      1.0,
    ),
    (
      'largefont2',
      const Size(320, 640),
      const EdgeInsets.only(top: 24, bottom: 16),
      2.0,
    ),
    (
      'landscape915',
      const Size(915, 412),
      const EdgeInsets.only(left: 48, bottom: 24),
      1.0,
    ),
  ]) {
    for (final state in ['page', 'loading', 'problem']) {
      testWidgets('kovaweb full view capture ${name}_$state', (tester) async {
        await tester.runAsync(loadReviewFonts);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final gateway = GatewayController()..mode = GatewayMode.live;
        // The registered comma from the start, as the layout tests have it
        // (kovaweb_fullview_1218_test.dart).
        final settings = SettingsController(
          store: MemorySettingsStore(),
          initial: AppSettings(
            registeredComma: RegisteredComma(
              pin: GatewayPin.ofSpki(utf8.encode('capture example')),
              host: '192.168.0.5',
            ),
          ),
        );
        final link = CommaLink(
          settings: settings,
          tokens: MemoryCommaTokenStore(),
        );
        final stores = PageStores();
        final keeper = KovawebCookieKeeper(settings: settings, stores: stores);
        final surfaces = <PageSurface>[];
        final boundary = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: KovaLinkApp.theme(Brightness.light),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  padding: padding,
                  viewPadding: padding,
                  textScaler: TextScaler.linear(scale),
                ),
                child: Stack(
                  children: [
                    child!,
                    if (padding.top > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: padding.top,
                        child: _band('상태 표시줄'),
                      ),
                    if (padding.bottom > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: padding.bottom,
                        child: _band('시스템 내비게이션 · 제스처'),
                      ),
                    if (padding.left > 0)
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: padding.left,
                        child: _band('카메라'),
                      ),
                  ],
                ),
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
                    kovawebCookies: keeper,
                    kovawebSurfaceFactory: (host) {
                      final made = PageSurface(
                        host,
                        stores,
                        failLoad: state == 'problem',
                        painted: const _StandIn(),
                      );
                      surfaces.add(made);
                      return made;
                    },
                    onOpenConnect: () {},
                    onOpenRoadView: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await openSettingsTab(tester, SettingsTab.kovapilot);
        switch (state) {
          case 'page':
            surfaces.single.finish();
            await tester.pumpAndSettle();
          case 'problem':
            await tester.pumpAndSettle();
          default:
            await tester.pump(const Duration(milliseconds: 300));
        }
        await saveBoundary(tester, boundary, 'kovaweb_${name}_$state');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        keeper.dispose();
        link.dispose();
        gateway.dispose();
        settings.dispose();
      });
    }
  }
}
