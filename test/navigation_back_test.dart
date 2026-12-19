// Back navigation: every full-screen page is a route, so the Android back
// button, the Android 13+ predictive back gesture and the iOS edge swipe
// all walk back to the drive screen; only the drive screen leaves the app.
// kovalink_mockup_1217 (승인 시안 01): a settings detail (콤마 설정 웹, 설치 안내,
// 더 많은 앱 설정) comes back to the settings summary first.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/app/kova_routes.dart';
import 'package:kovalink/src/app/kovalink_app.dart';
import 'package:kovalink/src/services/auto_connect_controller.dart';
import 'package:kovalink/src/settings/app_settings.dart';
import 'package:kovalink/src/vehicle_pack/safe_zip_reader.dart';

import 'support/fake_auto_connect.dart';

/// Every route on the app navigator, bottom first.
class _Stack extends NavigatorObserver {
  final routes = <Route<dynamic>>[];

  /// Names of the full-screen pages (dialogs left out).
  List<String?> get pages => [
    for (final r in routes)
      if (r is PageRoute) r.settings.name,
  ];

  int get popups => routes.whereType<PopupRoute<dynamic>>().length;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      routes.add(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      routes.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      routes.remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    routes[routes.indexOf(oldRoute!)] = newRoute!;
  }
}

/// Platform calls the app makes (SystemNavigator.pop = the app closes).
class _Platform {
  _Platform(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
  }

  final calls = <MethodCall>[];

  bool get closed => calls.any((c) => c.method == 'SystemNavigator.pop');

  /// Last answer to "does Flutter handle back?" (false lets Android run its
  /// own predictive back-to-home animation).
  bool? get frameworkHandlesBack =>
      calls
              .lastWhere(
                (c) => c.method == 'SystemNavigator.setFrameworkHandlesBack',
                orElse: () => const MethodCall('none'),
              )
              .arguments
          as bool?;
}

/// Lets a page slide in or out (the platform transitions take 450 ms).
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<_Stack> _pumpApp(
  WidgetTester tester, {
  AutoConnectController Function()? autoConnect,
  Future<Uint8List?> Function()? picker,
}) async {
  tester.view.physicalSize = const Size(800, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final stack = _Stack();
  await tester.pumpWidget(
    KovaLinkApp(
      settingsStore: MemorySettingsStore(),
      storageRoot: () async => Directory.systemTemp,
      navigatorObservers: [stack],
      modelPicker: picker ?? () async => null,
      autoConnectBuilder: autoConnect == null ? null : (_, _) => autoConnect(),
    ),
  );
  await tester.pump();
  await tester.pump();
  return stack;
}

/// Unmounts the app (stops the demo and 자동 연결 timers).
Future<void> _done(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await _settle(tester);
}

Future<Object?> _backGesture(
  WidgetTester tester,
  String method, [
  double progress = 0,
]) async {
  const codec = StandardMethodCodec();
  Object? result;
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    SystemChannels.backGesture.name,
    codec.encodeMethodCall(
      MethodCall(
        method,
        method.endsWith('Gesture') && method != 'startBackGesture'
            ? null
            : <String, Object?>{
                'touchOffset': <double>[5 + 300 * progress, 300],
                'progress': progress,
                'swipeEdge': 0,
              },
      ),
    ),
    (data) => result = data == null ? null : codec.decodeEnvelope(data),
  );
  return result;
}

ModalRoute<dynamic> _routeOf(WidgetTester tester, Finder finder) =>
    ModalRoute.of(tester.element(finder))!;

/// kovalink_mockup_1217: no tab bar; the settings summary's buttons
/// (kovaweb = 콤마 설정 웹 열기, install, diagnostics, more = 더 많은 앱 설정).
Finder _summary(String key) => find.byKey(ValueKey('settings-open-$key'));

