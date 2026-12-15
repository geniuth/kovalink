import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/app/kovalink_app.dart';
import 'package:kovalink/src/features/connect/tailscale_vpn_card.dart';
import 'package:kovalink/src/network/comma_registry.dart';
import 'package:kovalink/src/network/device_discovery.dart';
import 'package:kovalink/src/services/comma_link.dart';
import 'package:kovalink/src/settings/app_settings.dart';
import '../../test/support/fake_wifi_gateway.dart';
import 'shot_support.dart';
import '../../test/support/lab_key_fixtures.dart';

void main() {
  for (final (name, size, scale) in [
    ('normal', const Size(412, 915), 1.0),
    ('small-2x', const Size(320, 568), 2.0),
    ('landscape-2x', const Size(800, 400), 2.0),
  ]) {
    testWidgets('lab access $name', (tester) async {
      await tester.runAsync(loadReviewFonts);
      HttpOverrides.global = null;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      late SettingsController settings;
      late CommaLink link;
      late FakeWifiGateway g;
      await tester.runAsync(() async {
        settings = SettingsController(store: MemorySettingsStore());
        link = CommaLink(settings: settings, tokens: MemoryCommaTokenStore());
        g = await FakeWifiGateway.start(
          address: '127.0.0.2',
          localNetwork: true,
        );
        await link.open(
          KovaDevice(
            host: g.address,
            port: g.port,
            bindScope: 'wifi',
            secure: true,
            localNetwork: true,
            pin: fixturePin(pinDeviceA),
          ),
        );
        await link.requestOwnerCode();
        await link.confirmOwnerCode(g.pairCode);
      });
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: KovaLinkApp.theme(Brightness.light),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              appBar: AppBar(title: const Text('장치 연결')),
              body: ListView(children: [TailscaleVpnCard(link: link)]),
            ),
          ),
        ),
      );
      Future<void> frames() async {
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 35)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      g.labKeyManagementSupported = true;
      g.labKeyListing = listingFixture(last: true);
      g.labKeyRemoval = listingFixture(removal: true, empty: true);
      await frames();
      await tester.tap(find.byKey(const ValueKey('lab-access-open')));
      await frames();
      final manager = find.byKey(const ValueKey('lab-access-manage-keys'));
      await tester.ensureVisible(manager);
      await tester.tap(manager);
      await frames();
      await saveBoundary(tester, boundary, 'registered-keys-$name');
      final remove = find.byKey(ValueKey('lab-key-remove-$keyA'));
      await tester.ensureVisible(remove);
      await frames();
      await saveBoundary(tester, boundary, 'registered-entry-$name');
      await tester.tap(remove);
      await frames();
      await saveBoundary(tester, boundary, 'registered-confirm-$name');
      await tester.tap(find.byKey(const ValueKey('lab-key-confirm-remove')));
      await frames();
      await saveBoundary(tester, boundary, 'registered-removed-$name');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      link.dispose();
      settings.dispose();
      await tester.runAsync(g.close);
      tester.view.reset();
    });
  }
}
