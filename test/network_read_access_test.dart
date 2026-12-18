import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/network/device_discovery.dart';
import 'package:kovalink/src/kova_params/kova_params_client.dart';
import 'package:kovalink/src/kova_params/kova_params_controller.dart';
import 'package:kovalink/src/services/gateway_controller.dart';
import 'package:kovalink/src/services/vehicle_support_controller.dart';
import 'vehicle_info_test.dart' show infoJson;
import 'package:kovalink/src/network/gateway_session.dart';
import 'package:kovalink/src/network/kovapilot_endpoints.dart';
import 'package:kovalink/src/network/comma_registry.dart';
import 'package:kovalink/src/services/comma_link.dart';
import 'package:kovalink/src/settings/app_settings.dart';
import 'support/fake_wifi_gateway.dart';
import 'support/fake_kova_gateway.dart';

class ReadTransport implements KovaParamsTransport {
  ReadTransport({this.scope = 'tailnet'});
  final String scope;
  final paths = <String>[];
  @override
  Future<KovaHttpResponse> get(Uri uri, Duration timeout) async {
    paths.add(uri.path);
    if (uri.path == '/v1/health') {
      return KovaHttpResponse(
        200,
        jsonEncode({
          'status': 'ok',
          'schemaVersion': 1,
          'bindScope': scope,
          'authentication': 'localNetwork',
        }),
      );
    }
    if (uri.path == '/v1/vehicle-info') {
      return KovaHttpResponse(200, jsonEncode(infoJson()));
    }
    if (uri.path == '/v1/kova-params') {
      final document = FakeKovaGateway().document();
      for (final setting in document['settings'] as List) {
        setting['access'] = 'readOnly';
      }
      return KovaHttpResponse(200, jsonEncode(document));
    }
    return const KovaHttpResponse(401, '{}');
  }

  @override
  Future<KovaHttpResponse> postJson(
    Uri uri,
    String body,
    Duration timeout,
  ) async => throw StateError('no writes permitted');
  @override
  void close() {}
}

class NetworkLink extends CommaLink {
  NetworkLink({required super.settings, required super.tokens});
  @override
  Future<GatewayCheck> check(GatewaySession session) async => (
    problem: null,
    health: const KovaGatewayHealth(
      status: 'ok',
      schemaVersion: 1,
      bindScope: 'tailnet',
      authentication: 'localNetwork',
    ),
  );
}

