// Recording platform, not Android WebView TLS or WKWebView execution.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/features/settings/kovaweb_policy.dart';
import 'package:kovalink/src/features/settings/kovaweb_tab.dart';
import 'package:kovalink/src/network/gateway_pin.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

class Recorder extends WebViewPlatform {
  final calls = <String>[];
  final gates = <String, Completer<void>>{};
  Future<void> step(String name) async {
    calls.add(name);
    await gates[name]?.future;
  }

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => Delegate(params, this);
  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => Controller(params, this);
}

class Delegate extends PlatformNavigationDelegate {
  Delegate(super.params, this.r) : super.implementation();
  final Recorder r;
  @override
  Future<void> setOnNavigationRequest(NavigationRequestCallback callback) =>
      r.step('navigation');
  @override
  Future<void> setOnSSlAuthError(SslAuthErrorCallback callback) =>
      r.step('tls');
  @override
  Future<void> setOnPageFinished(PageEventCallback callback) =>
      r.step('finished');
  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback callback) =>
      r.step('resource');
  @override
  Future<void> setOnHttpError(HttpResponseErrorCallback callback) =>
      r.step('http');
}

class Controller extends PlatformWebViewController
    implements AndroidWebViewController {
  Controller(super.params, this.r) : super.implementation();
  final Recorder r;
  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) => r.step('delegate');
  @override
  Future<void> setOnJavaScriptConfirmDialog(
    Future<bool> Function(JavaScriptConfirmDialogRequest) callback,
  ) => r.step('confirm');
  @override
  Future<void> setAllowFileAccess(bool enable) => r.step('file:$enable');
  @override
  Future<void> setAllowContentAccess(bool enable) => r.step('content:$enable');
  @override
  Future<void> setGeolocationEnabled(bool enable) => r.step('location:$enable');
  @override
  Future<void> setJavaScriptMode(JavaScriptMode mode) => r.step('js');
  @override
  Future<void> loadRequest(LoadRequestParams p) => r.step('load:${p.uri}');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Jar implements KovawebCookies {
  Jar(this.r);
  final Recorder r;
  @override
  Future<void> clear() => r.step('clear');
}

// Use the production controller and its real initialization/load/close path.
// Only the widget (requires a real platform view) is replaced in this test.
class HeadlessSurface extends WebViewKovawebSurface {
  HeadlessSurface(super.host);
  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  testWidgets(
    'actual adapter waits for clear, TLS registration and Android restrictions; failed isolation blocks transfer',
    (tester) async {
      final r = Recorder();
      WebViewPlatform.instance = r;
      for (final step in ['clear', 'tls', 'location:false']) {
        r.gates[step] = Completer<void>();
      }
      final pinA = GatewayPin.fromHex('aa' * 32)!;
      final pinB = GatewayPin.fromHex('bb' * 32)!;
      final target = ValueNotifier<KovawebTarget?>(
        KovawebTarget(host: '192.168.1.2', pin: pinA),
      );
      final keeper = KovawebCookieKeeper(cookies: Jar(r));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KovawebTab(
              target: target,
              cookies: keeper,
              surfaceFactory: HeadlessSurface.new,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(r.calls, ['clear']);
      r.gates['clear']!.complete();
      await tester.pump();
      expect(r.calls, ['clear', 'navigation', 'tls']);
      r.gates['tls']!.complete();
      await tester.pump();
      expect(r.calls.last, 'location:false');
      expect(r.calls.any((s) => s.startsWith('load:')), isFalse);
      r.gates['location:false']!.complete();
      await tester.pump();
      expect(r.calls, [
        'clear',
        'navigation',
        'tls',
        'finished',
        'resource',
        'http',
        'delegate',
        'confirm',
        'file:false',
        'content:false',
        'location:false',
        'js',
        'load:https://192.168.1.2:8085/',
      ]);
      target.value = KovawebTarget(host: '192.168.1.2', pin: pinB);
      await tester.pump();
      expect(
        find.text(KovawebText.problem(KovawebProblem.isolationUnavailable)),
        findsOneWidget,
      );
      expect(r.calls.where((s) => s == 'clear'), hasLength(1));
      expect(r.calls.where((s) => s.startsWith('load:')), hasLength(1));
    },
  );
}
