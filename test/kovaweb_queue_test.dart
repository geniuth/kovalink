// Registration lifetime tests; only the stores and platform replies are simulated.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/features/settings/kovaweb_policy.dart';
import 'package:kovalink/src/features/settings/kovaweb_tab.dart';
import 'package:kovalink/src/features/settings/settings_screen.dart';
import 'package:kovalink/src/network/comma_registry.dart';
import 'package:kovalink/src/network/gateway_pin.dart';
import 'package:kovalink/src/services/gateway_controller.dart';
import 'package:kovalink/src/settings/app_settings.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'kovaweb_adapter_test.dart' show Recorder, fakeNative;
import 'kovaweb_tab_test.dart' show FakeStores, tableOf;

void main() {
  final pin = GatewayPin.fromHex('aa' * 32)!;
  // No usable LAN address: the settings tab itself will not start requests.
  final comma = RegisteredComma(pin: pin, host: '');
  for (final again in [false, true]) {
    test(
      'queued claim keeps its caller generation (re-register: $again)',
      () async {
        final store = MemorySettingsStore();
        final settings = SettingsController(
          store: store,
          initial: AppSettings(registeredComma: comma),
        );
        final hold = Completer<void>();
        final stores = FakeStores([])..holdNames = hold;
        final keeper = KovawebCookieKeeper(settings: settings, stores: stores)
          ..watch();
        final first = keeper.claim(pin);
        await pumpEventQueue();
        final queued = keeper.claim(pin);
        await settings.update((s) => s.withoutComma(comma));
        if (again) {
          await settings.update((s) => s.copyWith(registeredComma: comma));
        }
        hold.complete();
        expect((await first).problem, KovawebProblem.registrationChanged);
        final result = await queued;
        expect(result.profile, isNull);
        expect(result.problem, KovawebProblem.registrationChanged);
        expect(settings.value.kovawebProfiles.active, isEmpty);
        expect(tableOf(store.data).active, isEmpty);
        // A genuinely new request is allowed, also for a live-session pin.
        expect((await keeper.claim(pin)).profile, isNotNull);
        keeper.dispose();
        settings.dispose();
      },
    );
  }
  testWidgets('settings-owned keeper cancels same-pin remove and re-register', (
    tester,
  ) async {
    final store = MemorySettingsStore();
    final settings = SettingsController(
      store: store,
      initial: AppSettings(registeredComma: comma),
    );
    final controller = GatewayController();
    final r = Recorder();
    WebViewPlatform.instance = r;
    fakeNative(r);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel(KovawebAndroid.channelName),
            null,
          ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsScreen(
            controller: controller,
            settings: settings,
            initialTab: SettingsTab.kovapilot,
          ),
        ),
      ),
    );
    await tester.pump();
    final keeper = tester.widget<KovawebTab>(find.byType(KovawebTab)).cookies;
    final hold = Completer<void>();
    r.gates['names'] = hold;
    final pending = keeper.claim(pin);
    await tester.pump();
    expect(r.calls, contains('names'));
    await settings.update((s) => s.withoutComma(comma));
    await settings.update((s) => s.copyWith(registeredComma: comma));
    hold.complete();
    await tester.pump();
    final result = await pending;
    expect(result.profile, isNull);
    expect(result.problem, KovawebProblem.registrationChanged);
    expect(settings.value.kovawebProfiles.active, isEmpty);
    expect(tableOf(store.data).active, isEmpty);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    settings.dispose();
  });
}
