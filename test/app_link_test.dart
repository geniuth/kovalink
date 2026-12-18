// kova_kovaweb_1216_fix2 [인증 고침 A1] (D10 A, janpoo 12/16 18:46): the app's
// read-only token for the VPN. The fake comma answers with the answers
// measured on the real gateway app (kovapilot tests/test_kovaweb_app_link_1216.py,
// test/fixtures/kovaweb_app_link_1216.json): the old owner pairing 403, a wrong
// code, the token, the health of a read token, and after a recovery 401.
// A real app against a real comma is not checked here.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/features/connect/vpn_view_link_card.dart';
import 'package:kovalink/src/network/app_link.dart';
import 'package:kovalink/src/network/comma_registry.dart';
import 'package:kovalink/src/network/device_discovery.dart';
import 'package:kovalink/src/network/owner_pairing.dart';
import 'package:kovalink/src/services/comma_link.dart';
import 'package:kovalink/src/settings/app_settings.dart';

import 'support/fake_wifi_gateway.dart';

void main() {
  late SettingsController settings;
  late MemoryCommaTokenStore tokens;
  late CommaLink link;

  setUp(() {
    HttpOverrides.global = null;
    settings = SettingsController(store: MemorySettingsStore());
    tokens = MemoryCommaTokenStore();
    link = CommaLink(
      settings: settings,
      tokens: tokens,
      timeout: const Duration(seconds: 3),
    );
  });

  tearDown(() {
    link.dispose();
    settings.dispose();
  });

  KovaDevice wifi(FakeWifiGateway g) => KovaDevice(
    host: g.address,
    port: g.port,
    bindScope: 'wifi',
    secure: true,
    localNetwork: true,
    pin: fixturePin(pinDeviceA),
  );

  String measuredToken() =>
      (FakeWifiGateway.measured('confirmRight')['body'] as Map)['token']
          as String;

  test('the measured answers are the ones the app reads', () {
    expect(FakeWifiGateway.measured('oldPair')['status'], 403);
    expect(
      (FakeWifiGateway.measured('oldConfirm')['body'] as Map)['error'],
      containsPair('code', 'link_read_only'),
    );
    expect(FakeWifiGateway.measured('confirmRight')['status'], 200);
    expect(measuredToken(), matches(RegExp(r'^[0-9a-f]{64}$')));
    final health = FakeWifiGateway.measured('healthWifiReader')['body'] as Map;
    expect(health['reader'], isTrue);
    expect(health['owner'], isFalse);
    expect(health['bindScope'], 'wifi');
    expect(FakeWifiGateway.measured('healthWifiAfterRecovery')['status'], 401);
  });

  test('the old way stays refused, the kovaweb code gives the read token and '
      'the session sends it', () async {
    final g = await FakeWifiGateway.start(
      address: '127.0.0.2',
      localNetwork: true,
    );
    addTearDown(g.close);
    g.kovawebLink = true;
    expect(await link.open(wifi(g)), isNull);
    expect(await link.requestOwnerCode(), isA<OwnerCodeRefused>());
    expect(await link.confirmOwnerCode(g.pairCode), isA<OwnerCodeFailed>());
    final wrong = await link.confirmAppLinkCode('000000');
    expect(wrong, isA<AppLinkWrong>());
    expect((wrong as AppLinkWrong).remaining, 4);
    expect(link.isOwner, isFalse);
    final right = await link.confirmAppLinkCode(g.appLinkCode);
    expect(right, isA<AppLinkAccepted>());
    expect((right as AppLinkAccepted).token, measuredToken());
    expect(await tokens.read(fixturePin(pinDeviceA)), measuredToken());
    expect(link.isOwner, isTrue); // the session sends the token (reads only)
    expect(link.health?.reader, isTrue);
    expect(link.health?.owner, isFalse);
    expect(link.registered?.pin, fixturePin(pinDeviceA));
    expect(g.requests.where((r) => r.path == '/v1/app-link/confirm').length, 2);
    expect(
      g.requests.lastWhere((r) => r.path == '/v1/health').authorization,
      'Bearer ${measuredToken()}',
    );
  });

  test('a read token that ended (kovaweb recovery) is dropped on the next '
      'connection, as a revoked owner token', () async {
    final g = await FakeWifiGateway.start(
      address: '127.0.0.2',
      localNetwork: true,
    );
    addTearDown(g.close);
    g.kovawebLink = true;
    await link.open(wifi(g));
    expect(
      await link.confirmAppLinkCode(g.appLinkCode),
      isA<AppLinkAccepted>(),
    );
    // the comma recovered: the token is no longer one of its credentials
    // (the comma's 401 as measured after the recovery)
    g.readerToken = null;
    final reopened = CommaLink(
      settings: settings,
      tokens: tokens,
      timeout: const Duration(seconds: 3),
    );
    addTearDown(reopened.dispose);
    expect(await reopened.open(wifi(g)), isNull);
    expect(reopened.ownerRejected, isTrue);
    expect(reopened.isOwner, isFalse);
  });

  testWidgets('the card takes the code and says what happened', (tester) async {
    late FakeWifiGateway g;
    await tester.runAsync(() async {
      g = await FakeWifiGateway.start(address: '127.0.0.2', localNetwork: true);
      g.kovawebLink = true;
      await link.open(wifi(g));
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: link,
            builder: (context, _) => VpnViewLinkCard(link: link),
          ),
        ),
      ),
    );
    expect(find.text('VPN으로 보기 연결'), findsOneWidget);
    Future<void> settle(bool Function() done) async {
      for (var i = 0; i < 60 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await tester.enterText(
      find.byKey(const ValueKey('vpn-view-link-code')),
      '000000',
    );
    await tester.tap(find.byKey(const ValueKey('vpn-view-link-get')));
    await settle(
      () => find
          .byKey(const ValueKey('vpn-view-link-message'))
          .evaluate()
          .isNotEmpty,
    );
    expect(find.text('코드가 틀렸어요. 남은 횟수 4'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('vpn-view-link-code')),
      g.appLinkCode,
    );
    await tester.tap(find.byKey(const ValueKey('vpn-view-link-get')));
    await settle(
      () => find
          .byKey(const ValueKey('vpn-view-link-linked'))
          .evaluate()
          .isNotEmpty,
    );
    expect(find.byKey(const ValueKey('vpn-view-link-linked')), findsOneWidget);
    expect(find.byKey(const ValueKey('vpn-view-link-forget')), findsOneWidget);
    expect(find.byKey(const ValueKey('vpn-view-link-code')), findsNothing);
    expect(
      find.text('보기 인증을 저장했어요. VPN을 켠 뒤 IP로 연결에서 콤마의 VPN 주소를 넣어 주세요.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => g.close());
    await tester.pump(const Duration(seconds: 20));
  });
}
