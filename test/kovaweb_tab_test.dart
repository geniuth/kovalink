// kovalink_webtab_1217 (janpoo 12/17 10:03 글 1582926276996366438 · 비서실장님
// 12/17 10:14 글 1582928935061295175) — 모의 시험: the settings > kovapilot tab
// with a fake web view (FakeSurface: it reports what a web view would, through
// the same host the real one uses) and a fake cookie store (FakeCookies).
// What is checked: kovaweb opens from the first request on with an address
// and a pin (no road view connection, health, owner or VPN needed); one
// connection attempt without an address; the TLS answer of each view; a
// switch drops the old view first and its late answers change nothing; another
// comma's cookies go before the first request and a failed clear opens
// nothing; removing the registration clears them. A real web view (Android
// WebView, iOS WKWebView), a real comma and its TLS are not checked here.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/features/connect/kovaweb_card.dart';
import 'package:kovalink/src/features/settings/kova_params_panel.dart';
import 'package:kovalink/src/features/settings/kovaweb_policy.dart';
import 'package:kovalink/src/features/settings/kovaweb_tab.dart';
import 'package:kovalink/src/features/settings/settings_screen.dart';
import 'package:kovalink/src/kova_params/kova_params_client.dart';
import 'package:kovalink/src/kova_params/kova_params_controller.dart';
import 'package:kovalink/src/network/comma_link_text.dart';
import 'package:kovalink/src/network/comma_registry.dart';
import 'package:kovalink/src/services/comma_link.dart';
import 'package:kovalink/src/services/gateway_controller.dart';
import 'package:kovalink/src/settings/app_settings.dart';

import 'package:webview_flutter/webview_flutter.dart' show WebViewPlatform;

import 'support/fake_kova_gateway.dart';
import 'support/fake_wifi_gateway.dart';

/// A web view as the tab sees it: what it would report goes through [host].
class FakeSurface implements KovawebSurface {
  FakeSurface(this.host, this.log);

  final KovawebSurfaceHost host;
  final List<String> log;
  int loads = 0;
  int proceeds = 0;
  int cancels = 0;
  bool disposed = false;

  /// The TLS error callback, answered like the real view does.
  void tlsError(String host, List<int>? der, {int port = 8085}) {
    final pass = this.host.passTls(
      scheme: 'https',
      host: host,
      port: port,
      certificateDer: der,
    );
    pass ? proceeds++ : cancels++;
  }

  @override
  Widget build(BuildContext context) =>
      SizedBox.expand(key: ValueKey('fake-web-${host.target.host}'));

  Completer<void>? initGate;
  Completer<void>? closeGate;
  bool failLoad = false;
  @override
  Future<void> initialize() async {
    await initGate?.future;
  }

  @override
  Future<void> load() async {
    if (failLoad) throw StateError('load failed');
    loads++;
    log.add('load ${host.target.origin}');
  }

  @override
  Future<void> close() async {
    disposed = true;
    log.add('dispose ${host.target.host}');
    await closeGate?.future;
  }
}

class UnisolatedPlatform extends WebViewPlatform {}

class FaultStore extends MemorySettingsStore {
  bool Function(Map<String, dynamic>)? reject;
  @override
  Future<void> write(Map<String, dynamic> json) async {
    if (reject?.call(json) == true) throw StateError('disk full');
    await super.write(json);
  }
}

class FakeCookies implements KovawebCookies {
  FakeCookies(this.log);

  final List<String> log;
  Completer<void>? hold;
  bool fail = false;
  int clears = 0;

  @override
  Future<void> clear() async {
    clears++;
    log.add('clear');
    if (hold case final hold?) await hold.future;
    if (fail) throw StateError('the cookie store refused');
    log.add('cleared');
  }
}

List<int> certificateDer(String name) {
  final pem = fixtureText('$name.pem');
  final body = RegExp(
    r'-----BEGIN CERTIFICATE-----([\s\S]*?)-----END CERTIFICATE-----',
  ).firstMatch(pem)!.group(1)!;
  return base64Decode(body.replaceAll(RegExp(r'\s'), ''));
}

