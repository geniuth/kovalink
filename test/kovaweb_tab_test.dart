// kovalink_webtab_1217 (janpoo 12/17 10:03 글 1582926276996366438 · 비서실장님
// 12/17 10:14 글 1582928935061295175) · kovalink_webtab_fix4 (최소안 12:12 · DESIGN_FIX4 ·
// 비서실장님 12:20) — 모의 시험: the settings > kovapilot tab with a fake web view
// (FakeSurface: it reports what a web view would, through the same host the real one uses)
// and fake per-comma stores (FakeStores: what KovawebProfilePlugin.kt would answer).
// What is checked: kovaweb opens from the first request on with an address and a pin (no road
// view connection, health, owner or VPN needed), in the comma's own profile whose random name
// was written down first; one connection attempt without an address; the TLS answer of each
// view; a switch drops the old view and its late answers change nothing; another comma - even
// at the same IP - opens at once in another profile; an old view that may still live keeps its
// profile from reuse and deletion; removing a registration retires its profile in the same
// write and a new registration opens only once it is settled; write failures open nothing;
// the table survives a restart; retired and unknown profiles are deleted in a later run and
// no name comes back. A real web view (Android WebView, iOS WKWebView), a real comma, real
// profiles and their TLS are not checked here.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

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
import 'package:kovalink/src/settings/kovaweb_profiles.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import 'support/fake_kova_gateway.dart';
import 'support/fake_wifi_gateway.dart';
import 'support/settings_nav.dart';

/// What KovawebProfilePlugin.kt would answer, per profile.
class FakeStores implements KovawebStores {
  FakeStores(this.log);

  final List<String> log;

  /// Profiles on the device (getAllProfileNames).
  final device = <String>{};

  /// Loaded in this process (deleteProfile: in use).
  final loaded = <String>{};

  /// A bound view of it is alive or of unknown end (status: busy).
  final live = <String>{};
  bool deleteBrowsingData = true;

  /// The phone's WebView has MULTI_PROFILE now. Without it the adapter
  /// answers 'unsupported' to names, clear and delete (fix5, c955f94 검토
  /// (1)) - unknown, never 'absent' or none.
  bool multiProfile = true;
  Completer<void>? holdClear;

  /// isFree waits for this (a native answer that comes late).
  Completer<void>? holdFree;

  /// names waits for this (the first claim's clean-up of earlier runs).
  Completer<void>? holdNames;

  @override
  Future<bool> isFree(String profile) async {
    if (holdFree case final hold?) await hold.future;
    return !live.contains(profile);
  }

  @override
  Future<List<String>> names() async {
    if (holdNames case final hold?) await hold.future;
    if (!multiProfile) throw StateError('kovaweb profile names: unsupported');
    return device.toList();
  }

  @override
  Future<KovawebClear> clear(String profile) async {
    log.add('clear $profile');
    if (!multiProfile) return KovawebClear.unsupported;
    if (live.contains(profile)) return KovawebClear.busy;
    if (!deleteBrowsingData) return KovawebClear.unsupported;
    if (holdClear case final hold?) await hold.future;
    log.add('cleared $profile');
    return device.contains(profile)
        ? KovawebClear.cleared
        : KovawebClear.absent;
  }

  @override
  Future<KovawebDelete> delete(String profile) async {
    log.add('delete $profile');
    // by name: this file also compiles against c955f94 (the red run)
    if (!multiProfile) return KovawebDelete.values.byName('unsupported');
    if (live.contains(profile) || loaded.contains(profile)) {
      return KovawebDelete.inUse;
    }
    return device.remove(profile)
        ? KovawebDelete.accepted
        : KovawebDelete.absent;
  }

  /// A new process: nothing loaded, no view alive.
  void restart() {
    loaded.clear();
    live.clear();
  }
}

/// A web view as the tab sees it: what it would report goes through [host];
/// binding marks its profile on the device, loaded and alive (until closed).
class FakeSurface implements KovawebSurface {
  FakeSurface(this.host, this.log, this.stores);

  final KovawebSurfaceHost host;
  final List<String> log;
  final FakeStores stores;
  int loads = 0;
  int proceeds = 0;
  int cancels = 0;
  bool disposed = false;

  /// The view never goes (its end stays unknown).
  bool lingers = false;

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
    log.add('bind ${host.profile}${host.fresh ? ' fresh' : ''}');
    stores
      ..device.add(host.profile)
      ..loaded.add(host.profile)
      ..live.add(host.profile);
    host.bound();
    await initGate?.future;
  }

  @override
  Future<void> load() async {
    if (failLoad) throw StateError('load failed');
    loads++;
    log.add('load ${host.target.origin} ${host.profile}');
  }

  @override
  Future<void> close() async {
    disposed = true;
    log.add('dispose ${host.target.host}');
    await closeGate?.future;
    if (!lingers) stores.live.remove(host.profile);
  }
}

