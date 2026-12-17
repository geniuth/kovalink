// kovalink_webtab_fix4 — 모의 시험 (recording platform and a fake native channel): the
// order of the real WebViewKovawebSurface - binding to the comma's own profile, clearSsl,
// every restriction, then the first request - and that a binding that is not proven opens
// nothing. Not an Android WebView: real TLS, real profiles and the native execution order
// are not checked here (RESULT_FIX4 실기기 ①~⑧).
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/features/settings/kovaweb_policy.dart';
import 'package:kovalink/src/features/settings/kovaweb_tab.dart';
import 'package:kovalink/src/network/gateway_pin.dart';
import 'package:kovalink/src/settings/app_settings.dart';
import 'package:kovalink/src/settings/kovaweb_profiles.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

class Recorder extends AndroidWebViewPlatform {
  final calls = <String>[];
  final gates = <String, Completer<void>>{};
  int views = 0;

  /// The profile name of every bind asked natively, in order.
  final bound = <Object?>[];

  /// What the fake native channel answers per method (a PlatformException
  /// is thrown).
  final answers = <String, Object? Function(Map<Object?, Object?>)>{
    'bind': (_) => 'bound',
    'clearSsl': (_) => 'cleared',
    'retire': (_) => 'destroyed',
    'status': (_) => 'free',
    'names': (_) => <Object?>[],
    'clear': (_) => 'cleared',
    'delete': (_) => 'absent',
  };

  Future<void> step(String name, [String? gate]) async {
    calls.add(name);
    await gates[gate ?? name]?.future;
  }

  @override
  AndroidNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => Delegate(params, this);

  @override
  AndroidWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => Controller(params, this, ++views);
}

class Delegate extends PlatformNavigationDelegate
    implements AndroidNavigationDelegate {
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
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Controller extends PlatformWebViewController
    implements AndroidWebViewController {
  Controller(super.params, this.r, this.id) : super.implementation() {
    r.calls.add('create $id');
  }
  final Recorder r;
  final int id;
  @override
  int get webViewIdentifier => id;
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

/// The fake native side of KovawebProfilePlugin.kt: records every call.
void fakeNative(Recorder r) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel(KovawebAndroid.channelName),
        (call) async {
          final args = (call.arguments as Map<Object?, Object?>?) ?? const {};
          if (call.method == 'bind') r.bound.add(args['profile']);
          final tag = switch (call.method) {
            'bind' => 'bind ${args['id']} fresh:${args['fresh']}',
            'clearSsl' || 'retire' => '${call.method} ${args['id']}',
            'names' => 'names',
            _ => '${call.method} ${args['profile']}',
          };
          await r.step(tag, call.method);
          final answer = r.answers[call.method]!(args);
          if (answer is PlatformException) throw answer;
          return answer;
        },
      );
}

// Use the production controller and its real initialization/load/close path.
// Only the widget (requires a real platform view) is replaced in this test.
class HeadlessSurface extends WebViewKovawebSurface {
  HeadlessSurface(KovawebSurfaceHost host)
    : super(host, const KovawebAndroid());
  @override
  Widget build(BuildContext context) => const SizedBox();
}

/// Hands out these bytes first, then random ones.
class Scripted implements Random {
  Scripted(this.bytes);
  final List<int> bytes;
  final _rest = Random(7);
  int _i = 0;
  @override
  int nextInt(int max) => _i < bytes.length ? bytes[_i++] : _rest.nextInt(max);
  @override
  bool nextBool() => _rest.nextBool();
  @override
  double nextDouble() => _rest.nextDouble();
}

