// kova_gwlight_1222 (janpoo 12/22 18:48 '게이트웨이는 최대한 가벼워야해', 19:06
// '2. B'): the app reads the comma's settings once on connect and again only
// while a screen that shows them watches; it sends back the ETag it holds and
// keeps its document on 304 (an older gateway sends none: whole documents as
// before); the telemetry socket asks for 10 frames a second (`?hz=10`, which
// an older gateway ignores) while the endpoint shown stays as it was.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/kova_params/kova_params_client.dart';
import 'package:kovalink/src/kova_params/kova_params_controller.dart';
import 'package:kovalink/src/services/gateway_controller.dart';

import 'support/fake_kova_gateway.dart';

/// A gateway from kova_gwlight_1222: an ETag with every document, 304 for it.
class _EtagGateway extends FakeKovaGateway implements KovaConditionalTransport {
  final List<String?> sent = [];
  int whole = 0;
  int notModified = 0;

  @override
  Future<KovaHttpResponse> getIfNoneMatch(
    Uri uri,
    Duration timeout,
    String? etag,
  ) async {
    if (uri.path != '/v1/kova-params') return get(uri, timeout);
    gets++;
    sent.add(etag);
    final body = jsonEncode(document());
    final tag = '"r$revision-${body.length}"';
    if (etag == tag) {
      notModified++;
      return KovaHttpResponse(304, '', etag: tag);
    }
    whole++;
    return KovaHttpResponse(200, body, etag: tag);
  }
}

KovaParamsController _controller(
  FakeKovaGateway gateway, {
  bool watchedOnly = true,
  Duration? poll = const Duration(milliseconds: 40),
  DateTime Function()? clock,
}) => KovaParamsController(
  clientFactory: (endpoint, onError) => KovaParamsClient.tryCreate(
    endpoint,
    transport: gateway,
    onError: onError,
  ),
  pollInterval: poll,
  pollWhileWatchedOnly: watchedOnly,
  clock: clock,
  readOnly: true,
);