class Harness {
  final log = <String>[];
  late final cookies = FakeCookies(log);
  late final keeper = KovawebCookieKeeper(cookies: cookies);
  final surfaces = <FakeSurface>[];
  final target = ValueNotifier<KovawebTarget?>(null);
  int attempts = 0;

  void Function(FakeSurface)? configure;
  KovawebSurface surface(KovawebSurfaceHost host) {
    final made = FakeSurface(host, log);
    configure?.call(made);
    surfaces.add(made);
    return made;
  }

  int get loads => surfaces.fold(0, (sum, s) => sum + s.loads);

  Widget app({bool autoConnectOff = false}) => MaterialApp(
    home: Scaffold(
      body: KovawebTab(
        target: target,
        cookies: keeper,
        surfaceFactory: surface,
        onConnectAttempt: () => attempts++,
        autoConnectOff: autoConnectOff,
      ),
    ),
  );
}

void main() {
  final pinA = fixturePin(pinDeviceA);
  final pinB = fixturePin(pinDeviceB);
  final derA = certificateDer('device_a');
  final derB = certificateDer('device_b');
  final targetA = KovawebTarget(host: '192.168.0.5', pin: pinA);
  final targetB = KovawebTarget(host: '192.168.0.6', pin: pinB);
  // another comma on the same address (a hotspot hands out the same IP)
  final targetSameIp = KovawebTarget(host: '192.168.0.5', pin: pinB);
  String problem(KovawebProblem p) => KovawebText.problem(p);

  testWidgets(
    'current platform factory refuses first request and does not touch shared cookies',
    (tester) async {
      final h = Harness()..target.value = targetA;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KovawebTab(
              target: h.target,
              cookies: h.keeper,
              surfaceFactory: kovawebFactoryFor(UnisolatedPlatform()),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.text(problem(KovawebProblem.isolationUnavailable)),
        findsOneWidget,
      );
      expect(h.cookies.clears, 0);
      expect(h.keeper.owner, isNull);
      await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
      await tester.pump();
      expect(
        find.text(problem(KovawebProblem.isolationUnavailable)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'close receipt gates cookie clear and load across route recreation',
    (tester) async {
      final gate = Completer<void>();
      final h = Harness()..target.value = targetA;
      await tester.pumpWidget(h.app());
      await tester.pump();
      final old = h.surfaces.single..closeGate = gate;
      await tester.pumpWidget(const SizedBox());
      h.target.value = targetSameIp;
      await tester.pumpWidget(h.app());
      await tester.pump();
      old.tlsError(targetA.host, derA);
      expect(
        [old.cancels, old.proceeds, h.cookies.clears, h.loads],
        [1, 0, 1, 1],
      );
      gate.complete();
      await tester.pump();
      expect([h.cookies.clears, h.loads], [2, 2]);
    },
  );

  testWidgets('failed close blocks clears, new requests and retries', (
    tester,
  ) async {
    final gate = Completer<void>();
    final h = Harness()..target.value = targetA;
    await tester.pumpWidget(h.app());
    await tester.pump();
    h.surfaces.single.closeGate = gate;
    h.target.value = targetSameIp;
    await tester.pump();
    gate.completeError(StateError('not isolated'));
    await tester.pump();
    expect(
      find.text(problem(KovawebProblem.isolationUnavailable)),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
    await tester.pump();
    expect([h.cookies.clears, h.loads], [1, 1]);
  });

  testWidgets('awaits setup, catches setup and load failures, retries', (
    tester,
  ) async {
    final gate = Completer<void>();
    final h = Harness()
      ..target.value = targetA
      ..configure = (s) {
        s.initGate = gate;
      };
    await tester.pumpWidget(h.app());
    await tester.pump();
    expect(h.loads, 0);
    gate.completeError(StateError('delegate'));
    await tester.pump();
    expect(h.surfaces.single.disposed, isTrue);
    expect(h.loads, 0);
    expect(find.text(problem(KovawebProblem.unreachable)), findsOneWidget);
    h.configure = (s) {
      s.failLoad = true;
    };
    await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
    await tester.pump();
    expect(h.surfaces.last.disposed, isTrue);
    expect(tester.takeException(), isNull);
    h.configure = null;
    await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
    await tester.pump();
    expect(h.loads, 1);
  });

  testWidgets('stale initialization cannot start an old load', (tester) async {
    final gate = Completer<void>();
    final h = Harness()
      ..target.value = targetA
      ..configure = (s) {
        s.initGate = gate;
      };
    await tester.pumpWidget(h.app());
    await tester.pump();
    final old = h.surfaces.single;
    h.configure = null;
    h.target.value = targetSameIp;
    await tester.pump();
    gate.complete();
    await tester.pump();
    expect(old.loads, 0);
    expect(h.loads, 1);
  });

  test(
    'tombstone or owner write failure cannot authorize a request, even after restart',
    () async {
      final store = FaultStore();
      final settings = SettingsController(store: store);
      final cookies = FakeCookies([]);
      final k = KovawebCookieKeeper(settings: settings, cookies: cookies);
      expect(await k.claim(pinA), isTrue);
      store.reject = (snapshot) => snapshot['kovawebCookiePin'] == null;
      expect(await k.claim(pinB), isFalse);
      expect(k.owner, isNull);
      expect(cookies.clears, 1);
      expect(store.data?['kovawebCookiePin'], pinA.hex);
      store.reject = (snapshot) => snapshot['kovawebCookiePin'] == pinB.hex;
      expect(await k.claim(pinB), isFalse);
      expect(k.owner, isNull);
      expect(cookies.clears, 2);
      expect(store.data?['kovawebCookiePin'], isNull);
      // Even an interrupted old-version handoff that left A on disk is untrusted.
      store.data!['kovawebCookiePin'] = pinA.hex;
      final again = SettingsController(store: store);
      await again.load();
      final fresh = KovawebCookieKeeper(settings: again, cookies: cookies);
      cookies.fail = true;
      expect(await fresh.claim(pinA), isFalse);
      expect(fresh.owner, isNull);
      cookies.fail = false;
      expect(await fresh.claim(pinA), isTrue);
      expect(cookies.clears, 4);
      again.dispose();
      settings.dispose();
    },
  );

  testWidgets(
    'expired close deadline stays blocked even after late completion',
    (tester) async {
      final gate = Completer<void>();
      final h = Harness()..target.value = targetA;
      await tester.pumpWidget(h.app());
      await tester.pump();
      h.surfaces.single.closeGate = gate;
      h.target.value = targetSameIp;
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      expect(
        find.text(problem(KovawebProblem.isolationUnavailable)),
        findsOneWidget,
      );
      gate.complete();
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
      await tester.pump();
      expect([h.cookies.clears, h.loads], [1, 1]);
    },
  );

  testWidgets(
    'B owner write failure creates no B request; fresh A clears a durable unknown marker',
    (tester) async {
      final store = FaultStore();
      final settings = SettingsController(store: store);
      final h = Harness()..target.value = targetA;
      final keeper = KovawebCookieKeeper(
        settings: settings,
        cookies: h.cookies,
      );
      Widget app(KovawebCookieKeeper jar) => MaterialApp(
        home: Scaffold(
          body: KovawebTab(
            target: h.target,
            cookies: jar,
            surfaceFactory: h.surface,
          ),
        ),
      );
      await tester.pumpWidget(app(keeper));
      await tester.pump();
      expect(h.loads, 1);
      store.reject = (snapshot) => snapshot['kovawebCookiePin'] == pinB.hex;
      h.target.value = targetSameIp;
      await tester.pump();
      expect(h.loads, 1);
      expect(h.surfaces, hasLength(1));
      expect(store.data?['kovawebCookiePin'], isNull);
      expect(
        find.text(problem(KovawebProblem.cookiesNotCleared)),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      final again = SettingsController(store: store);
      await again.load();
      final fresh = KovawebCookieKeeper(settings: again, cookies: h.cookies);
      h.target.value = targetA;
      h.log.clear();
      await tester.pumpWidget(app(fresh));
      await tester.pump();
      expect(h.log, ['clear', 'cleared', 'load https://192.168.0.5:8085/']);
    },
  );

  testWidgets('an address and a pin: kovaweb itself, from the first request', (
    tester,
  ) async {
    final h = Harness()..target.value = targetA;
    await tester.pumpWidget(h.app());
    await tester.pump();
    expect(h.surfaces, hasLength(1));
    // nobody's cookies were known: the store is cleared before the request
    expect(h.log, ['clear', 'cleared', 'load https://192.168.0.5:8085/']);
    expect(h.keeper.owner, pinA);
    expect(find.byKey(const ValueKey('fake-web-192.168.0.5')), findsOneWidget);
    expect(find.byKey(const ValueKey('kovaweb-loading')), findsOneWidget);
    h.surfaces.single.host.finished('https://192.168.0.5:8085/');
    await tester.pump();
    expect(find.byKey(const ValueKey('kovaweb-loading')), findsNothing);
    expect(find.byKey(const ValueKey('kovaweb-try')), findsNothing);
    expect(find.textContaining('192.168.0.5:8085'), findsOneWidget);
  });

  testWidgets('no address: 접속 시도 runs the connection attempt once, and '
      'kovaweb opens when the address comes', (tester) async {
    final h = Harness();
    await tester.pumpWidget(h.app());
    expect(find.text(problem(KovawebProblem.noComma)), findsOneWidget);
    expect(h.surfaces, isEmpty);
    await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
    await tester.pump();
    expect(h.attempts, 1);
    expect(h.surfaces, isEmpty);
    expect(h.cookies.clears, 0);
    h.target.value = targetA;
    await tester.pump();
    expect(h.surfaces, hasLength(1));
    expect(h.surfaces.single.loads, 1);
    expect(h.attempts, 1);

    final off = Harness();
    await tester.pumpWidget(off.app(autoConnectOff: true));
    expect(find.text(problem(KovawebProblem.autoConnectOff)), findsOneWidget);
  });

  testWidgets('TLS: only the comma\'s certificate passes; another key is '
      'cancelled, says so and offers only 접속 시도', (tester) async {
    final h = Harness()..target.value = targetA;
    await tester.pumpWidget(h.app());
    await tester.pump();
    final first = h.surfaces.single;
    first.tlsError('192.168.0.5', derA);
    expect((first.proceeds, first.cancels), (1, 0));
    await tester.pump();
    expect(find.byKey(const ValueKey('kovaweb-problem')), findsNothing);

    first.tlsError('192.168.0.5', derB);
    expect((first.proceeds, first.cancels), (1, 1));
    await tester.pump();
    expect(find.text(problem(KovawebProblem.otherCertificate)), findsOneWidget);
    expect(first.disposed, isTrue);
    expect(find.byKey(const ValueKey('fake-web-192.168.0.5')), findsNothing);
    final buttons = find.descendant(
      of: find.byKey(const ValueKey('kovaweb-problem')),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    );
    expect(buttons, findsOneWidget);
    expect(find.text(KovawebText.tryConnect), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
    await tester.pump();
    expect(h.surfaces, hasLength(2));
    final second = h.surfaces[1];
    second.tlsError('192.168.0.5', null);
    second.tlsError('192.168.0.6', derA);
    second.tlsError('192.168.0.5', derA, port: 8082);
    expect((second.proceeds, second.cancels), (0, 3));
    await tester.pump();
    expect(
      find.text(problem(KovawebProblem.certificateUnchecked)),
      findsOneWidget,
    );
  });

  testWidgets('A to B: the old view goes before the new one; A\'s late TLS '
      'callback is cancelled, never passed, and its late page or failure '
      'changes nothing', (tester) async {
    final h = Harness()..target.value = targetA;
    await tester.pumpWidget(h.app());
    await tester.pump();
    final a = h.surfaces.single;
    h.target.value = targetB;
    await tester.pump();
    expect(a.disposed, isTrue);
    expect(h.surfaces, hasLength(2));
    final b = h.surfaces[1];
    expect(
      h.log.indexOf('dispose 192.168.0.5'),
      lessThan(h.log.indexOf('load https://192.168.0.6:8085/')),
    );
    expect(a.host.isCurrent, isFalse);
    // A's TLS error arrives late, with A's own certificate
    a.tlsError('192.168.0.5', derA);
    expect((a.proceeds, a.cancels), (0, 1));
    expect(a.host.keeps('https://192.168.0.5:8085/'), isFalse);
    a.host.finished('https://192.168.0.5:8085/');
    a.host.failed(KovawebProblem.unreachable);
    await tester.pump();
    expect(find.byKey(const ValueKey('kovaweb-problem')), findsNothing);
    expect(find.byKey(const ValueKey('kovaweb-loading')), findsOneWidget);
    expect(find.byKey(const ValueKey('fake-web-192.168.0.6')), findsOneWidget);
    expect(find.byKey(const ValueKey('fake-web-192.168.0.5')), findsNothing);
    // B answers for itself
    b.tlsError('192.168.0.6', derB);
    expect((b.proceeds, b.cancels), (1, 0));
    b.host.finished('https://192.168.0.6:8085/');
    await tester.pump();
    expect(find.byKey(const ValueKey('kovaweb-loading')), findsNothing);
    expect(b.loads, 1);
    expect(a.loads, 1);
  });

  testWidgets('same IP, another comma: A\'s cookies are cleared before B\'s '
      'first request', (tester) async {
    final h = Harness()..target.value = targetA;
    await tester.pumpWidget(h.app());
    await tester.pump();
    h.log.clear();
    h.cookies.hold = Completer<void>();
    h.target.value = targetSameIp;
    await tester.pump();
    // the old view is gone, the store is being cleared, nothing is requested
    expect(h.log, ['dispose 192.168.0.5', 'clear']);
    expect(h.surfaces, hasLength(1));
    expect(find.byKey(const ValueKey('kovaweb-preparing')), findsOneWidget);
    h.cookies.hold!.complete();
    h.cookies.hold = null;
    await tester.pump();
    expect(h.log, [
      'dispose 192.168.0.5',
      'clear',
      'cleared',
      'load https://192.168.0.5:8085/',
    ]);
    expect(h.surfaces[1].host.target.pin, pinB);
    expect(h.keeper.owner, pinB);
  });

  testWidgets('a failed clear opens nothing (no new request); 접속 시도 '
      'clears again and then opens', (tester) async {
    final h = Harness()..target.value = targetA;
    await tester.pumpWidget(h.app());
    await tester.pump();
    expect(h.loads, 1);
    h.cookies.fail = true;
    h.target.value = targetSameIp;
    await tester.pump();
    expect(h.surfaces, hasLength(1));
    expect(h.loads, 1);
    expect(
      find.text(problem(KovawebProblem.cookiesNotCleared)),
      findsOneWidget,
    );
    expect(h.keeper.owner, isNull);
    h.cookies.fail = false;
    h.log.clear();
    await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
    await tester.pump();
    expect(h.log, ['clear', 'cleared', 'load https://192.168.0.5:8085/']);
    expect(h.keeper.owner, pinB);
    expect(h.attempts, 0);
  });

  testWidgets('connection on, off, on again; a failure, then 접속 시도 tries '
      'kovaweb directly (the road view connection is not waited for)', (
    tester,
  ) async {
    final h = Harness()..target.value = targetA;
    await tester.pumpWidget(h.app());
    await tester.pump();
    h.surfaces.single.host.finished('https://192.168.0.5:8085/');
    await tester.pump();
    h.target.value = null;
    await tester.pump();
    expect(h.surfaces.single.disposed, isTrue);
    expect(find.text(problem(KovawebProblem.noComma)), findsOneWidget);
    expect(find.byKey(const ValueKey('fake-web-192.168.0.5')), findsNothing);
    h.log.clear();
    h.target.value = targetA;
    await tester.pump();
    // the same comma again: its cookies stay (a registered browser opens)
    expect(h.log, ['load https://192.168.0.5:8085/']);
    expect(h.surfaces, hasLength(2));
    h.surfaces[1].host.failed(KovawebProblem.unreachable);
    await tester.pump();
    expect(find.text(problem(KovawebProblem.unreachable)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
    await tester.pump();
    expect(h.surfaces, hasLength(3));
    expect(h.surfaces[2].loads, 1);
    expect(h.attempts, 0);
  });

  testWidgets('no page in time: no answer, and a late page changes nothing', (
    tester,
  ) async {
    final h = Harness()..target.value = targetA;
    await tester.pumpWidget(h.app());
    await tester.pump();
    await tester.pump(const Duration(seconds: 16));
    expect(find.text(problem(KovawebProblem.timeout)), findsOneWidget);
    expect(h.surfaces.single.disposed, isTrue);
    h.surfaces.single.host.finished('https://192.168.0.5:8085/');
    await tester.pump();
    expect(find.text(problem(KovawebProblem.timeout)), findsOneWidget);
  });

  testWidgets('the page\'s confirm() is asked in the app; an old view gets no '
      'dialog', (tester) async {
    final h = Harness()..target.value = targetA;
    await tester.pumpWidget(h.app());
    await tester.pump();
    final host = h.surfaces.single.host;
    final yes = host.confirm('지금 콤마를 재시작할까요?');
    await tester.pump();
    expect(find.text('지금 콤마를 재시작할까요?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('kovaweb-confirm-ok')));
    await tester.pump();
    expect(await yes, isTrue);
    final no = host.confirm('등록을 지울까요?');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('kovaweb-confirm-cancel')));
    await tester.pump();
    expect(await no, isFalse);
    h.target.value = targetB;
    await tester.pump();
    expect(await host.confirm('옛 화면'), isFalse);
    await tester.pump();
    expect(find.text('옛 화면'), findsNothing);
  });

  test('removing the registration of the comma whose cookies are kept clears '
      'them; a persisted pin alone never authorizes a restart', () async {
    final commaA = RegisteredComma(pin: pinA, host: '192.168.0.5');
    final commaB = RegisteredComma(pin: pinB, host: '192.168.0.6');
    final store = MemorySettingsStore();
    final settings = SettingsController(store: store);
    await settings.update(
      (s) => s.copyWith(registeredComma: commaA, otherCommas: [commaB]),
    );
    final log = <String>[];
    final cookies = FakeCookies(log);
    final keeper = KovawebCookieKeeper(settings: settings, cookies: cookies)
      ..watch();
    expect(await keeper.claim(pinA), isTrue);
    expect(cookies.clears, 1);
    expect(settings.value.kovawebCookiePin, pinA.hex);
    expect(await keeper.claim(pinA), isTrue);
    expect(cookies.clears, 1);

    // Even after a successful write, restart must not trust a legacy marker.
    final again = SettingsController(store: store);
    await again.load();
    expect(again.value.kovawebCookiePin, pinA.hex);
    final restarted = KovawebCookieKeeper(settings: again, cookies: cookies);
    expect(await restarted.claim(pinA), isTrue);
    expect(cookies.clears, 2);

    await settings.update((s) => s.withoutComma(commaB));
    await pumpEventQueue();
    expect(cookies.clears, 2);
    await settings.update((s) => s.withoutComma(commaA));
    await pumpEventQueue();
    expect(cookies.clears, 3);
    expect(settings.value.kovawebCookiePin, isNull);
    keeper.dispose();
    settings.dispose();
    again.dispose();
  });

  group('the settings screen\'s kovapilot tab', () {
    Future<(List<FakeSurface>, SettingsController)> pumpTab(
      WidgetTester tester, {
      required bool registered,
      bool fake = true,
    }) async {
      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final settings = SettingsController(
        store: MemorySettingsStore(),
        initial: AppSettings(
          registeredComma: registered
              ? RegisteredComma(pin: pinA, host: '192.168.0.5')
              : null,
        ),
      );
      final link = CommaLink(
        settings: settings,
        tokens: MemoryCommaTokenStore(),
      );
      // the road view connection failing on an older gateway: no session,
      // no health, not the owner, no VPN
      link.problem = KovaLinkProblem.versionMismatch;
      link.health = null;
      final gateway = GatewayController();
      addTearDown(() {
        gateway.dispose();
        link.dispose();
      });
      final log = <String>[];
      final surfaces = <FakeSurface>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsScreen(
              controller: gateway,
              settings: settings,
              link: link,
              initialTab: SettingsTab.kovapilot,
              kovawebCookies: KovawebCookieKeeper(
                settings: settings,
                cookies: FakeCookies(log),
              ),
              kovawebSurfaceFactory: fake
                  ? (host) {
                      final made = FakeSurface(host, log);
                      surfaces.add(made);
                      return made;
                    }
                  : null,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(link.session, isNull);
      expect(link.isOwner, isFalse);
      expect(link.registered?.vpnHost, isNull);
      return (surfaces, settings);
    }

    testWidgets('kovaweb of the registered comma even while the road view '
        'connection fails, with no settings list', (tester) async {
      final (surfaces, settings) = await pumpTab(tester, registered: true);
      expect(surfaces, hasLength(1));
      expect(surfaces.single.host.target, targetA);
      expect(surfaces.single.loads, 1);
      expect(settings.value.kovawebCookiePin, pinA.hex);
      expect(find.byType(KovaParamsPanel), findsNothing);
      expect(find.byType(KovawebCard), findsNothing);
      expect(find.text('차량 설정'), findsNothing);
      expect(find.byKey(const ValueKey('kova-settings-search')), findsNothing);
      for (final key in [
        'kova-refresh',
        'kova-open-connect',
        'kova-open-info',
      ]) {
        expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('no registered comma: 접속 시도', (tester) async {
      final (surfaces, _) = await pumpTab(tester, registered: false);
      expect(surfaces, isEmpty);
      expect(find.byKey(const ValueKey('kovaweb-try')), findsOneWidget);
      expect(find.text(problem(KovawebProblem.noComma)), findsOneWidget);
      expect(find.byType(KovaParamsPanel), findsNothing);
    });

    testWidgets('a device without a web view says so and loads nothing', (
      tester,
    ) async {
      final (surfaces, _) = await pumpTab(
        tester,
        registered: true,
        fake: false,
      );
      expect(surfaces, isEmpty);
      expect(find.text(problem(KovawebProblem.unsupported)), findsOneWidget);
    });

    // kovalink_webtab_1217 C3: two settings tests that went with the list
    // (tab change / a destroyed route keep its scroll) also said nothing was
    // written then; this keeps that, with a connection that could write.
    testWidgets('tab changes and a destroyed screen write nothing, even with '
        'a connection that could write', (tester) async {
      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fake = FakeKovaGateway();
      late KovaParamsController kova;
      await tester.runAsync(() async {
        kova = KovaParamsController(
          clientFactory: (endpoint, onError) => KovaParamsClient.tryCreate(
            endpoint,
            transport: fake,
            onError: onError,
          ),
          pollInterval: null,
        );
        expect(await kova.connect('http://127.0.0.1:18082'), isNull);
      });
      addTearDown(kova.dispose);
      expect(kova.readOnly, isFalse);
      expect(kova.writeLock, KovaWriteLock.none);
      final gateway = GatewayController();
      addTearDown(gateway.dispose);
      final settings = SettingsController(store: MemorySettingsStore());
      Widget screen() => MaterialApp(
        home: Scaffold(
          body: SettingsScreen(
            controller: gateway,
            settings: settings,
            kovaParams: kova,
            initialTab: SettingsTab.kovapilot,
            kovawebCookies: KovawebCookieKeeper(
              settings: settings,
              cookies: FakeCookies([]),
            ),
          ),
        ),
      );
      await tester.pumpWidget(screen());
      await tester.pump();
      for (final label in ['앱', 'kovapilot', '설치 안내', 'kovapilot']) {
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('settings-tabs')),
            matching: find.text(label),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(KovaParamsPanel), findsNothing, reason: label);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('kovaweb-try')), findsOneWidget);
      expect(fake.posts, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}
