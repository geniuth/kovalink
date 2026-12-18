// kovalink_review_fixes (비서실장님 12/17 01:44 검토 L3): 'VPN으로 보기 연결'
// when the phone's secure storage will not keep the read token the comma gave.
// Before, that error left CommaLink.confirmAppLinkCode and the card stayed busy
// for good. Now it is a failure that says a new code is needed: the button
// works again, nothing shows as linked or is registered, neither the token nor
// the code is in the text or the log, and a new code from kovaweb links. The
// fake comma answers as measured on the real gateway (app_link_test); a real
// phone keystore is not checked here.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/features/connect/vpn_view_link_card.dart';
import 'package:kovalink/src/network/app_link.dart';
import 'package:kovalink/src/network/comma_registry.dart';
import 'package:kovalink/src/network/device_discovery.dart';
import 'package:kovalink/src/network/gateway_pin.dart';
import 'package:kovalink/src/services/comma_link.dart';
import 'package:kovalink/src/settings/app_settings.dart';

import 'support/fake_wifi_gateway.dart';

/// The phone's secure storage refusing to save. Its error carries the token,
/// as a platform message might, so showing or logging it would leak it.
class _RefusingTokenStore extends MemoryCommaTokenStore {
  bool refuse = true;
  int writes = 0;

  /// When set, a save waits for it (to look at the card meanwhile).
  Completer<void>? hold;

  @override
  Future<void> write(GatewayPin pin, String token) async {
    writes++;
    if (hold case final gate?) await gate.future;
    if (refuse) {
      throw PlatformException(
        code: 'keystore',
        message: 'could not keep $token for ${pin.hex}',
      );
    }
    return super.write(pin, token);
  }
}

const _newCode = '731406';

void main() {
  late SettingsController settings;
  late _RefusingTokenStore tokens;
  late CommaLink link;

  setUp(() {
    HttpOverrides.global = null;
    settings = SettingsController(store: MemorySettingsStore());
    tokens = _RefusingTokenStore();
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

  test('a token the phone cannot keep is a failure that asks for a new code; '
      'nothing is linked or registered and a new code then links', () async {
    final g = await FakeWifiGateway.start(
      address: '127.0.0.2',
      localNetwork: true,
    );
    addTearDown(g.close);
    g.kovawebLink = true;
    expect(await link.open(wifi(g)), isNull);
    final code = g.appLinkCode;
    final failed = await link.confirmAppLinkCode(code);
    expect(failed, isA<AppLinkFailed>());
    final message = (failed as AppLinkFailed).message;
    expect(message, AppLinkText.notSaved);
    expect(message, contains('새 코드'));
    expect(message, isNot(contains(measuredToken())));
    expect(message, isNot(contains(code)));
    expect(tokens.writes, 1);
    expect(tokens.tokens, isEmpty);
    expect(link.isOwner, isFalse); // the session sends no token
    expect(link.registered, isNull);
    expect(settings.value.registeredCommas, isEmpty);

    // kovaweb makes a new code (the comma used the old one up).
    tokens.refuse = false;
    g.appLinkCode = _newCode;
    final right = await link.confirmAppLinkCode(_newCode);
    expect(right, isA<AppLinkAccepted>());
    expect(await tokens.read(fixturePin(pinDeviceA)), measuredToken());
    expect(link.isOwner, isTrue);
    expect(link.health?.reader, isTrue);
    expect(link.registered?.pin, fixturePin(pinDeviceA));
  });

  testWidgets('the card: busy while saving, then the button works again with '
      'no linked state and no secret on screen or in the log; a new code '
      'links', (tester) async {
    late FakeWifiGateway g;
    await tester.runAsync(() async {
      g = await FakeWifiGateway.start(address: '127.0.0.2', localNetwork: true);
      g.kovawebLink = true;
      await link.open(wifi(g));
    });
    final logged = <String>[];
    final originalDebugPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message != null) logged.add(message);
    };
    try {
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
      Future<void> settle(bool Function() done) async {
        for (var i = 0; i < 60 && !done(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      FilledButton getButton() => tester.widget<FilledButton>(
        find.byKey(const ValueKey('vpn-view-link-get')),
      );
      String screenText() => tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data ?? '')
          .join('\n');

      final code = g.appLinkCode;
      tokens.hold = Completer<void>();
      await tester.enterText(
        find.byKey(const ValueKey('vpn-view-link-code')),
        code,
      );
      await tester.tap(find.byKey(const ValueKey('vpn-view-link-get')));
      await settle(() => tokens.writes == 1);
      await tester.pump();
      // Saving: busy, and nothing says linked yet.
      expect(tokens.writes, 1);
      expect(getButton().onPressed, isNull);
      expect(find.byKey(const ValueKey('vpn-view-link-linked')), findsNothing);
      expect(find.textContaining('연결했어요'), findsNothing);

      tokens.hold!.complete();
      await settle(
        () => find
            .byKey(const ValueKey('vpn-view-link-message'))
            .evaluate()
            .isNotEmpty,
      );
      expect(find.text(AppLinkText.notSaved), findsOneWidget);
      expect(getButton().onPressed, isNotNull);
      expect(find.byKey(const ValueKey('vpn-view-link-linked')), findsNothing);
      expect(find.byKey(const ValueKey('vpn-view-link-forget')), findsNothing);
      expect(find.textContaining('연결했어요'), findsNothing);
      expect(screenText(), isNot(contains(measuredToken())));
      expect(screenText(), isNot(contains(code)));
      expect(logged.join('\n'), isNot(contains(measuredToken())));
      expect(logged.join('\n'), isNot(contains(code)));
      expect(tester.takeException(), isNull);
      expect(link.registered, isNull);

      // A new code from kovaweb, and the phone keeps it this time.
      tokens.refuse = false;
      g.appLinkCode = _newCode;
      await tester.enterText(
        find.byKey(const ValueKey('vpn-view-link-code')),
        _newCode,
      );
      await tester.tap(find.byKey(const ValueKey('vpn-view-link-get')));
      await settle(
        () => find
            .byKey(const ValueKey('vpn-view-link-linked'))
            .evaluate()
            .isNotEmpty,
      );
      expect(
        find.byKey(const ValueKey('vpn-view-link-linked')),
        findsOneWidget,
      );
      expect(
        find.text('보기 인증을 저장했어요. VPN을 켠 뒤 IP로 연결에서 콤마의 VPN 주소를 넣어 주세요.'),
        findsOneWidget,
      );
      expect(tokens.tokens[fixturePin(pinDeviceA).hex], measuredToken());
      expect(screenText(), isNot(contains(measuredToken())));
      expect(logged.join('\n'), isNot(contains(measuredToken())));
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => g.close());
      await tester.pump(const Duration(seconds: 20));
    } finally {
      debugPrint = originalDebugPrint;
    }
  });
}