Future<void> _wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  test(
    'the app controller reads on connect and again only while watched',
    () async {
      final gateway = FakeKovaGateway();
      final kova = _controller(gateway);
      addTearDown(kova.dispose);
      expect(await kova.connect('http://127.0.0.1:18082'), isNull);
      final connected = gateway.gets;
      await _wait(250);
      expect(gateway.gets, connected, reason: 'nothing watches: no re-read');
      kova.watch();
      expect(kova.watching, isTrue);
      await _wait(250);
      expect(gateway.gets, greaterThanOrEqualTo(connected + 3));
      kova.unwatch();
      expect(kova.watching, isFalse);
      await _wait(60);
      final stopped = gateway.gets;
      await _wait(250);
      expect(gateway.gets, stopped, reason: 'the last watch gone: no re-read');
    },
  );

  test(
    'a controller without pollWhileWatchedOnly re-reads as before',
    () async {
      final gateway = FakeKovaGateway();
      final kova = _controller(gateway, watchedOnly: false);
      addTearDown(kova.dispose);
      await kova.connect('http://127.0.0.1:18082');
      final connected = gateway.gets;
      await _wait(250);
      expect(gateway.gets, greaterThanOrEqualTo(connected + 3));
    },
  );

  test('a document not re-read because nothing watches is not old', () async {
    var now = DateTime(2026, 12, 22, 20);
    final gateway = FakeKovaGateway();
    final kova = _controller(gateway, poll: null, clock: () => now);
    final older = _controller(
      FakeKovaGateway(),
      watchedOnly: false,
      poll: null,
      clock: () => now,
    );
    addTearDown(kova.dispose);
    addTearDown(older.dispose);
    await kova.connect('http://127.0.0.1:18082');
    await older.connect('http://127.0.0.1:18082');
    now = now.add(const Duration(minutes: 2));
    expect(kova.status, KovaLinkStatus.connected);
    expect(older.status, KovaLinkStatus.stale, reason: 'as before');
    // watched from now: old only [staleAfter] after the watch began
    gateway.down = true;
    kova.watch();
    await _wait(10);
    expect(
      kova.status,
      KovaLinkStatus.stale,
      reason: 'the read on watch failed',
    );
    kova.unwatch();
  });

  test(
    '304 for the ETag held keeps the document; a change comes whole',
    () async {
      final gateway = _EtagGateway();
      final kova = _controller(gateway, poll: null);
      addTearDown(kova.dispose);
      await kova.connect('http://127.0.0.1:18082');
      final first = kova.document;
      expect(first, isNotNull);
      expect(gateway.sent, [null], reason: 'no document held: no ETag');
      final readAt = kova.lastReadAt;
      await _wait(5);
      expect(await kova.refresh(), isTrue);
      expect(gateway.sent.last, isNotNull);
      expect(gateway.notModified, 1);
      expect(identical(kova.document, first), isTrue);
      expect(kova.lastReadAt!.isAfter(readAt!), isTrue);
      gateway.externalWrite('e2e.level', 7);
      expect(await kova.refresh(), isTrue);
      expect(gateway.whole, 2);
      expect(kova.document!.setting('e2e.level')!.value, 7);
      kova.disconnect();
      await kova.connect('http://127.0.0.1:18082');
      expect(gateway.sent.last, isNull, reason: 'a new connection reads whole');
    },
  );

  test(
    'the dart:io transport sends If-None-Match and reads the ETag',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final seen = <String?>[];
      final doc = jsonEncode(FakeKovaGateway().document());
      server.listen((request) async {
        final asked = request.headers.value(HttpHeaders.ifNoneMatchHeader);
        seen.add(asked);
        final response = request.response;
        response.headers.set(HttpHeaders.etagHeader, '"abc"');
        if (asked == '"abc"') {
          response.statusCode = HttpStatus.notModified;
        } else {
          response.headers.contentType = ContentType.json;
          response.write(doc);
        }
        await response.close();
      });
      final client = KovaParamsClient(
        Uri.parse('http://127.0.0.1:${server.port}'),
      );
      addTearDown(client.close);
      final whole = await client.fetchIfChanged(null);
      expect(whole.unchanged, isFalse);
      expect(whole.document, isNotNull);
      expect(whole.etag, '"abc"');
      final same = await client.fetchIfChanged('"abc"');
      expect(same.unchanged, isTrue);
      expect(same.etag, '"abc"');
      expect(seen, [null, '"abc"']);
    },
  );

  test('an older gateway (no conditional transport) reads as before', () async {
    final gateway = FakeKovaGateway();
    final client = KovaParamsClient.tryCreate(
      'http://127.0.0.1:18082',
      transport: gateway,
    )!;
    final fetched = await client.fetchIfChanged('"x"');
    expect(fetched.unchanged, isFalse);
    expect(fetched.etag, isNull);
    expect(fetched.document, isNotNull);
  });

  test(
    'the telemetry socket asks for 10 a second; the endpoint stays',
    () async {
      expect(
        GatewayController.telemetryWireUrl(
          'ws://192.168.0.40:8082/v1/telemetry',
        ),
        'ws://192.168.0.40:8082/v1/telemetry?hz=10',
      );
      expect(
        GatewayController.telemetryWireUrl('wss://10.0.0.7:8082/v1/telemetry'),
        'wss://10.0.0.7:8082/v1/telemetry?hz=10',
      );
      expect(
        GatewayController.telemetryWireUrl('ws://127.0.0.1:8082/v1/other'),
        'ws://127.0.0.1:8082/v1/other',
      );
      expect(
        GatewayController.telemetryWireUrl(
          'ws://127.0.0.1:8082/v1/telemetry?hz=20',
        ),
        'ws://127.0.0.1:8082/v1/telemetry?hz=20',
      );
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final asked = <Map<String, String>>[];
      server.listen((request) async {
        asked.add(request.uri.queryParameters);
        final ws = await WebSocketTransformer.upgrade(request);
        ws.add('{"speedMps": 10}');
      });
      final gateway = GatewayController()..startDemo();
      final url = 'ws://127.0.0.1:${server.port}/v1/telemetry';
      expect(await gateway.connectInBackground(url), isTrue);
      expect(gateway.mode, GatewayMode.live);
      expect(gateway.connectedEndpoint, url);
      expect(asked.single, {'hz': '10'});
      gateway.dispose();
      await server.close(force: true);
    },
  );
}