void main() {
  final pin = fixturePin(pinDeviceA);
  ProbeResult probe(
    String host,
    String scope, {
    String auth = 'localNetwork',
  }) => judgeGatewayChallenge(
    host,
    8083,
    200,
    [],
    jsonEncode({
      'status': 'ok',
      'schemaVersion': 1,
      'bindScope': scope,
      'authentication': auth,
    }),
    pin,
  );
  test(
    'VPN localNetwork health selects a pinned session without registration or token',
    () {
      final result = probe('100.90.80.70', 'tailnet');
      expect(result.outcome, ProbeOutcome.kova);
      expect(result.device!.localNetwork, isTrue);
      expect(result.device!.bindScope, 'tailnet');
      final settings = SettingsController(store: MemorySettingsStore());
      final tokens = MemoryCommaTokenStore();
      final link = CommaLink(settings: settings, tokens: tokens);
      addTearDown(link.dispose);
      addTearDown(settings.dispose);
      expect(link.canSelect(result.device!), isTrue);
      expect(link.canAttach(result.device!), isTrue);
      final session = GatewaySession(
        endpoints: const KovapilotEndpoints(
          host: '100.90.80.70',
          port: 8083,
          secure: true,
        ),
        localNetworkPin: result.device!.pin,
      );
      addTearDown(session.close);
      expect(session.expectedScope, 'tailnet');
      expect(session.wifiAuthentication, 'localNetwork');
      expect(session.sendsToken, isFalse);
      expect(session.authorization, isEmpty);
      expect(tokens.tokens, isEmpty);
      expect(settings.value.registeredComma, isNull);
    },
  );
  test(
    'opening verified VPN ignores stale stored tokens and creates pinned tokenless session',
    () async {
      final settings = SettingsController(store: MemorySettingsStore());
      final tokens = MemoryCommaTokenStore();
      await tokens.write(pin, testToken);
      await settings.update(
        (s) => s.copyWith(
          registeredComma: RegisteredComma(pin: pin, host: '192.168.1.10'),
        ),
      );
      final link = NetworkLink(settings: settings, tokens: tokens);
      addTearDown(link.dispose);
      addTearDown(settings.dispose);
      final device = probe('100.90.80.70', 'tailnet').device!;
      expect(await link.open(device), isNull);
      expect(link.session!.localNetworkPin, pin);
      expect(link.session!.authorization, isEmpty);
      expect(link.isOwner, isFalse);
      final first = link.session;
      expect(await link.open(device), isNull);
      expect(link.session, same(first));
      expect(
        tokens.tokens,
        isNotEmpty,
        reason: 'no credential deletion or migration',
      );
    },
  );
  test(
    'VPN settings and vehicle info read without token while app writes remain locked',
    () async {
      final transport = ReadTransport();
      final session = GatewaySession.withTransport(
        transport,
        endpoints: const KovapilotEndpoints(
          host: '100.90.80.70',
          port: 8083,
          secure: true,
        ),
        localNetworkPin: pin,
      );
      final params = KovaParamsController(pollInterval: null, readOnly: true);
      params.lastReadAt = DateTime(
        2000,
      ); // Previous Wi-Fi document must not stale a fresh VPN read session.
      final settings = SettingsController(store: MemorySettingsStore());
      final link = CommaLink(
        settings: settings,
        tokens: MemoryCommaTokenStore(),
      );
      final gateway = GatewayController()..mode = GatewayMode.live;
      final cache = VehicleSupportController(
        store: MemoryVehicleSupportStore(),
      );
      final binding = VehicleSupportBinding(
        cache: cache,
        params: params,
        gateway: gateway,
        settings: settings,
        link: link,
      );
      addTearDown(() {
        binding.dispose();
        cache.dispose();
        gateway.dispose();
        link.dispose();
        settings.dispose();
        params.dispose();
        session.close();
      });
      expect(
        await params.connect(session.endpoints.origin, session: session),
        isNull,
      );
      await Future<void>.delayed(Duration.zero);
      await cache.persisted;
      expect(params.isAuthenticatedSession, isTrue);
      expect(params.document, isNotNull);
      expect(params.status, KovaLinkStatus.connected);
      expect(params.writeLock, isNot(KovaWriteLock.none));
      expect(cache.value?.vehicleInfo?.selectedVehicleName, 'IONIQ 9');
      expect(transport.paths, [
        '/v1/health',
        '/v1/kova-params',
        '/v1/vehicle-info',
      ]);
      expect(await params.refresh(), isTrue);
      expect(transport.paths.where((p) => p == '/v1/kova-params').length, 2);
      expect(await params.setValue('e2e.level', 4), isNull);
      expect(transport.paths, isNot(contains('/v1/settings')));
    },
  );
  for (final endpoint in [
    ('192.168.1.10', 8082, 'wifi'),
    ('100.90.80.70', 8083, 'tailnet'),
  ]) {
    testWidgets('network read polling without registration: ${endpoint.$3}', (
      tester,
    ) async {
      final transport = ReadTransport(scope: endpoint.$3);
      final session = GatewaySession.withTransport(
        transport,
        endpoints: KovapilotEndpoints(
          host: endpoint.$1,
          port: endpoint.$2,
          secure: true,
        ),
        localNetworkPin: pin,
      );
      final params = KovaParamsController(
        readOnly: true,
        pollInterval: const Duration(seconds: 5),
      );
      addTearDown(() {
        params.dispose();
        session.close();
      });
      await params.connect(session.endpoints.origin, session: session);
      expect(params.status, KovaLinkStatus.connected);
      expect(session.authorization, isEmpty);
      expect(params.writeLock, KovaWriteLock.appReadOnly);
      expect(transport.paths.where((p) => p == '/v1/kova-params').length, 1);
      await tester.pump(const Duration(seconds: 5));
      expect(transport.paths.where((p) => p == '/v1/kova-params').length, 2);
      expect(await params.setValue('e2e.level', 4), isNull);
      params.disconnect();
    });
  }
  test('network scope spoofing is refused', () {
    for (final pair in [
      ('192.168.1.10', 'tailnet'),
      ('8.8.8.8', 'tailnet'),
      ('100.90.80.70', 'wifi'),
    ]) {
      expect(probe(pair.$1, pair.$2).outcome, ProbeOutcome.notKova);
    }
    expect(
      probe('100.90.80.70', 'tailnet', auth: 'bearer').outcome,
      ProbeOutcome.notKova,
    );
    expect(
      judgeGatewayChallenge(
        '100.90.80.70',
        8083,
        200,
        [],
        jsonEncode({
          'status': 'ok',
          'schemaVersion': 1,
          'bindScope': 'tailnet',
          'authentication': 'localNetwork',
        }),
        null,
      ).outcome,
      ProbeOutcome.notKova,
    );
  });
}
