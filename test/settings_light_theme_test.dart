import 'dart:io';
import 'package:kovalink/src/app/kova_routes.dart';
import 'package:kovalink/src/features/settings/settings_screen.dart';
import 'package:kovalink/src/settings/app_settings.dart';
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:kovalink/src/app/kova_theme.dart";
import "package:kovalink/src/app/kovalink_app.dart";

// kovalink_unified_ui_1217: the app palette is the shared kova design tokens
// v2 (KovaTheme, docs/design/kova_design_tokens.json); the driving HUD keeps
// its own HudColors. Before 12/17 these expected the HUD's paper and teal.

double _contrast(Color foreground, Color background) {
  final a = foreground.computeLuminance();
  final b = background.computeLuminance();
  return (a > b ? a + 0.05 : b + 0.05) / (a > b ? b + 0.05 : a + 0.05);
}

void main() {
  test("legacy dark theme caller receives the same paper and teal palette", () {
    for (final requested in Brightness.values) {
      final theme = KovaLinkApp.theme(requested);
      expect(theme.brightness, Brightness.light);
      expect(theme.scaffoldBackgroundColor, KovaTheme.paper);
      expect(theme.colorScheme.onSurface, KovaTheme.ink);
      expect(theme.colorScheme.primary, KovaTheme.accent);
      expect(theme.cardTheme.color, KovaTheme.surface);
      expect(theme.dividerTheme.color, KovaTheme.divider);
      expect(theme.textTheme.bodyMedium!.color, KovaTheme.ink);
      expect(theme.inputDecorationTheme.fillColor, Colors.white);
      expect(theme.navigationBarTheme.indicatorColor, KovaTheme.accentTint);
    }
  });

  test("status text and teal button labels remain readable on paper", () {
    for (final foreground in [
      KovaTheme.ink,
      KovaTheme.muted,
      KovaTheme.accentText,
      KovaTheme.warning,
      KovaTheme.danger,
      KovaTheme.pending,
    ]) {
      expect(_contrast(foreground, KovaTheme.paper), greaterThanOrEqualTo(4.5));
    }
    expect(
      _contrast(Colors.white, KovaTheme.accent),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets("saved dark preference cannot darken actual settings routes", (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final store = MemorySettingsStore({"appTheme": "dark", "demoMode": false});
    await tester.pumpWidget(
      KovaLinkApp(
        settingsStore: store,
        storageRoot: () async => Directory.systemTemp,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.light,
    );
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    for (final route in [
      KovaRoutes.settingsApp,
      KovaRoutes.settingsSession,
      KovaRoutes.settingsKovapilot,
      KovaRoutes.settingsInstall,
    ]) {
      navigator.pushNamed(route);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final context = tester.element(find.byType(SettingsScreen).last);
      expect(
        ModalRoute.of(context)?.settings.name,
        route == KovaRoutes.settingsSession
            ? KovaRoutes.settingsKovapilot
            : route,
      );
      expect(find.byKey(const ValueKey('session-card')), findsNothing);
      expect(Theme.of(context).brightness, Brightness.light);
      expect(Theme.of(context).scaffoldBackgroundColor, KovaTheme.paper);
      expect(Theme.of(context).colorScheme.onSurface, KovaTheme.ink);
      navigator.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(store.data!["appTheme"], "dark");
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets("dialogs and modal sheets inherit paper even on a dark device", (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: KovaLinkApp.theme(Brightness.dark),
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                FilledButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const AlertDialog(
                      title: Text("확인"),
                      content: Text("설정을 확인하세요"),
                    ),
                  ),
                  child: const Text("dialog"),
                ),
                OutlinedButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) =>
                        const SizedBox(height: 180, child: Text("sheet")),
                  ),
                  child: const Text("open sheet"),
                ),
                Switch(value: true, onChanged: (_) {}),
                Slider(value: 0.5, onChanged: (_) {}),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text("dialog"));
    await tester.pumpAndSettle();
    final dialog = tester.element(find.byType(AlertDialog));
    expect(Theme.of(dialog).brightness, Brightness.light);
    final dialogMaterial = tester.widget<Material>(
      find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first,
    );
    expect(dialogMaterial.color, KovaTheme.paper);
    expect(
      DefaultTextStyle.of(tester.element(find.text("설정을 확인하세요"))).style.color,
      KovaTheme.ink,
    );
    Navigator.of(dialog).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text("open sheet"));
    await tester.pumpAndSettle();
    final sheet = tester.element(find.byType(BottomSheet));
    expect(Theme.of(sheet).brightness, Brightness.light);
    final sheetMaterial = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(sheetMaterial.color, KovaTheme.paper);
    expect(tester.takeException(), isNull);
  });
}