class FaultStore extends MemorySettingsStore {
  bool Function(Map<String, dynamic>)? reject;

  /// Writes that match wait for [release] - and never reach the store if it
  /// does not come (a run that ends while it writes).
  bool Function(Map<String, dynamic>)? hold;
  final held = <Completer<void>>[];

  void release() {
    for (final gate in held) {
      if (!gate.isCompleted) gate.complete();
    }
    held.clear();
  }

  @override
  Future<void> write(Map<String, dynamic> json) async {
    if (hold?.call(json) == true) {
      final gate = Completer<void>();
      held.add(gate);
      await gate.future;
    }
    if (reject?.call(json) == true) throw StateError('disk full');
    await super.write(json);
  }
}

/// The written table in a stored settings snapshot.
KovawebProfileTable tableOf(Map<String, dynamic>? json) =>
    KovawebProfileTable.fromJson(json?['kovawebProfiles']);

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

List<int> certificateDer(String name) {
  final pem = fixtureText('$name.pem');
  final body = RegExp(
    r'-----BEGIN CERTIFICATE-----([\s\S]*?)-----END CERTIFICATE-----',
  ).firstMatch(pem)!.group(1)!;
  return base64Decode(body.replaceAll(RegExp(r'\s'), ''));
}

class Harness {
  Harness({SettingsController? settings, FakeStores? stores, Random? random})
    : stores = stores ?? FakeStores([]) {
    keeper = KovawebCookieKeeper(
      settings: settings,
      stores: this.stores,
      random: random,
    );
  }

  late final List<String> log = stores.log;
  final FakeStores stores;
  late final KovawebCookieKeeper keeper;
  final surfaces = <FakeSurface>[];
  final target = ValueNotifier<KovawebTarget?>(null);
  int attempts = 0;

  void Function(FakeSurface)? configure;
  KovawebSurface surface(KovawebSurfaceHost host) {
    final made = FakeSurface(host, log, stores);
    configure?.call(made);
    surfaces.add(made);
    return made;
  }

  int get loads => surfaces.fold(0, (sum, s) => sum + s.loads);