void main() {
  final pinA = GatewayPin.fromHex('aa' * 32)!;
  final pinB = GatewayPin.fromHex('bb' * 32)!;
  const origin = 'load:https://192.168.1.2:8085/';

  Future<(Recorder, KovawebCookieKeeper, ValueNotifier<KovawebTarget?>)> open(
    WidgetTester tester, {
    void Function(Recorder)? setUp,
  }) async {
    final r = Recorder();
    WebViewPlatform.instance = r;
    setUp?.call(r);
    fakeNative(r);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel(KovawebAndroid.channelName),
            null,
          ),
    );
    final keeper = KovawebCookieKeeper(stores: const KovawebAndroid());
    addTearDown(keeper.dispose);
    final target = ValueNotifier<KovawebTarget?>(
      KovawebTarget(host: '192.168.1.2', pin: pinA),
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
    return (r, keeper, target);
  }

  testWidgets(
    'binds the new view to its comma\'s own new profile before anything else; '
    'then clearSsl and every restriction; only then the first request',
    (tester) async {
      final (r, keeper, _) = await open(
        tester,
        setUp: (r) {
          for (final step in ['bind', 'clearSsl', 'location:false']) {
            r.gates[step] = Completer<void>();
          }
        },
      );
      final profile = keeper.profileOf(pinA)!;
      expect(profile, matches(RegExp(r'^kovaweb-[0-9a-f]{32}$')));
      // the view exists; nothing has touched it but the binding
      expect(r.calls, ['names', 'create 1', 'bind 1 fresh:true']);
      r.gates['bind']!.complete();
      await tester.pump();
      expect(r.calls.last, 'clearSsl 1');
      expect(r.calls.where((s) => s == 'navigation'), isEmpty);
      r.gates['clearSsl']!.complete();
      await tester.pump();
      expect(r.calls.last, 'location:false');
      expect(r.calls.any((s) => s.startsWith('load:')), isFalse);
      r.gates['location:false']!.complete();
      await tester.pump();
      expect(r.calls, [
        'names',
        'create 1',
        'bind 1 fresh:true',
        'clearSsl 1',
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
        origin,
      ]);
    },
  );

  for (final (name, answer, problem) in <(String, Object?, KovawebProblem)>[
    (
      'an exception',
      PlatformException(code: 'failed', message: 'IllegalStateException'),
      KovawebProblem.profileFailed,
    ),
    (
      'another profile name back',
      PlatformException(code: 'mismatch'),
      KovawebProblem.profileFailed,
    ),
    ('no answer (null)', null, KovawebProblem.profileFailed),
    (
      'no MULTI_PROFILE in this WebView',
      'unsupported',
      KovawebProblem.profileUnsupported,
    ),
  ]) {
    testWidgets('a binding that is not proven ($name) opens nothing: no '
        'restriction, no request, no shared store; the view is retired', (
      tester,
    ) async {
      final (r, keeper, _) = await open(
        tester,
        setUp: (r) => r.answers['bind'] = (_) => answer,
      );
      expect(find.text(KovawebText.problem(problem)), findsOneWidget);
      expect(r.calls, ['names', 'create 1', 'bind 1 fresh:true', 'retire 1']);
      // 접속 시도: the same comma, still unbound - again nothing opens
      await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
      await tester.pump();
      expect(r.calls.where((s) => s.startsWith('load:')), isEmpty);
      expect(r.calls.where((s) => s.startsWith('navigation')), isEmpty);
      expect(keeper.profileOf(pinA), isNotNull);
    });
  }

  testWidgets(
    'the device already has the name (or a live view uses it): that name is '
    'retired and the next attempt binds another new one',
    (tester) async {
      final (r, keeper, _) = await open(
        tester,
        setUp: (r) =>
            r.answers['bind'] = (_) => PlatformException(code: 'exists'),
      );
      final first = keeper.profileOf(pinA);
      expect(
        find.text(KovawebText.problem(KovawebProblem.profileFailed)),
        findsOneWidget,
      );
      r.answers['bind'] = (_) => 'bound';
      await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
      await tester.pump();
      final second = keeper.profileOf(pinA);
      expect(second, isNot(first));
      expect(r.calls.where((s) => s.startsWith('load:')), [origin]);
      expect(r.calls.where((s) => s.startsWith('bind')), [
        'bind 1 fresh:true',
        'bind 2 fresh:true',
      ]);
    },
  );

  testWidgets('same IP, another pin: B opens at once in another new profile; '
      'A\'s view is retired and A\'s profile is not cleared or deleted', (
    tester,
  ) async {
    final (r, keeper, target) = await open(tester);
    final a = keeper.profileOf(pinA)!;
    expect(r.calls.last, origin);
    target.value = KovawebTarget(host: '192.168.1.2', pin: pinB);
    await tester.pump();
    final b = keeper.profileOf(pinB)!;
    expect(b, isNot(a));
    expect(keeper.profileOf(pinA), a);
    final after = r.calls.sublist(r.calls.indexOf(origin) + 1);
    expect(after.first, 'retire 1');
    expect(after.where((s) => s.startsWith('bind')), ['bind 2 fresh:true']);
    expect(after.last, origin);
    expect(
      after.where((s) => s.startsWith('clear ') || s.startsWith('delete')),
      isEmpty,
    );
  });

  testWidgets(
    'A->B->A: A\'s profile again once its old view is gone; while the native '
    'side still counts an old A view, A gets a new profile and the old one is '
    'neither reused nor cleared',
    (tester) async {
      final (r, keeper, target) = await open(tester);
      final a1 = keeper.profileOf(pinA)!;
      target.value = KovawebTarget(host: '192.168.1.2', pin: pinB);
      await tester.pump();
      target.value = KovawebTarget(host: '192.168.1.2', pin: pinA);
      await tester.pump();
      expect(keeper.profileOf(pinA), a1);
      expect(r.calls.where((s) => s.startsWith('bind')), [
        'bind 1 fresh:true',
        'bind 2 fresh:true',
        'bind 3 fresh:false',
      ]);
      // now the old A view is of unknown end natively
      r.answers['status'] = (args) => args['profile'] == a1 ? 'busy' : 'free';
      target.value = KovawebTarget(host: '192.168.1.2', pin: pinB);
      await tester.pump();
      target.value = KovawebTarget(host: '192.168.1.2', pin: pinA);
      await tester.pump();
      final a2 = keeper.profileOf(pinA)!;
      expect(a2, isNot(a1));
      expect(
        r.calls.where((s) => s.startsWith('bind')).last,
        'bind 5 fresh:true',
      );
      expect(
        r.calls.where((s) => s == 'clear $a1' || s == 'delete $a1'),
        isEmpty,
      );
      expect(r.calls.last, origin);
    },
  );

  testWidgets(
    'no DELETE_BROWSING_DATA: (a) another comma gets only a new name that the '
    'table does not know and the device does not have, checked right before '
    'creation; (b) a re-registration whose old profile must be cleaned first is '
    'refused and requests nothing',
    (tester) async {
      const retired = 'kovaweb-11111111111111111111111111111111';
      const onDevice = 'kovaweb-22222222222222222222222222222222';
      final r = Recorder();
      WebViewPlatform.instance = r;
      r.answers['clear'] = (_) => 'unsupported';
      r.answers['delete'] = (_) => PlatformException(code: 'in_use');
      r.answers['bind'] = (args) => args['profile'] == onDevice
          ? PlatformException(code: 'exists')
          : 'bound';
      fakeNative(r);
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel(KovawebAndroid.channelName),
              null,
            ),
      );
      final store = MemorySettingsStore();
      final settings = SettingsController(
        store: store,
        initial: AppSettings(
          kovawebProfiles: KovawebProfileTable.fromJson({
            'retired': {
              retired: {'pin': pinA.hex, 'state': 'waiting', 'gate': true},
            },
          }),
        ),
      );
      // the first two new names would be the table's retired one and one the
      // device already has
      final keeper = KovawebCookieKeeper(
        settings: settings,
        stores: const KovawebAndroid(),
        random: Scripted([...List.filled(16, 0x11), ...List.filled(16, 0x22)]),
      );
      addTearDown(keeper.dispose);
      final target = ValueNotifier<KovawebTarget?>(
        KovawebTarget(host: '192.168.1.2', pin: pinA),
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
      // (b) A: its removed registration cannot be cleaned now - nothing at all
      expect(
        find.text(KovawebText.problem(KovawebProblem.cookiesNotCleared)),
        findsOneWidget,
      );
      expect(
        r.calls.where((s) => s.startsWith('create') || s.startsWith('load')),
        isEmpty,
      );
      expect(r.calls, containsAll(['delete $retired', 'clear $retired']));
      expect(
        settings.value.kovawebProfiles.retired[retired]?.state,
        KovawebDeletion.waiting,
      );
      // (a) B: the retired name is never drawn; the device's is refused at
      // creation (and retired); the next new one opens
      target.value = KovawebTarget(host: '192.168.1.2', pin: pinB);
      await tester.pump();
      expect(r.bound, [onDevice]);
      expect(
        find.text(KovawebText.problem(KovawebProblem.profileFailed)),
        findsOneWidget,
      );
      expect(settings.value.kovawebProfiles.retired[onDevice]?.gate, isFalse);
      await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
      await tester.pump();
      expect(r.bound, hasLength(2));
      expect(r.bound.last, isNot(anyOf(retired, onDevice)));
      expect(keeper.profileOf(pinB), r.bound.last);
      expect(r.calls.where((s) => s.startsWith('load:')), [origin]);
      expect(keeper.profileOf(pinA), isNull);
    },
  );

  // fix5 (비서실장님 c955f94 종합 검토 (1)) — 회귀 시험, 고치기 전에 먼저 넣음
  test('(1) native adapter source: without MULTI_PROFILE, names, clear and '
      'delete answer unsupported - never absent or an empty list (a check '
      'of the Kotlin source; this repository has no Kotlin test runner)', () {
    final source = File(
      'android/app/src/main/kotlin/io/kova/kovalink/KovawebProfilePlugin.kt',
    ).readAsStringSync();
    String body(String fun) {
      final start = source.indexOf('private fun $fun(');
      expect(start, isNot(-1), reason: fun);
      final end = source.indexOf('private ', start + 1);
      return source.substring(start, end == -1 ? source.length : end);
    }

    final names = body('names');
    expect(names, isNot(contains('emptyList')));
    expect(names, contains('result.success(UNSUPPORTED)'));
    for (final fun in ['clear', 'delete']) {
      final text = body(fun);
      const guard =
          '!WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {';
      final at = text.indexOf(guard);
      expect(at, isNot(-1), reason: fun);
      final branch = text.substring(at, text.indexOf('}', at + guard.length));
      expect(branch, contains('result.success(UNSUPPORTED)'), reason: fun);
      expect(branch, isNot(contains('"absent"')), reason: fun);
    }
    expect(source, contains('private const val UNSUPPORTED = "unsupported"'));
  });

  testWidgets('(1) the adapter reads the native \'unsupported\' as unknown - '
      'names throws (never none), clear and delete answer unsupported', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel(KovawebAndroid.channelName);
    messenger.setMockMethodCallHandler(channel, (call) async => 'unsupported');
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const android = KovawebAndroid();
    final profile = 'kovaweb-${'a' * 32}';
    await expectLater(android.names(), throwsA(isA<Error>()));
    expect(await android.clear(profile), KovawebClear.unsupported);
    // by name: this file also compiles against c955f94 (the red run)
    expect((await android.delete(profile)).name, 'unsupported');
  });
}
