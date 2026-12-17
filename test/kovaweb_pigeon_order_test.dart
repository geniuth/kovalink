// kovalink_webtab_fix4 — 모의 시험 (비서실장님 추가 기준 ②): the real webview_flutter_android
// 4.14.1 controller, its Pigeon messages answered by a recording messenger (no Android), under
// the real WebViewKovawebSurface. Checked: the plugin constructor's own asynchronous calls
// (WebView, WebSettings setters, WebChromeClient) are only *issued* before the binding; nothing
// else goes out while the binding is unanswered; the first loadUrl waits for the binding,
// clearSsl and every restriction - also when the constructor's answers come late or crossed.
// Not checked (미검증, RESULT_FIX4): the order in which Android executes these messages, and
// whether WebViewCompat.setProfile accepts a view whose WebSettings were already touched.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/features/settings/kovaweb_policy.dart';
import 'package:kovalink/src/features/settings/kovaweb_tab.dart';
import 'package:kovalink/src/network/gateway_pin.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

const pigeon = 'dev.flutter.pigeon.webview_flutter_android.';

// The production surface; only its widget (a real platform view) is replaced.
class HeadlessSurface extends WebViewKovawebSurface {
  HeadlessSurface(KovawebSurfaceHost host)
    : super(host, const KovawebAndroid());
  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  testWidgets(
    'real Android controller: the plugin constructor\'s calls go out '
    'before the binding, nothing else until it is answered, and loadUrl only '
    'after the binding, clearSsl and every restriction (late, crossed answers)',
    (tester) async {
      WebViewPlatform.instance = AndroidWebViewPlatform();
      final log = <String>[];
      final holds = <String, Completer<void>>{
        // the constructor's own answer comes only after the binding
        'pigeon:WebView.pigeon_defaultConstructor': Completer<void>(),
        'pigeon:WebView.setWebChromeClient': Completer<void>(),
        'native:bind': Completer<void>(),
        'pigeon:WebSettings.setGeolocationEnabled': Completer<void>(),
      };
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      Future<ByteData?> answer(String key, ByteData? reply) async {
        await holds[key]?.future;
        log.add('$key done');
        return reply;
      }

      messenger.allMessagesHandler = (channel, handler, message) {
        if (channel == KovawebAndroid.channelName) {
          final call = const StandardMethodCodec().decodeMethodCall(message);
          final key = 'native:${call.method}';
          log.add(key);
          return answer(
            key,
            const StandardMethodCodec().encodeSuccessEnvelope(
              switch (call.method) {
                'bind' => 'bound',
                'clearSsl' => 'cleared',
                'names' => <Object?>[],
                'status' => 'free',
                'retire' => 'destroyed',
                _ => null,
              },
            ),
          );
        }
        if (channel.startsWith(pigeon)) {
          final key = 'pigeon:${channel.substring(pigeon.length)}';
          log.add(key);
          return answer(
            key,
            const StandardMessageCodec().encodeMessage(<Object?>[null]),
          );
        }
        return handler != null
            ? handler(message)
            : messenger.delegate.send(channel, message);
      };
      addTearDown(() => messenger.allMessagesHandler = null);
      final keeper = KovawebCookieKeeper(stores: const KovawebAndroid());
      addTearDown(keeper.dispose);
      final target = ValueNotifier<KovawebTarget?>(
        KovawebTarget(host: '192.168.1.2', pin: GatewayPin.fromHex('aa' * 32)!),
      );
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

      // the binding is asked and held
      final bind = log.indexOf('native:bind');
      expect(bind, greaterThan(0), reason: log.join(' | '));
      final issuedBefore = [
        for (final s in log.sublist(0, bind))
          if (!s.endsWith(' done')) s,
      ];
      expect(
        issuedBefore,
        containsAll([
          'pigeon:WebView.pigeon_defaultConstructor',
          'pigeon:WebView.settings',
          'pigeon:WebSettings.setDomStorageEnabled',
          'pigeon:WebView.setWebChromeClient',
        ]),
      );
      const later = [
        'pigeon:WebView.loadUrl',
        'pigeon:WebView.evaluateJavascript',
        'pigeon:WebView.setWebViewClient',
        'pigeon:WebSettings.setJavaScriptEnabled',
        'pigeon:WebSettings.setAllowFileAccess',
        'pigeon:WebSettings.setAllowContentAccess',
        'pigeon:WebSettings.setGeolocationEnabled',
        'native:clearSsl',
      ];
      expect(issuedBefore.where(later.contains), isEmpty);
      // crossed: the constructor's own answers have not come yet
      expect(
        log,
        isNot(contains('pigeon:WebView.pigeon_defaultConstructor done')),
      );
      // nothing new goes out while the binding is unanswered
      await tester.pump();
      expect([
        for (final s in log.sublist(bind + 1))
          if (!s.endsWith(' done')) s,
      ], isEmpty);

      holds['native:bind']!.complete();
      await tester.pump();
      expect(log, contains('native:clearSsl done'));
      expect(log, isNot(contains('pigeon:WebView.loadUrl')));
      // the constructor's answers arrive late, after the binding
      holds['pigeon:WebView.pigeon_defaultConstructor']!.complete();
      holds['pigeon:WebView.setWebChromeClient']!.complete();
      await tester.pump();
      expect(log, isNot(contains('pigeon:WebView.loadUrl')));
      holds['pigeon:WebSettings.setGeolocationEnabled']!.complete();
      await tester.pump();
      final load = log.indexOf('pigeon:WebView.loadUrl');
      expect(load, greaterThan(0), reason: log.join(' | '));
      expect(log.where((s) => s == 'pigeon:WebView.loadUrl'), hasLength(1));
      for (final done in [
        'native:bind done',
        'native:clearSsl done',
        'pigeon:WebView.setWebViewClient done',
        'pigeon:WebSettings.setAllowFileAccess done',
        'pigeon:WebSettings.setAllowContentAccess done',
        'pigeon:WebSettings.setGeolocationEnabled done',
        'pigeon:WebSettings.setJavaScriptEnabled done',
      ]) {
        expect(log.indexOf(done), inExclusiveRange(0, load), reason: done);
      }
      expect(
        log.indexOf('native:bind done'),
        lessThan(log.indexOf('native:clearSsl')),
      );
      expect(
        find.text(KovawebText.problem(KovawebProblem.profileFailed)),
        findsNothing,
      );
      debugPrint('kovaweb fix4 pigeon order: ${log.join(' | ')}');
    },
  );
}
