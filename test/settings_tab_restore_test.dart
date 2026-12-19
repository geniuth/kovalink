import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:kovalink/src/app/kova_routes.dart";
import "package:kovalink/src/app/kovalink_home.dart";
import "package:kovalink/src/app/kovalink_pages.dart";
import "package:kovalink/src/features/settings/settings_screen.dart";
import "package:kovalink/src/services/gateway_controller.dart";
import "package:kovalink/src/settings/app_settings.dart";

import "support/settings_nav.dart";

void main() {
  // kovalink_mockup_1217 (승인 시안 01): 콤마 설정 웹 and 설치 안내 replace the
  // summary. Back from them is the summary (now the last tab); leaving
  // settings from one by the bottom bar's 로드뷰 keeps it for next time.
  // kovaweb_fullview_1218 (janpoo 12/18 07:47): 콤마 설정 웹 has no bottom bar;
  // settings is left from it when the app comes back from the background
  // (KovaLinkApp pops to the drive screen then) - kept for next time alike.
  testWidgets("home reopens the last settings screen; back from a detail is "
      "the summary", (tester) async {
    final gateway = GatewayController();
    final store = MemorySettingsStore();
    final settings = SettingsController(store: store);
    addTearDown(gateway.dispose);
    addTearDown(settings.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: KovaLinkHome(controller: gateway, settings: settings),
      ),
    );
    await tester.tap(find.byTooltip("설정"));
    await tester.pumpAndSettle();
    String? route() => ModalRoute.of(
      tester.element(find.byType(SettingsScreen)),
    )?.settings.name;
    for (final tab in [SettingsTab.kovapilot, SettingsTab.install]) {
      await openSettingsTab(tester, tab);
      await tester.pumpAndSettle();
      expect(settings.value.lastSettingsTab, tab);
      expect(store.data?["lastSettingsTab"], tab.name);
      expect(route(), KovaLinkPages.settingsRoute(tab));
      if (tab == SettingsTab.kovapilot) {
        expect(find.byKey(const ValueKey("settings-nav")), findsOneWidget);
        Navigator.of(
          tester.element(find.byType(SettingsScreen)),
        ).popUntil((route) => route.isFirst);
      } else {
        await tester.tap(find.byKey(const ValueKey("settings-nav-road-view")));
      }
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsNothing);
      await tester.tap(find.byTooltip("설정"));
      await tester.pumpAndSettle();
      expect(
        find.byKey(PageStorageKey("settings-scroll-${tab.name}")),
        findsOneWidget,
      );
      expect(route(), KovaLinkPages.settingsRoute(tab));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const PageStorageKey("settings-scroll-app")),
        findsOneWidget,
      );
      expect(route(), KovaRoutes.settingsApp);
      expect(settings.value.lastSettingsTab, SettingsTab.app);
      expect(store.data?["lastSettingsTab"], SettingsTab.app.name);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsNothing);
    await tester.tap(find.byTooltip("설정"));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const PageStorageKey("settings-scroll-app")),
      findsOneWidget,
    );
    expect(route(), KovaRoutes.settingsApp);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("new controller restores tab; explicit named route wins", (
    tester,
  ) async {
    final gateway = GatewayController();
    final store = MemorySettingsStore();
    final first = SettingsController(store: store);
    await first.update((s) => s.copyWith(lastSettingsTab: SettingsTab.install));
    first.dispose();
    final settings = SettingsController(store: store);
    await settings.load();
    addTearDown(settings.dispose);
    addTearDown(gateway.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsScreen(controller: gateway, settings: settings),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const PageStorageKey("settings-scroll-install")),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        home: KovaLinkHome(controller: gateway, settings: settings),
      ),
    );
    await tester.tap(find.byTooltip("설정"));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const PageStorageKey("settings-scroll-install")),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    final pages = KovaLinkPages(controller: gateway, settings: settings);
    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: pages.onGenerateRoute,
        initialRoute: KovaRoutes.settingsKovapilot,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const PageStorageKey("settings-scroll-kovapilot")),
      findsOneWidget,
    );
    expect(settings.value.lastSettingsTab, SettingsTab.kovapilot);
    expect(store.data?["lastSettingsTab"], "kovapilot");
    await tester.pumpWidget(const SizedBox());
  });

  test(
    "legacy saved session migrates once and preserves unrelated settings",
    () async {
      final store = MemorySettingsStore({
        "lastSettingsTab": "session",
        "speedUnit": "mph",
        "showScenery": false,
        "favoriteSettingKeys": ["future.key"],
        "lastDeviceEndpoint": "http://192.168.0.40:8082",
      });
      final settings = SettingsController(store: store);
      addTearDown(settings.dispose);
      await settings.load();
      await Future<void>.delayed(Duration.zero);

      expect(settings.value.lastSettingsTab, SettingsTab.kovapilot);
      expect(store.data?["lastSettingsTab"], "kovapilot");
      expect(store.data?["speedUnit"], "mph");
      expect(settings.value.showScenery, isFalse);
      expect(settings.value.favoriteSettingKeys, {"future.key"});
      expect(settings.value.lastDeviceEndpoint, "http://192.168.0.40:8082");
      expect(store.writes, 1);

      final restored = SettingsController(store: store);
      addTearDown(restored.dispose);
      await restored.load();
      await Future<void>.delayed(Duration.zero);
      expect(restored.value.lastSettingsTab, SettingsTab.kovapilot);
      expect(restored.value, settings.value);
      expect(store.writes, 1, reason: "migration is not repeated on next load");
    },
  );

  testWidgets("legacy session route falls back to canonical kovapilot route", (
    tester,
  ) async {
    final gateway = GatewayController();
    final store = MemorySettingsStore();
    final settings = SettingsController(
      store: store,
      initial: const AppSettings(lastSettingsTab: SettingsTab.install),
    );
    addTearDown(gateway.dispose);
    addTearDown(settings.dispose);
    final pages = KovaLinkPages(controller: gateway, settings: settings);
    expect(
      KovaLinkPages.settingsRoute(SettingsTab.session),
      KovaRoutes.settingsKovapilot,
    );
    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: pages.onGenerateRoute,
        initialRoute: KovaRoutes.settingsSession,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      ModalRoute.of(tester.element(find.byType(SettingsScreen)))?.settings.name,
      KovaRoutes.settingsKovapilot,
    );
    expect(
      find.byKey(const PageStorageKey("settings-scroll-kovapilot")),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey("kova-settings-header")), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('kova-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey("kova-open-connect")), findsOneWidget);
    expect(find.byKey(const ValueKey("session-card")), findsNothing);
    expect(find.text("연결 상태"), findsNothing);
    expect(settings.value.lastSettingsTab, SettingsTab.kovapilot);
    expect(store.data?["lastSettingsTab"], "kovapilot");
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("direct initialTab.session falls back to kovapilot", (
    tester,
  ) async {
    final gateway = GatewayController();
    final store = MemorySettingsStore();
    final settings = SettingsController(
      store: store,
      initial: const AppSettings(lastSettingsTab: SettingsTab.install),
    );
    addTearDown(gateway.dispose);
    addTearDown(settings.dispose);
    var openedConnect = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsScreen(
            controller: gateway,
            settings: settings,
            initialTab: SettingsTab.session,
            onOpenConnect: () => openedConnect++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const PageStorageKey("settings-scroll-kovapilot")),
      findsOneWidget,
    );
    expect(
      find.byKey(const PageStorageKey("settings-scroll-session")),
      findsNothing,
    );
    expect(find.byKey(const ValueKey("kova-settings-header")), findsOneWidget);
    expect(find.byKey(const ValueKey("session-card")), findsNothing);
    expect(find.byKey(const ValueKey("settings-connect-entry")), findsNothing);
    expect(find.text("연결 상태"), findsNothing);
    expect(settings.value.lastSettingsTab, SettingsTab.kovapilot);
    expect(store.data?["lastSettingsTab"], "kovapilot");
    await tester.tap(find.byKey(const ValueKey('kova-more')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey("kova-open-connect")));
    await tester.tap(find.byKey(const ValueKey("kova-open-connect")));
    await tester.pump();
    expect(openedConnect, 1);
    await tester.pumpWidget(const SizedBox());
  });
}
