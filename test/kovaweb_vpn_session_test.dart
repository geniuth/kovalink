// App target selection and embedded surface fixture; no real VPN/WebView.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/features/settings/kovaweb_policy.dart';
import 'package:kovalink/src/features/settings/kovaweb_tab.dart';
import 'package:kovalink/src/network/comma_registry.dart';
import 'package:kovalink/src/network/device_discovery.dart';
import 'package:kovalink/src/network/gateway_session.dart';
import 'package:kovalink/src/network/kovapilot_endpoints.dart';
import 'package:kovalink/src/settings/app_settings.dart';
import 'network_read_access_test.dart' show NetworkLink;
import 'kovaweb_tab_test.dart' show FakeStores, FakeSurface;
import 'kovaweb_policy_test.dart' show certificateDer;
import 'support/fake_wifi_gateway.dart';
import 'support/fake_kova_gateway.dart';

void main() {
  final pin = fixturePin(pinDeviceA);
  GatewaySession session(String host, {bool secure = true, int port = 8083}) =>
      GatewaySession.withTransport(
        FakeKovaGateway(),
        endpoints: KovapilotEndpoints(host: host, port: port, secure: secure),
        localNetworkPin: pin,
      );

  test(
    'tokenless connected VPN wins over saved LAN, never inferred from saved VPN',
    () {
      final vpn = session('100.90.80.70');
      addTearDown(vpn.close);
      final registered = [
        RegisteredComma(pin: pin, host: '192.168.0.5', vpnHost: '100.90.80.71'),
      ];
      final target = kovawebTargetFor(session: vpn, registered: registered)!;
      expect(target.origin.toString(), 'https://100.90.80.70:8085/');
      expect(target.pin, pin);
      expect(vpn.sendsToken, isFalse);
      expect(kovawebTargetFor(registered: registered)!.host, '192.168.0.5');
      vpn.close();
      expect(kovawebTargetFor(session: vpn), isNull);
    },
  );

  test(
    'VPN selection requires pinned secure API session and canonical tailnet address',
    () {
      for (final host in [
        '8.8.8.8',
        '100.63.255.255',
        '100.128.0.1',
        'comma.example',
      ]) {
        final s = session(host);
        addTearDown(s.close);
        expect(kovawebTargetFor(session: s), isNull, reason: host);
      }
      for (final s in [
        session('100.90.80.70', secure: false),
        session('100.90.80.70', port: 8082),
      ]) {
        addTearDown(s.close);
        expect(kovawebTargetFor(session: s), isNull);
      }
    },
  );

  test('VPN web target retains exact origin and certificate rejection', () {
    final target = KovawebTarget(host: '100.90.80.70', pin: pin);
    expect(kovawebKeeps(target, 'https://100.90.80.70:8085/'), isTrue);
    for (final url in [
      'http://100.90.80.70:8085/',
      'https://100.90.80.71:8085/',
      'https://192.168.0.5:8085/',
      'https://100.90.80.70:8083/',
      'https://user@100.90.80.70:8085/',
    ]) {
      expect(kovawebKeeps(target, url), isFalse);
    }
    KovawebTlsVerdict judge(
      String name, {
      String host = '100.90.80.70',
      bool current = true,
    }) => judgeKovawebTls(
      target: target,
      current: current,
      scheme: 'https',
      host: host,
      port: 8085,
      certificateDer: certificateDer(name),
    );
    expect(judge('device_a'), KovawebTlsVerdict.proceed);
    expect(judge('device_b'), KovawebTlsVerdict.otherCertificate);
    expect(
      judge('device_a', host: '192.168.0.5'),
      KovawebTlsVerdict.otherOrigin,
    );
    expect(judge('device_a', current: false), KovawebTlsVerdict.stale);
  });

  testWidgets(
    'connected manual VPN reaches embedded web without Wi-Fi discovery; IP changes recreate surface',
    (tester) async {
      final settings = SettingsController(store: MemorySettingsStore());
      final link = NetworkLink(
        settings: settings,
        tokens: MemoryCommaTokenStore(),
      );
      final watch = KovawebTargetWatch(link: link, settings: settings);
      final stores = FakeStores([]);
      final keeper = KovawebCookieKeeper(settings: settings, stores: stores);
      final surfaces = <FakeSurface>[];
      addTearDown(() {
        watch.dispose();
        keeper.dispose();
        link.dispose();
        settings.dispose();
      });
      Future<void> connect(String host) async {
        final result = await link.open(
          KovaDevice(
            host: host,
            port: 8083,
            bindScope: 'tailnet',
            secure: true,
            localNetwork: true,
            pin: pin,
          ),
        );
        expect(result, isNull);
      }

      await connect('100.90.80.70');
      expect(watch.value!.host, '100.90.80.70');
      var searches = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KovawebTab(
              target: watch,
              cookies: keeper,
              onConnectAttempt: () async {
                searches++;
              },
              surfaceFactory: (host) {
                final surface = FakeSurface(host, stores.log, stores);
                surfaces.add(surface);
                return surface;
              },
            ),
          ),
        ),
      );
      await tester.pump();
      expect(surfaces, hasLength(1));
      expect(
        surfaces.single.host.target.origin.toString(),
        'https://100.90.80.70:8085/',
      );
      expect(surfaces.single.loads, 1);
      expect(searches, 0);
      expect(link.session!.authorization, isEmpty);
      final first = surfaces.single;
      await connect('100.90.80.71');
      await tester.pump();
      await tester.pump();
      expect(first.disposed, isTrue);
      expect(
        surfaces.last.host.target.origin.toString(),
        'https://100.90.80.71:8085/',
      );
      expect(surfaces.last.host.target.pin, pin);
      first.tlsError('100.90.80.70', certificateDer('device_a'));
      expect(first.cancels, 1);
      expect(searches, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