void main() {
  testWidgets('background resume clears nested pages and dialogs to drive', (
    tester,
  ) async {
    final stack = await _pumpApp(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.tap(find.byTooltip('설정'));
    await _settle(tester);
    final navigator = stack.navigator!;
    navigator.pushNamed(KovaRoutes.diagnostics);
    await _settle(tester);
    showDialog<void>(
      context: navigator.context,
      builder: (_) => const AlertDialog(title: Text('resume test')),
    );
    await _settle(tester);
    expect(stack.pages.length, 3);
    expect(stack.popups, 1);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await _settle(tester);
    expect(stack.pages, [KovaRoutes.drive]);
    expect(stack.popups, 0);
    expect(find.byTooltip('설정'), findsOneWidget);
    await _done(tester);
  });

  testWidgets('inactive-only interruption keeps settings', (tester) async {
    final stack = await _pumpApp(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.tap(find.byTooltip('설정'));
    await _settle(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    await _done(tester);
  });

  testWidgets('resume on drive retains the existing route', (tester) async {
    final stack = await _pumpApp(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final route = stack.routes.single;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await _settle(tester);
    expect(stack.routes, [route]);
    await _done(tester);
  });

  testWidgets('the app opens on the drive screen and back there closes it', (
    tester,
  ) async {
    final platform = _Platform(tester);
    final stack = await _pumpApp(tester);
    expect(stack.pages, [KovaRoutes.drive]);
    expect(find.byTooltip('설정'), findsOneWidget);
    await _systemBack(tester);
    expect(platform.closed, isTrue);
    await _done(tester);
  });

  testWidgets('settings opens as a page and back returns to the drive', (
    tester,
  ) async {
    final platform = _Platform(tester);
    // The app tells Android whether Flutter takes back only once running.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final stack = await _pumpApp(tester);
    expect(platform.frameworkHandlesBack, isNot(isTrue));
    await tester.tap(find.byTooltip('설정'));
    await _settle(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    expect(find.byKey(const ValueKey('settings-nav')), findsOneWidget);
    expect(platform.frameworkHandlesBack, isTrue);

    await _systemBack(tester);
    expect(stack.pages, [KovaRoutes.drive]);
    expect(find.byKey(const ValueKey('settings-nav')), findsNothing);
    expect(find.byTooltip('설정'), findsOneWidget);
    expect(platform.closed, isFalse);
    // Back on the drive screen is the system's again (back to home).
    expect(platform.frameworkHandlesBack, isFalse);
    await _done(tester);
  });

  testWidgets(
    'kovapilot header opens device connection and system back returns to same tab',
    (tester) async {
      final platform = _Platform(tester);
      final stack = await _pumpApp(tester);
      await tester.tap(find.byTooltip('설정'));
      await _settle(tester);
      await tester.tap(_summary('kovaweb'));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('kova-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('kova-open-connect')));
      await _settle(tester);
      expect(stack.pages, [
        KovaRoutes.drive,
        KovaRoutes.settingsKovapilot,
        KovaRoutes.connect,
      ]);
      expect(find.byTooltip(KovaRoutes.backToSettings), findsOneWidget);
      await _systemBack(tester);
      expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsKovapilot]);
      expect(
        find.byKey(const ValueKey('kova-settings-header')),
        findsOneWidget,
      );
      expect(platform.closed, isFalse);
      await _done(tester);
    },
  );

  // kovalink_mockup_1217 (승인 시안 01): 콤마 설정 웹 and 설치 안내 replace the
  // summary; back, the back arrow or the bottom bar's 설정 is the summary,
  // and only back from the summary is the drive screen. kovaweb_fullview_1218
  // (janpoo 12/18 07:47): 콤마 설정 웹 has no bottom bar - back or its bar's
  // back arrow.
  testWidgets('settings details replace the summary: back is the summary, '
      'then the drive', (tester) async {
    final platform = _Platform(tester);
    final stack = await _pumpApp(tester);
    await tester.tap(find.byTooltip('설정'));
    await _settle(tester);
    expect(find.text('연결 상태'), findsNothing);
    expect(find.byKey(const ValueKey('session-card')), findsNothing);
    expect(find.byKey(const ValueKey('settings-connect-entry')), findsNothing);
    await tester.tap(_summary('install'));
    await _settle(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsInstall]);
    expect(find.byKey(const ValueKey('install-address')), findsOneWidget);
    await _systemBack(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    await tester.tap(_summary('kovaweb'));
    await _settle(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsKovapilot]);
    expect(find.byKey(const ValueKey('kova-settings-header')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-nav')), findsOneWidget);
    await _systemBack(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    await tester.tap(_summary('kovaweb'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('settings-back')));
    await _settle(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    await tester.tap(_summary('more'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('setting-lanes')), findsOneWidget);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    await _systemBack(tester);
    expect(find.byKey(const ValueKey('setting-lanes')), findsNothing);
    expect(find.byKey(const ValueKey('settings-app-heading')), findsOneWidget);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    await _systemBack(tester);
    expect(stack.pages, [KovaRoutes.drive]);
    expect(find.byTooltip('설정'), findsOneWidget);
    expect(platform.closed, isFalse);
    await _done(tester);
  });

  // kovalink_mockup_1217: the bottom bar's 로드뷰 (tooltip 주행 화면으로
  // 돌아가기) took over the page header's back button. kovaweb_fullview_1218
  // (janpoo 12/18 07:47): 콤마 설정 웹 has no bottom bar, so from there it is
  // the back arrow to the summary first, then its 로드뷰.
  testWidgets('the bottom bar 로드뷰 goes to the drive screen from the '
      'settings screens that have the bar', (tester) async {
    final stack = await _pumpApp(tester);
    await tester.tap(find.byTooltip('설정'));
    await _settle(tester);
    await tester.tap(_summary('kovaweb'));
    await _settle(tester);
    expect(find.byTooltip(KovaRoutes.backToDrive), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings-back')));
    await _settle(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    await tester.tap(find.byTooltip(KovaRoutes.backToDrive));
    await _settle(tester);
    expect(stack.pages, [KovaRoutes.drive]);

    // 장치 연결 opens from the kovapilot bar: its back button returns there.
    // Settings reopens on the summary, the screen it was left from.
    await tester.tap(find.byTooltip('설정'));
    await _settle(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    await tester.tap(_summary('kovaweb'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('kova-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kova-open-connect')));
    await _settle(tester);
    expect(stack.pages, [
      KovaRoutes.drive,
      KovaRoutes.settingsKovapilot,
      KovaRoutes.connect,
    ]);
    await tester.tap(find.byTooltip(KovaRoutes.backToSettings));
    await _settle(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsKovapilot]);
    await tester.tap(find.byKey(const ValueKey('settings-back')));
    await _settle(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    await tester.tap(find.byTooltip(KovaRoutes.backToDrive));
    await _settle(tester);
    expect(stack.pages, [KovaRoutes.drive]);
    await _done(tester);
  });

  testWidgets('장치 연결 from settings and from the 자동 연결 chip', (tester) async {
    final platform = _Platform(tester);
    final stack = await _pumpApp(
      tester,
      autoConnect: () => AutoConnectController(
        target: FakeTarget(),
        probe: FakeProbe(),
        listNetworks: () async => const [],
      ),
    );
    expect(find.byTooltip('장치 연결'), findsNothing);
    await tester.tap(find.byTooltip('설정'));
    await _settle(tester);
    await tester.tap(_summary('kovaweb'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('kova-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('kova-open-connect')));
    await _settle(tester);
    expect(stack.pages, [
      KovaRoutes.drive,
      KovaRoutes.settingsKovapilot,
      KovaRoutes.connect,
    ]);
    expect(find.byKey(const ValueKey('auto-connect-panel')), findsOneWidget);
    await _systemBack(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsKovapilot]);
    await _systemBack(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    // kovalink_mockup_1217: the summary's 장치 연결 관리 and the bottom bar's
    // 연결 open the same page.
    for (final key in ['settings-open-connect', 'settings-nav-connect']) {
      await tester.tap(find.byKey(ValueKey(key)));
      await _settle(tester);
      expect(stack.pages, [
        KovaRoutes.drive,
        KovaRoutes.settingsApp,
        KovaRoutes.connect,
      ], reason: key);
      await _systemBack(tester);
      expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    }
    await _systemBack(tester);
    expect(stack.pages, [KovaRoutes.drive]);

    await tester.tap(find.byKey(const ValueKey('auto-connect-chip')));
    await _settle(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.connect]);
    await _systemBack(tester);
    expect(stack.pages, [KovaRoutes.drive]);
    expect(platform.closed, isFalse);
    await _done(tester);
  });

  testWidgets('진단 is a deeper page: back returns to settings first', (
    tester,
  ) async {
    final stack = await _pumpApp(tester);
    await tester.tap(find.byTooltip('설정'));
    await _settle(tester);
    // kovalink_mockup_1217: the summary's 진단 link and 더 많은 앱 설정's 진단
    // row open the same page.
    await tester.tap(_summary('diagnostics'));
    await _settle(tester);
    expect(stack.pages, [
      KovaRoutes.drive,
      KovaRoutes.settingsApp,
      KovaRoutes.diagnostics,
    ]);
    expect(find.byKey(const ValueKey('diagnostics-copy')), findsOneWidget);
    expect(find.byTooltip(KovaRoutes.backToSettings), findsOneWidget);

    await _systemBack(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    expect(find.byKey(const ValueKey('settings-nav')), findsOneWidget);
    await tester.tap(_summary('more'));
    await _settle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('diagnostics-entry')));
    await tester.tap(find.byKey(const ValueKey('diagnostics-entry')));
    await _settle(tester);
    expect(stack.pages, [
      KovaRoutes.drive,
      KovaRoutes.settingsApp,
      KovaRoutes.diagnostics,
    ]);
    await tester.tap(find.byTooltip(KovaRoutes.backToSettings));
    await _settle(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    expect(find.byKey(const ValueKey('diagnostics-entry')), findsOneWidget);
    await _systemBack(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    expect(find.byKey(const ValueKey('settings-app-heading')), findsOneWidget);
    await _systemBack(tester);
    expect(stack.pages, [KovaRoutes.drive]);
    await _done(tester);
  });

  // kovalink_mockup_1217: 차량 모델 가져오기 is on 더 많은 앱 설정, so back walks
  // the dialog, 더 많은 앱 설정, the summary, the drive screen, then the app.
  testWidgets('a dialog closes first, then 더 많은 앱 설정 and the summary; '
      'then back closes the app', (tester) async {
    final platform = _Platform(tester);
    final stack = await _pumpApp(
      tester,
      picker: () async => throw const ModelPackRejection(
        'archive-too-large',
        '파일이 너무 커요. 32 MB 이하만 가져올 수 있어요.',
      ),
    );
    // 차량 모델 가져오기 lives in the settings 앱 tab (no drive-screen button).
    expect(find.byTooltip('차량 모델 가져오기'), findsNothing);
    await tester.tap(find.byTooltip('설정'));
    await _settle(tester);
    await tester.tap(_summary('more'));
    await _settle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('model-import')));
    await tester.tap(find.byKey(const ValueKey('model-import')));
    await _settle(tester);
    expect(find.text('가져오지 못했어요'), findsOneWidget);
    expect(stack.popups, 1);

    await _systemBack(tester);
    expect(find.text('가져오지 못했어요'), findsNothing);
    expect(stack.popups, 0);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    expect(find.byKey(const ValueKey('model-import')), findsOneWidget);
    expect(platform.closed, isFalse);

    await _systemBack(tester);
    expect(find.byKey(const ValueKey('model-import')), findsNothing);
    expect(find.byKey(const ValueKey('settings-app-heading')), findsOneWidget);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);

    await _systemBack(tester);
    expect(stack.pages, [KovaRoutes.drive]);
    expect(platform.closed, isFalse);

    await _systemBack(tester);
    expect(platform.closed, isTrue);
    await _done(tester);
  });

  // kovalink_mockup_1217: through the summary, as from any settings detail.
  testWidgets('a link straight to a settings tab backs out through the '
      'summary to drive', (tester) async {
    tester.platformDispatcher.defaultRouteNameTestValue =
        KovaRoutes.settingsKovapilot;
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    final stack = await _pumpApp(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsKovapilot]);
    expect(find.byKey(const ValueKey('kova-settings-header')), findsOneWidget);
    await _systemBack(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    await _systemBack(tester);
    expect(stack.pages, [KovaRoutes.drive]);
    await _done(tester);
  });

  testWidgets('Android predictive back: the page follows the gesture', (
    tester,
  ) async {
    final platform = _Platform(tester);
    final stack = await _pumpApp(tester);
    // On the drive screen Flutter does not take the gesture: Android shows
    // its own back-to-home animation and closes the app.
    expect(await _backGesture(tester, 'startBackGesture'), isFalse);

    // kovalink_mockup_1217: from the settings summary (a detail's back is
    // the summary, see above).
    await tester.tap(find.byTooltip('설정'));
    await _settle(tester);
    final page = _routeOf(tester, find.byKey(const ValueKey('settings-nav')));
    expect(await _backGesture(tester, 'startBackGesture'), isTrue);
    await _backGesture(tester, 'updateBackGestureProgress', 0.5);
    await tester.pump();
    expect(page.animation!.value, lessThan(1));
    expect(find.byTooltip('설정'), findsOneWidget, reason: 'drive shows under');

    // Let go before committing: the page comes back.
    await _backGesture(tester, 'cancelBackGesture');
    await _settle(tester);
    expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);
    expect(page.animation!.value, 1);

    await _backGesture(tester, 'startBackGesture');
    await _backGesture(tester, 'updateBackGestureProgress', 0.6);
    await tester.pump();
    await _backGesture(tester, 'commitBackGesture');
    await _settle(tester);
    expect(stack.pages, [KovaRoutes.drive]);
    expect(platform.closed, isFalse);
    await _done(tester);
  });

  // kovalink_mockup_1217: from the summary. A detail's way back is its back
  // arrow (the swipe would skip the summary, so it is off there).
  testWidgets(
    'iOS edge swipe goes back to the drive screen from the summary',
    (tester) async {
      final stack = await _pumpApp(tester);
      await tester.tap(find.byTooltip('설정'));
      await _settle(tester);
      await tester.tap(_summary('kovaweb'));
      await _settle(tester);
      expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsKovapilot]);
      final swipe = await tester.startGesture(const Offset(5, 300));
      await swipe.moveBy(const Offset(40, 0));
      await tester.pump();
      await swipe.moveBy(const Offset(500, 0));
      await tester.pump();
      await swipe.up();
      await _settle(tester);
      expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsKovapilot]);
      await tester.tap(find.byKey(const ValueKey('settings-back')));
      await _settle(tester);
      expect(stack.pages, [KovaRoutes.drive, KovaRoutes.settingsApp]);

      final gesture = await tester.startGesture(const Offset(5, 300));
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(500, 0));
      await tester.pump();
      await gesture.up();
      await _settle(tester);
      expect(stack.pages, [KovaRoutes.drive]);
      expect(find.byTooltip('설정'), findsOneWidget);
      await _done(tester);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
}
