import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/features/settings/settings_screen.dart'
    show SettingsScreen;
import 'package:kovalink/src/settings/app_settings.dart' show SettingsTab;

// kovalink_mockup_1217 (janpoo 12/17 21:50, 승인 시안 01): the settings screen
// has no tab bar. The 앱 tab is the summary; 콤마 설정 웹 열기 and the 설치 안내
// link open the other tabs, 더 많은 앱 설정 holds the settings that left the
// summary, and back or the bottom bar's 설정 returns to the summary (from 콤마
// 설정 웹, its bar's back arrow). These helpers walk that way so the tests
// keep checking the same features.

/// Back to the summary from any settings screen: the bottom bar's 설정, or
/// on 콤마 설정 웹 - which has no bottom bar and no detail header, only its
/// one bar over the page (kovaweb_fullview_1218, janpoo 12/18 07:47) - that
/// bar's back arrow, as a person goes back there.
Future<void> settingsHome(WidgetTester tester) async {
  if (find.byKey(const ValueKey('kova-open-connect')).evaluate().isNotEmpty &&
      find.byKey(const ValueKey('kova-more')).evaluate().isNotEmpty) {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }
  final webBack = find.descendant(
    of: find.byKey(const ValueKey('kova-settings-header')),
    matching: find.byKey(const ValueKey('settings-back')),
  );
  if (webBack.evaluate().isNotEmpty) {
    expect(find.byKey(const ValueKey('settings-nav')), findsOneWidget);
    await tester.tap(webBack);
    await _settle(tester);
    return;
  }
  final home = find.byKey(const ValueKey('settings-nav-settings'));
  if (home.evaluate().isEmpty) return;
  if (find.byKey(const ValueKey('settings-detail-header')).evaluate().isEmpty) {
    return;
  }
  await tester.tap(home);
  await _settle(tester);
}

/// Opens [tab] the way a person does now: from the summary.
Future<void> openSettingsTab(WidgetTester tester, SettingsTab tab) async {
  await settingsHome(tester);
  switch (tab) {
    case SettingsTab.app:
      return;
    case SettingsTab.session || SettingsTab.kovapilot:
      await tapSettingsKey(tester, 'settings-open-kovaweb');
    case SettingsTab.install:
      await tapSettingsKey(tester, 'settings-open-install');
  }
}

/// 더 많은 앱 설정 from the summary.
Future<void> openMoreSettings(WidgetTester tester) async {
  await settingsHome(tester);
  await tapSettingsKey(tester, 'settings-open-more');
}

/// Scrolls [key] into view (from the top of the settings list when it is
/// not on screen, as a person scrolls), taps it, and lets the screen change.
Future<void> tapSettingsKey(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key));
  if (target.evaluate().isEmpty) {
    final list = find
        .descendant(
          of: find.byType(SettingsScreen),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        )
        .first;
    final position = tester.state<ScrollableState>(list).position;
    position.jumpTo(position.minScrollExtent);
    await tester.pump();
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(target, 200, scrollable: list);
    }
  }
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await _settle(tester);
}

/// The settings screens animate only route changes; never wait on endless
/// animations elsewhere (the drive screen, progress indicators).
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}