  Widget app({bool autoConnectOff = false, KovawebCookieKeeper? jar}) =>
      MaterialApp(
        home: Scaffold(
          body: KovawebTab(
            target: target,
            cookies: jar ?? keeper,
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
  final name = RegExp(r'^kovaweb-[0-9a-f]{32}$');

  testWidgets('iOS (any platform but Android): nothing opens in the app and no '
      'storage is touched; Android gets the profile-bound view', (
    tester,
  ) async {
    expect(kovawebFactoryFor(null), isNull);
    final android = kovawebFactoryFor(AndroidWebViewPlatform());
    expect(android, isNotNull);
    final ios = kovawebFactoryFor(WebKitWebViewPlatform());
    expect(ios, isNot(android));
    final settings = SettingsController(store: MemorySettingsStore());
    final h = Harness(settings: settings)..target.value = targetA;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KovawebTab(
            target: h.target,
            cookies: h.keeper,
            surfaceFactory: ios,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text(problem(KovawebProblem.platformBlocked)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
    await tester.pump();
    expect(find.text(problem(KovawebProblem.platformBlocked)), findsOneWidget);
    expect(h.log, isEmpty);
    expect(settings.value.kovawebProfiles.isEmpty, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'an address and a pin: kovaweb itself, from the first request, in '
    'the comma\'s own new profile written down first',
    (tester) async {
      final store = FaultStore();
      final settings = SettingsController(store: store);
      final h = Harness(settings: settings)..target.value = targetA;
      await tester.pumpWidget(h.app());
      await tester.pump();
      expect(h.surfaces, hasLength(1));
      final profile = h.keeper.profileOf(pinA)!;
      expect(profile, matches(name));
      expect(tableOf(store.data).active[pinA.hex], profile);
      expect(h.log, [
        'bind $profile fresh',
        'load https://192.168.0.5:8085/ $profile',
      ]);
      expect(tableOf(store.data).unbound, isEmpty);
      expect(
        find.byKey(const ValueKey('fake-web-192.168.0.5')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('kovaweb-loading')), findsOneWidget);
      h.surfaces.single.host.finished('https://192.168.0.5:8085/');
      await tester.pump();
      expect(find.byKey(const ValueKey('kovaweb-loading')), findsNothing);
      expect(find.byKey(const ValueKey('kovaweb-try')), findsNothing);
      // kovaweb_fullview_1218 (janpoo 12/18 07:47): the page takes everything
      // under the screen's one bar; the line with the address is only there
      // while there is no page (kovaweb_fullview_1218_test.dart).
      expect(find.textContaining('192.168.0.5:8085'), findsNothing);
      expect(
        find.byKey(const ValueKey('kova-settings-header')),
        findsOneWidget,
      );
    },
  );

  testWidgets('a profile write that fails opens nothing; 접속 시도 writes a new, '
      'unused name first', (tester) async {
    final store = FaultStore();
    final settings = SettingsController(store: store);
    final h = Harness(settings: settings)..target.value = targetA;
    store.reject = (json) => tableOf(json).active.containsKey(pinA.hex);
    await tester.pumpWidget(h.app());
    await tester.pump();
    expect(h.surfaces, isEmpty);
    expect(h.log, isEmpty);
    expect(find.text(problem(KovawebProblem.profileNotSaved)), findsOneWidget);
    final refused = settings.value.kovawebProfiles.active[pinA.hex];
    expect(h.keeper.profileOf(pinA), isNull);
    store.reject = null;
    await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
    await tester.pump();
    final profile = h.keeper.profileOf(pinA)!;
    expect(profile, isNot(refused));
    expect(h.log, [
      'bind $profile fresh',
      'load https://192.168.0.5:8085/ $profile',
    ]);
  });

  testWidgets('restart keeps the table: the same comma opens in the same '
      'profile (no new kovaweb login), not as a new one', (tester) async {
    final store = MemorySettingsStore();
    final stores = FakeStores([]);
    final first = Harness(
      settings: SettingsController(store: store),
      stores: stores,
    )..target.value = targetA;
    await tester.pumpWidget(first.app());
    await tester.pump();
    final profile = first.keeper.profileOf(pinA)!;
    await tester.pumpWidget(const SizedBox());
    stores.restart();
    final again = SettingsController(store: store);
    await again.load();
    final second = Harness(settings: again, stores: stores)
      ..target.value = targetA;
    stores.log.clear();
    await tester.pumpWidget(second.app());
    await tester.pump();
    expect(second.keeper.profileOf(pinA), profile);
    expect(stores.log, [
      'bind $profile',
      'load https://192.168.0.5:8085/ $profile',
    ]);
  });

  testWidgets('same IP, another pin: B opens at once in another new profile; '
      'A\'s view goes first, its late TLS callback is cancelled, and A\'s '
      'profile is kept for A (nothing cleared)', (tester) async {
    final h = Harness()..target.value = targetA;
    await tester.pumpWidget(h.app());
    await tester.pump();
    final a = h.surfaces.single;
    final profileA = h.keeper.profileOf(pinA)!;
    h.log.clear();
    h.target.value = targetSameIp;
    await tester.pump();
    final profileB = h.keeper.profileOf(pinB)!;
    expect(profileB, isNot(profileA));
    expect(h.log, [
      'dispose 192.168.0.5',
      'bind $profileB fresh',
      'load https://192.168.0.5:8085/ $profileB',
    ]);
    expect(h.surfaces[1].host.profile, profileB);
    a.tlsError('192.168.0.5', derA);
    expect((a.proceeds, a.cancels), (0, 1));
    expect(h.keeper.profileOf(pinA), profileA);
  });

  testWidgets('A->B->A: A\'s profile again once its old view is gone; while an '
      'old A view lingers, A gets a new profile and the old one is neither '
      'reused nor cleared - its late end changes nothing', (tester) async {
    final store = MemorySettingsStore();
    final h = Harness(settings: SettingsController(store: store))
      ..target.value = targetA;
    await tester.pumpWidget(h.app());
    await tester.pump();
    final a1 = h.keeper.profileOf(pinA)!;
    h.target.value = targetB;
    await tester.pump();
    h.target.value = targetA;
    await tester.pump();
    expect(h.keeper.profileOf(pinA), a1);
    // the old A view does not go away this time
    final gate = Completer<void>();
    h.surfaces.last
      ..lingers = true
      ..closeGate = gate;
    h.target.value = targetB;
    await tester.pump();
    h.target.value = targetA;
    await tester.pump();
    // its close is waited for at most closeTimeout, then it stays unknown
    await tester.pump(const Duration(seconds: 6));
    final a2 = h.keeper.profileOf(pinA)!;
    expect(a2, isNot(a1));
    expect(tableOf(store.data).retired[a1]?.state, KovawebDeletion.waiting);
    expect(tableOf(store.data).retired[a1]?.gate, isFalse);
    expect(
      h.log.where(
        (s) => s.contains(a1) && !s.startsWith('bind') && !s.startsWith('load'),
      ),
      isEmpty,
    );
    expect(h.log.last, 'load https://192.168.0.5:8085/ $a2');
    // the old view's late end: A2 stays, A1 is not cleared or brought back
    gate.complete();
    await tester.pump();
    expect(h.keeper.profileOf(pinA), a2);
    expect(h.log.where((s) => s == 'clear $a1' || s == 'delete $a1'), isEmpty);
  });

  testWidgets('a failed or hung close of the old view does not hold up another '
      'comma (its own profile) and is not taken as isolation', (tester) async {
    final h = Harness()..target.value = targetA;
    await tester.pumpWidget(h.app());
    await tester.pump();
    final gate = Completer<void>();
    final old = h.surfaces.single..closeGate = gate;
    h.target.value = targetSameIp;
    await tester.pump();
    expect(h.loads, 2);
    old.tlsError(targetA.host, derA);
    expect([old.cancels, old.proceeds], [1, 0]);
    gate.completeError(StateError('not isolated'));
    await tester.pump();
    expect(h.surfaces[1].host.isCurrent, isTrue);
    expect(find.byKey(const ValueKey('kovaweb-problem')), findsNothing);
  });

  testWidgets('removing a registration retires its profile in the same write; '
      'the same comma registered again opens only once the old one is settled, '
      'in a new profile', (tester) async {
    final commaA = RegisteredComma(pin: pinA, host: '192.168.0.5');
    final store = MemorySettingsStore();
    final settings = SettingsController(
      store: store,
      initial: AppSettings(registeredComma: commaA),
    );
    final h = Harness(settings: settings)..target.value = targetA;
    h.keeper.watch();
    await tester.pumpWidget(h.app());
    await tester.pump();
    final a1 = h.keeper.profileOf(pinA)!;
    h.stores.holdClear = Completer<void>();
    await settings.update((s) => s.withoutComma(commaA));
    // the registration and the retirement are one snapshot
    expect(store.data?['registeredComma'], isNull);
    expect(tableOf(store.data).retired[a1]?.gate, isTrue);
    expect(tableOf(store.data).active, isEmpty);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // the shown view went; deleting is refused (loaded here), clearing waits
    expect(h.surfaces.first.disposed, isTrue);
    expect(h.log, containsAllInOrder(['delete $a1', 'clear $a1']));
    final loadsBefore = h.loads;
    // registered again while the old data is not cleared yet: nothing opens
    await settings.update((s) => s.copyWith(registeredComma: commaA));
    await tester.pump();
    expect(h.loads, loadsBefore);
    expect(find.byKey(const ValueKey('kovaweb-preparing')), findsOneWidget);
    h.stores.holdClear!.complete();
    h.stores.holdClear = null;
    await tester.pump();
    await tester.pump();
    final a2 = h.keeper.profileOf(pinA)!;
    expect(a2, isNot(a1));
    expect(
      h.log.indexOf('cleared $a1'),
      lessThan(h.log.indexOf('load https://192.168.0.5:8085/ $a2')),
    );
    expect(tableOf(store.data).retired[a1]?.cleared, isTrue);
    h.keeper.dispose();
  });

  testWidgets('a removed registration that cannot be settled now (an old view '
      'lingers, or no DELETE_BROWSING_DATA) opens nothing for that comma until '
      'a later run; other commas open', (tester) async {
    final commaA = RegisteredComma(pin: pinA, host: '192.168.0.5');
    final store = MemorySettingsStore();
    final settings = SettingsController(
      store: store,
      initial: AppSettings(registeredComma: commaA),
    );
    final stores = FakeStores([])..deleteBrowsingData = false;
    final h = Harness(settings: settings, stores: stores)
      ..target.value = targetA;
    h.keeper.watch();
    await tester.pumpWidget(h.app());
    await tester.pump();
    final a1 = h.keeper.profileOf(pinA)!;
    await settings.update((s) => s.withoutComma(commaA));
    await tester.pump();
    await settings.update((s) => s.copyWith(registeredComma: commaA));
    await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
    await tester.pump();
    expect(
      find.text(problem(KovawebProblem.cookiesNotCleared)),
      findsOneWidget,
    );
    expect(h.loads, 1);
    expect(tableOf(store.data).retired[a1]?.settled, isFalse);
    // another comma is not held up
    h.target.value = targetB;
    await tester.pump();
    expect(h.loads, 2);
    h.keeper.dispose();
    // a later run: deleted before anything loads it, then A opens anew
    await tester.pumpWidget(const SizedBox());
    stores.restart();
    final again = SettingsController(store: store);
    await again.load();
    final next = Harness(settings: again, stores: stores)
      ..target.value = targetA;
    await tester.pumpWidget(next.app());
    await tester.pump();
    final a2 = next.keeper.profileOf(pinA)!;
    expect(a2, isNot(a1));
    expect(tableOf(store.data).retired[a1]?.state, KovawebDeletion.accepted);
    expect(next.loads, 1);
  });

  testWidgets('a retirement that could not be written opens nothing for that '
      'comma until it is written', (tester) async {
    final commaA = RegisteredComma(pin: pinA, host: '192.168.0.5');
    final store = FaultStore();
    final settings = SettingsController(
      store: store,
      initial: AppSettings(registeredComma: commaA),
    );
    final h = Harness(settings: settings)..target.value = targetA;
    h.keeper.watch();
    await tester.pumpWidget(h.app());
    await tester.pump();
    final a1 = h.keeper.profileOf(pinA)!;
    store.reject = (_) => true;
    await settings.update((s) => s.withoutComma(commaA));
    await tester.pump();
    expect(tableOf(store.data).retired, isEmpty);
    await settings.update((s) => s.copyWith(registeredComma: commaA));
    await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
    await tester.pump();
    expect(find.text(problem(KovawebProblem.profileNotSaved)), findsOneWidget);
    expect(h.loads, 1);
    store.reject = null;
    await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
    await tester.pump();
    expect(tableOf(store.data).retired[a1]?.gate, isTrue);
    expect(h.keeper.profileOf(pinA), isNot(a1));
    expect(h.loads, 2);
    h.keeper.dispose();
  });

  test('a later run: retired profiles are deleted before anything loads them '
      '(삭제 대기 -> 삭제 접수 -> 목록에서 사라짐); unknown ones on the device are '
      'retired; no name comes back in any state', () async {
    const waiting = 'kovaweb-11111111111111111111111111111111';
    const accepted = 'kovaweb-22222222222222222222222222222222';
    const unknown = 'kovaweb-33333333333333333333333333333333';
    const inUse = 'kovaweb-44444444444444444444444444444444';
    final store = MemorySettingsStore({
      'kovawebProfiles': {
        'retired': {
          waiting: {'pin': pinA.hex, 'state': 'waiting', 'gate': true},
          accepted: {'pin': pinB.hex, 'state': 'accepted'},
          inUse: {'state': 'waiting'},
        },
      },
    });
    final settings = SettingsController(store: store);
    await settings.load();
    final stores = FakeStores([])..device.addAll([waiting, unknown, inUse]);
    stores.live.add(inUse);
    // the first new name would be an old one: it is not handed out
    final random = Scripted(List.filled(16, 0x11));
    final keeper = KovawebCookieKeeper(
      settings: settings,
      stores: stores,
      random: random,
    );
    final claim = await keeper.claim(pinA);
    final table = tableOf(store.data);
    expect(table.retired[waiting]?.state, KovawebDeletion.accepted);
    expect(table.retired[accepted]?.state, KovawebDeletion.gone);
    expect(table.retired[unknown]?.state, KovawebDeletion.accepted);
    expect(table.retired[unknown]?.pin, isNull);
    expect(table.retired[inUse]?.state, KovawebDeletion.waiting);
    expect(claim.profile, isNot(anyOf(waiting, accepted, unknown, inUse)));
    expect(claim.profile, matches(name));
    expect(claim.fresh, isTrue);
    expect(stores.log, containsAll(['delete $waiting', 'delete $unknown']));
    expect(stores.log, isNot(contains('delete $inUse')));
    keeper.dispose();
    settings.dispose();
  });

  // fix5 (비서실장님 c955f94 종합 검토) — 회귀 시험, 고치기 전에 먼저 넣음
  testWidgets('(1) no MULTI_PROFILE for a while is no proof that the old data '
      'is gone: supported -> support lost -> registration removed -> support '
      'back; the profile stays 재사용 금지·삭제 대기 with its gate until it '
      'is really deleted', (tester) async {
    final commaA = RegisteredComma(pin: pinA, host: '192.168.0.5');
    final store = MemorySettingsStore();
    final settings = SettingsController(
      store: store,
      initial: AppSettings(registeredComma: commaA),
    );
    final h = Harness(settings: settings)..target.value = targetA;
    h.keeper.watch();
    await tester.pumpWidget(h.app());
    await tester.pump();
    final a1 = h.keeper.profileOf(pinA)!;
    expect(h.loads, 1);
    KovawebRetired? a1Now() => tableOf(store.data).retired[a1];
    // the phone's WebView loses MULTI_PROFILE (another version)
    h.stores.multiProfile = false;
    await settings.update((s) => s.withoutComma(commaA));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(a1Now()?.gate, isTrue);
    expect(a1Now()?.state, KovawebDeletion.waiting);
    expect(a1Now()?.cleared, isFalse);
    // registered again: nothing opens while nothing is known about A1
    await settings.update((s) => s.copyWith(registeredComma: commaA));
    await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
    await tester.pump();
    expect(
      find.text(problem(KovawebProblem.cookiesNotCleared)),
      findsOneWidget,
    );
    expect(h.loads, 1);
    h.keeper.dispose();
    // a later run, still without MULTI_PROFILE: the sweep learns nothing
    await tester.pumpWidget(const SizedBox());
    h.stores.restart();
    final again = SettingsController(store: store);
    await again.load();
    final next = Harness(settings: again, stores: h.stores)
      ..target.value = targetA;
    next.keeper.watch();
    await tester.pumpWidget(next.app());
    await tester.pump();
    expect(
      find.text(problem(KovawebProblem.cookiesNotCleared)),
      findsOneWidget,
    );
    expect(a1Now()?.state, KovawebDeletion.waiting);
    expect(a1Now()?.cleared, isFalse);
    expect(next.loads, 0);
    // support is back: A1 is deleted (삭제 접수), then A opens anew
    h.stores.multiProfile = true;
    await tester.tap(find.byKey(const ValueKey('kovaweb-try')));
    await tester.pump();
    await tester.pump();
    final a2 = next.keeper.profileOf(pinA)!;
    expect(a2, isNot(a1));
    expect(a1Now()?.state, KovawebDeletion.accepted);
    expect(next.loads, 1);
    next.keeper.dispose();
  });

  test('(2) a later run writes an unknown profile\'s retirement down before '
      'it deletes it: a failed write deletes nothing; a run that ends while '
      'it writes deletes nothing; a restart whose first random name is that '
      'very one never hands it out', () async {
    const unknown = 'kovaweb-55555555555555555555555555555555';
    final store = FaultStore();
    final stores = FakeStores([])..device.add(unknown);
    // 1. the write fails: nothing is deleted
    store.reject = (_) => true;
    final first = SettingsController(store: store);
    await first.load();
    final keeper1 = KovawebCookieKeeper(
      settings: first,
      stores: stores,
      random: Scripted(List.filled(16, 0x55)),
    );
    final refused = await keeper1.claim(pinA);
    expect(refused.profile, isNull);
    expect(stores.log, isNot(contains('delete $unknown')));
    expect(stores.device, contains(unknown));
    keeper1.dispose();
    // 2. the run ends while the retirement is being written
    store
      ..reject = null
      ..hold = (_) => true;
    final second = SettingsController(store: store);
    await second.load();
    final keeper2 = KovawebCookieKeeper(
      settings: second,
      stores: stores,
      random: Scripted(List.filled(16, 0x55)),
    );
    unawaited(keeper2.claim(pinA));
    await pumpEventQueue();
    expect(store.held, isNotEmpty);
    expect(stores.log, isNot(contains('delete $unknown')));
    expect(tableOf(store.data).retired, isEmpty);
    keeper2.dispose();
    // 3. a restart (the held write never landed); the first random name
    // is that very one again
    store.hold = null;
    stores.restart();
    final third = SettingsController(store: store);
    await third.load();
    final keeper3 = KovawebCookieKeeper(
      settings: third,
      stores: stores,
      random: Scripted(List.filled(16, 0x55)),
    );
    final claim = await keeper3.claim(pinA);
    expect(claim.profile, isNot(unknown));
    expect(claim.profile, matches(name));
    expect(
      tableOf(store.data).retired[unknown]?.state,
      KovawebDeletion.accepted,
    );
    expect(stores.log.where((l) => l == 'delete $unknown'), hasLength(1));
    keeper3.dispose();
    third.dispose();
  });

  test('(3) removing a registration gates every profile of that comma, also '
      'the ones retired before (an A->B->A rotation)', () {
    final commaA = RegisteredComma(pin: pinA, host: '192.168.0.5');
    const rotated = 'kovaweb-88888888888888888888888888888888';
    const active = 'kovaweb-99999999999999999999999999999999';
    final before = AppSettings(
      registeredComma: commaA,
      kovawebProfiles: KovawebProfileTable.empty
          .withActive(pinA.hex, rotated)
          .retiring(pinA.hex, gate: false)
          .withActive(pinA.hex, active),
    );
    final after = before.withoutComma(commaA).kovawebProfiles;
    expect(after.active, isEmpty);
    expect(after.retired[rotated]?.gate, isTrue);
    expect(after.retired[active]?.gate, isTrue);
  });

  test('(3) a registration removed while a claim rotates a busy profile: that '
      'claim makes no new active profile, the rotated-out one gets the '
      'removal\'s gate, and a new registration waits for it', () async {
    final commaA = RegisteredComma(pin: pinA, host: '192.168.0.5');
    const p1 = 'kovaweb-66666666666666666666666666666666';
    final store = FaultStore();
    final settings = SettingsController(
      store: store,
      initial: AppSettings(
        registeredComma: commaA,
        kovawebProfiles: KovawebProfileTable.empty
            .withActive(pinA.hex, p1)
            .boundNow(p1),
      ),
    );
    // an old view of P1 lingers (its end unknown)
    final stores = FakeStores([])
      ..device.add(p1)
      ..live.add(p1);
    final keeper = KovawebCookieKeeper(settings: settings, stores: stores)
      ..watch();
    // the rotation's write (P1 retired, no gate) waits on the disk
    store.hold = (json) => tableOf(json).retired[p1]?.gate == false;
    final pending = keeper.claim(pinA);
    await pumpEventQueue();
    expect(store.held, hasLength(1));
    // meanwhile the registration is removed
    final removed = settings.update((s) => s.withoutComma(commaA));
    store.hold = null;
    store.release();
    final claim = await pending;
    await removed;
    await pumpEventQueue();
    expect(claim.profile, isNull);
    // it ended for the registration change - not only because P1 is busy
    expect(claim.problem?.name, 'registrationChanged');
    expect(settings.value.registeredCommas, isEmpty);
    expect(settings.value.kovawebProfiles.active, isEmpty);
    expect(tableOf(store.data).active, isEmpty);
    expect(tableOf(store.data).retired[p1]?.gate, isTrue);
    // registered again: P1's old view may still live, so nothing opens
    await settings.update((s) => s.copyWith(registeredComma: commaA));
    final again = await keeper.claim(pinA);
    expect(again.profile, isNull);
    expect(again.problem, KovawebProblem.cookiesNotCleared);
    expect(tableOf(store.data).active, isEmpty);
    keeper.dispose();
    settings.dispose();
  });

  test('(3) a registration removed while a claim asks whether its profile is '
      'free: that claim ends - it hands out neither the now retired profile '
      'nor a new one, and no active profile is written', () async {
    final commaA = RegisteredComma(pin: pinA, host: '192.168.0.5');
    const p1 = 'kovaweb-77777777777777777777777777777777';
    final store = MemorySettingsStore();
    final settings = SettingsController(
      store: store,
      initial: AppSettings(
        registeredComma: commaA,
        kovawebProfiles: KovawebProfileTable.empty
            .withActive(pinA.hex, p1)
            .boundNow(p1),
      ),
    );
    final stores = FakeStores([])..device.add(p1);
    final keeper = KovawebCookieKeeper(settings: settings, stores: stores)
      ..watch();
    stores.holdFree = Completer<void>();
    final pending = keeper.claim(pinA);
    await pumpEventQueue();
    await settings.update((s) => s.withoutComma(commaA));
    stores.holdFree!.complete();
    stores.holdFree = null;
    final claim = await pending;
    await pumpEventQueue();
    expect(claim.profile, isNull);
    // by name: this file also compiles against 599932e (the red run)
    expect(claim.problem?.name, 'registrationChanged');
    expect(settings.value.registeredCommas, isEmpty);
    expect(settings.value.kovawebProfiles.active, isEmpty);
    expect(tableOf(store.data).active, isEmpty);
    expect(settings.value.kovawebProfiles.retired[p1]?.gate, isTrue);
    keeper.dispose();
    settings.dispose();
  });

  test('(3) a registration removed while the first claim cleans up earlier '
      'runs (its sweep waits for the device\'s list): that claim ends and '
      'writes no active profile', () async {
    final commaA = RegisteredComma(pin: pinA, host: '192.168.0.5');
    const p1 = 'kovaweb-abababababababababababababababab';
    final store = MemorySettingsStore();
    final settings = SettingsController(
      store: store,
      initial: AppSettings(
        registeredComma: commaA,
        kovawebProfiles: KovawebProfileTable.empty
            .withActive(pinA.hex, p1)
            .boundNow(p1),
      ),
    );
    final stores = FakeStores([])..device.add(p1);
    final keeper = KovawebCookieKeeper(settings: settings, stores: stores)
      ..watch();
    stores.holdNames = Completer<void>();
    final pending = keeper.claim(pinA);
    await pumpEventQueue();
    await settings.update((s) => s.withoutComma(commaA));
    stores.holdNames!.complete();
    stores.holdNames = null;
    final claim = await pending;
    await pumpEventQueue();
    expect(claim.profile, isNull);
    expect(claim.problem?.name, 'registrationChanged');
    expect(settings.value.registeredCommas, isEmpty);
    expect(settings.value.kovawebProfiles.active, isEmpty);
    expect(tableOf(store.data).active, isEmpty);
    expect(tableOf(store.data).retired[p1]?.gate, isTrue);
    keeper.dispose();
    settings.dispose();
  });

  test('(3) a registration removed and the same comma registered again while '
      'a claim waits (A-B-A): the old claim ends with nothing; a claim of the '
      'new registration opens only after the old profile is settled, in a new '
      'profile', () async {
    final commaA = RegisteredComma(pin: pinA, host: '192.168.0.5');
    const p1 = 'kovaweb-cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd';
    final store = MemorySettingsStore();
    final settings = SettingsController(
      store: store,
      initial: AppSettings(
        registeredComma: commaA,
        kovawebProfiles: KovawebProfileTable.empty
            .withActive(pinA.hex, p1)
            .boundNow(p1),
      ),
    );
    final stores = FakeStores([])..device.add(p1);
    final keeper = KovawebCookieKeeper(settings: settings, stores: stores)
      ..watch();
    stores.holdFree = Completer<void>();
    final pending = keeper.claim(pinA);
    await pumpEventQueue();
    await settings.update((s) => s.withoutComma(commaA));
    await settings.update((s) => s.copyWith(registeredComma: commaA));
    expect(settings.value.registeredCommas.map((c) => c.pin.hex), [pinA.hex]);
    stores.holdFree!.complete();
    stores.holdFree = null;
    final old = await pending;
    // the old claim: nothing, though the same comma is registered again
    expect(old.profile, isNull);
    expect(old.problem?.name, 'registrationChanged');
    expect(settings.value.kovawebProfiles.active, isEmpty);
    expect(tableOf(store.data).active, isEmpty);
    expect(tableOf(store.data).retired[p1]?.gate, isTrue);
    // the new registration's own claim
    final fresh = await keeper.claim(pinA);
    expect(fresh.profile, matches(name));
    expect(fresh.profile, isNot(p1));
    expect(fresh.fresh, isTrue);
    final table = tableOf(store.data);
    expect(table.retired[p1]?.settled, isTrue);
    expect(table.active[pinA.hex], fresh.profile);
    expect(stores.log, contains('delete $p1'));
    keeper.dispose();
    settings.dispose();
  });

  test('the table reads only well-formed entries; a name for two commas or '
      'also retired is retired, never active', () {
    const one = 'kovaweb-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    const two = 'kovaweb-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    final table = KovawebProfileTable.fromJson({
      'active': {
        pinA.hex: one,
        pinB.hex: one,
        'cc' * 32: two,
        'not a pin': two,
        'dd' * 32: 'kovaweb-short',
      },
      'unbound': [two, 'kovaweb-ffffffffffffffffffffffffffffffff'],
      'retired': {
        two: {'pin': 'cc' * 32, 'state': 'accepted'},
        'bad': {'state': 'waiting'},
      },
    });
    expect(table.active, isEmpty);
    expect(table.unbound, isEmpty);
    expect(table.retired.keys, unorderedEquals([one, two]));
    expect(table.retired[two]?.state, KovawebDeletion.accepted);
    final round = KovawebProfileTable.fromJson(
      jsonDecode(jsonEncode(table.toJson())),
    );
    expect(round, table);
    final settings = AppSettings(
      kovawebProfiles: const KovawebProfileTable().withActive(pinA.hex, two),
    );
    expect(
      AppSettings.fromJson(
        jsonDecode(jsonEncode(settings.toJson())) as Map<String, dynamic>,
      ).kovawebProfiles.active[pinA.hex],
      two,
    );
    expect(
      const AppSettings().toJson().containsKey('kovawebProfiles'),
      isFalse,
    );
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
    expect(h.log, isEmpty);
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
    final profileB = b.host.profile;
    expect(
      h.log.indexOf('dispose 192.168.0.5'),
      lessThan(h.log.indexOf('load https://192.168.0.6:8085/ $profileB')),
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

  testWidgets('connection on, off, on again; a failure, then 접속 시도 tries '
      'kovaweb directly (the road view connection is not waited for)', (
    tester,
  ) async {
    final h = Harness()..target.value = targetA;
    await tester.pumpWidget(h.app());
    await tester.pump();
    final profile = h.keeper.profileOf(pinA)!;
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
    // the same comma again: its own profile (a registered browser opens)
    expect(h.log, ['bind $profile', 'load https://192.168.0.5:8085/ $profile']);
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
      final stores = FakeStores([]);
      final keeper = KovawebCookieKeeper(settings: settings, stores: stores);
      addTearDown(() {
        gateway.dispose();
        link.dispose();
        keeper.dispose();
      });
      final surfaces = <FakeSurface>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsScreen(
              controller: gateway,
              settings: settings,
              link: link,
              initialTab: SettingsTab.kovapilot,
              kovawebCookies: keeper,
              kovawebSurfaceFactory: fake
                  ? (host) {
                      final made = FakeSurface(host, stores.log, stores);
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
      expect(
        settings.value.kovawebProfiles.active[pinA.hex],
        surfaces.single.host.profile,
      );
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
      final (surfaces, settings) = await pumpTab(
        tester,
        registered: true,
        fake: false,
      );
      expect(surfaces, isEmpty);
      expect(find.text(problem(KovawebProblem.unsupported)), findsOneWidget);
      expect(settings.value.kovawebProfiles.isEmpty, isTrue);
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
      final keeper = KovawebCookieKeeper(
        settings: settings,
        stores: FakeStores([]),
      );
      addTearDown(keeper.dispose);
      Widget screen() => MaterialApp(
        home: Scaffold(
          body: SettingsScreen(
            controller: gateway,
            settings: settings,
            kovaParams: kova,
            initialTab: SettingsTab.kovapilot,
            kovawebCookies: keeper,
          ),
        ),
      );
      await tester.pumpWidget(screen());
      await tester.pump();
      // kovalink_mockup_1217: the tabs are reached from the summary now.
      for (final tab in [
        SettingsTab.app,
        SettingsTab.kovapilot,
        SettingsTab.install,
        SettingsTab.kovapilot,
      ]) {
        await openSettingsTab(tester, tab);
        await tester.pumpAndSettle();
        expect(find.byType(KovaParamsPanel), findsNothing, reason: tab.name);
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
