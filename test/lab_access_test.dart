import 'package:kovalink/src/network/ssh_public_key.dart';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/kova_params/kova_params_client.dart';
import 'package:kovalink/src/network/comma_registry.dart';
import 'package:kovalink/src/network/device_discovery.dart';
import 'package:kovalink/src/network/lab_access.dart';
import 'package:kovalink/src/services/comma_link.dart';
import 'package:kovalink/src/settings/app_settings.dart';

import 'support/fake_wifi_gateway.dart';

void main() {
  late SettingsController settings;
  late CommaLink link;
  late FakeWifiGateway g;
  late LabAccessClient client;

  setUp(() async {
    settings = SettingsController(store: MemorySettingsStore());
    link = CommaLink(settings: settings, tokens: MemoryCommaTokenStore());
    client = LabAccessClient(link);
    g = await FakeWifiGateway.start(address: '127.0.0.2', localNetwork: true);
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
  });

  tearDown(() async {
    link.dispose();
    settings.dispose();
    await g.close();
  });

  Future<void> owner() async {
    await link.requestOwnerCode();
    await link.confirmOwnerCode(g.pairCode);
  }

  SshPublicKey customKey() {
    final type = utf8.encode('ssh-ed25519');
    return SshPublicKey.parse(
      'ssh-ed25519 ${base64Encode([0, 0, 0, type.length, ...type, 0, 0, 0, 32, ...List.generate(32, (i) => i + 1)])} fixture',
    );
  }

  test(
    'custom key endpoint uses pinned owner session, leaves bundled key missing',
    () async {
      await owner();
      g.labCustomSupported = true;
      expect(
        (await client.run(LabAccessAction.status)).customKeysSupported,
        isTrue,
      );
      final key = customKey();
      final result = await client.run(
        LabAccessAction.addCustom,
        publicKey: key,
      );
      expect(result.fingerprint, key.fingerprint);
      expect(result.installed, isTrue);
      expect(result.sshEnabled, isTrue);
      expect(g.labInstalled, isFalse);
      expect(g.labWrites, ['keys']);
      expect(jsonDecode(g.labBodies.single), {'publicKey': key.normalizedLine});
      expect(g.requests.last.authorization, 'Bearer ${g.issuedToken}');
    },
  );
  test('custom key without owner or argument sends no writes', () async {
    await expectLater(
      client.run(LabAccessAction.addCustom, publicKey: customKey()),
      throwsA(isA<LabAccessException>()),
    );
    await owner();
    await expectLater(
      client.run(LabAccessAction.addCustom),
      throwsA(isA<LabAccessException>()),
    );
    expect(g.labWrites, isEmpty);
  });
  test('custom fingerprint mismatch cannot report success', () async {
    await owner();
    g.labCustomSupported = true;
    g.labFingerprintOverride = 'SHA256:wrong';
    await expectLater(
      client.run(LabAccessAction.addCustom, publicKey: customKey()),
      throwsA(isA<LabAccessException>()),
    );
    expect(g.labWrites, ['keys']);
  });
  test(
    'custom key offroad denial and unsupported endpoint are not success',
    () async {
      await owner();
      expect(
        (await client.run(LabAccessAction.status)).customKeysSupported,
        isFalse,
      );
      await expectLater(
        client.run(LabAccessAction.addCustom, publicKey: customKey()),
        throwsA(isA<LabAccessException>()),
      );
      g.labCustomSupported = true;
      g.offroad = false;
      await expectLater(
        client.run(LabAccessAction.addCustom, publicKey: customKey()),
        throwsA(isA<LabAccessException>()),
      );
      expect(g.labWrites, isEmpty);
    },
  );

  test('custom response cannot replace existing keys', () {
    final response = KovaHttpResponse(
      200,
      jsonEncode({
        'key': {'state': 'installed', 'fingerprint': 'SHA256:test'},
        'ssh': {'enabled': true, 'willEnable': false, 'user': 'comma'},
        'hostname': null,
        'canChange': true,
        'changed': {'added': true, 'replaced': 1, 'sshEnabled': true},
      }),
    );
    expect(
      () => LabAccessStatus.decode(response, LabAccessAction.addCustom),
      throwsA(isA<LabAccessException>()),
    );
  });

  test(
    'custom missing fingerprint or false installed/SSH never succeeds',
    () async {
      await owner();
      g.labCustomSupported = true;
      for (final mode in ['fingerprint', 'state', 'ssh']) {
        g.labResponse = {
          'key': {
            'state': mode == 'state' ? 'missing' : 'installed',
            if (mode != 'fingerprint') 'fingerprint': customKey().fingerprint,
          },
          'ssh': {
            'enabled': mode != 'ssh',
            'willEnable': false,
            'user': 'comma',
          },
          'hostname': null,
          'canChange': true,
          'changed': {'added': true, 'replaced': 0, 'sshEnabled': true},
        };
        await expectLater(
          client.run(LabAccessAction.addCustom, publicKey: customKey()),
          throwsA(isA<LabAccessException>()),
        );
      }
    },
  );

  test('restricted-key conflict is not mislabeled as parking error', () {
    final response = KovaHttpResponse(
      409,
      jsonEncode({
        'error': {
          'code': 'lab_access_key_conflict',
          'message': 'private server data',
        },
      }),
    );
    expect(
      () => LabAccessStatus.decode(response, LabAccessAction.addCustom),
      throwsA(
        isA<LabAccessException>().having(
          (e) => e.message,
          'message',
          allOf(contains('기존 접속 제한'), isNot(contains('private server data'))),
        ),
      ),
    );
  });
  test('other or malformed 409 keeps existing safe-state guidance', () {
    for (final body in [
      'not json',
      '{}',
      '{"error":null}',
      '{"error":{"code":"not_offroad"}}',
    ]) {
      expect(
        () => LabAccessStatus.decode(
          KovaHttpResponse(409, body),
          LabAccessAction.addCustom,
        ),
        throwsA(
          isA<LabAccessException>().having(
            (e) => e.message,
            'message',
            contains('P·시동 꺼짐'),
          ),
        ),
      );
    }
  });

  test('custom 503 warns partial save without asserting success', () {
    expect(
      () => LabAccessStatus.decode(
        KovaHttpResponse(503, 'private backend data'),
        LabAccessAction.addCustom,
      ),
      throwsA(
        isA<LabAccessException>().having(
          (e) => e.message,
          'message',
          allOf(
            contains('이미 저장됐을 수'),
            contains('같은 공개키'),
            isNot(contains('private backend data')),
          ),
        ),
      ),
    );
    expect(
      () => LabAccessStatus.decode(
        KovaHttpResponse(503, ''),
        LabAccessAction.status,
      ),
      throwsA(
        isA<LabAccessException>().having(
          (e) => e.message,
          'message',
          '콤마의 실험실 키 서비스가 아직 준비되지 않았어요.',
        ),
      ),
    );
  });

  test('not owner sends no lab requests', () async {
    expect(client.canManage, isFalse);
    await expectLater(
      client.run(LabAccessAction.add),
      throwsA(isA<LabAccessException>()),
    );
    expect(g.labReads, 0);
    expect(g.labWrites, isEmpty);
  });

  test('owner reads without writes; verifies add via pinned TLS', () async {
    await owner();
    expect((await client.run(LabAccessAction.status)).installed, isFalse);
    expect(g.labWrites, isEmpty);
    final added = await client.run(LabAccessAction.add);
    expect(added.installed, isTrue);
    expect(added.sshEnabled, isTrue);
    expect(added.hostname, 'comma-test-device');
    expect(g.requests.last.authorization, 'Bearer ${g.issuedToken}');
    expect(g.labWrites, ['install']);
    expect(g.labBodies, ['']);
  });

  test('changed session discards delayed result', () async {
    await owner();
    g.labDelay = const Duration(milliseconds: 100);
    final result = client.run(LabAccessAction.status);
    final assertion = expectLater(result, throwsA(isA<LabAccessException>()));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    link.session!.close();
    await assertion;
  });

  test('nested final schema requires authoritative add result', () {
    Map<String, Object?> good() => {
      'key': {
        'state': 'installed',
        'comment': 'openclaw-kova-device',
        'fingerprint': 'SHA256:test',
      },
      'ssh': {'enabled': true, 'willEnable': false, 'user': 'comma'},
      'hostname': 'comma-test',
      'canChange': true,
      'tailscale': null,
      'changed': {'added': false, 'replaced': 0, 'sshEnabled': false},
    };
    LabAccessStatus decode(Object body) => LabAccessStatus.decode(
      KovaHttpResponse(200, jsonEncode(body)),
      LabAccessAction.add,
    );
    expect(
      decode(good()).installed,
      isTrue,
      reason: 'already installed is success',
    );
    expect(decode(good()..['hostname'] = null).hostname, isNull);
    for (final body in [
      {},
      [],
      good()..remove('hostname'),
      good()..remove('changed'),
      good()..['hostname'] = 'bad\ncopy',
      good()..['canChange'] = 'true',
      good()..['ssh'] = {'enabled': false, 'willEnable': true, 'user': 'comma'},
      good()..['key'] = {'state': 'missing'},
      good()
        ..['changed'] = {'added': true, 'replaced': -1, 'sshEnabled': false},
    ]) {
      expect(() => decode(body), throwsA(isA<LabAccessException>()));
    }
    expect(
      () => LabAccessStatus.decode(
        const KovaHttpResponse(200, 'bad json'),
        LabAccessAction.status,
      ),
      throwsA(isA<LabAccessException>()),
    );
  });

  test('errors remain errors', () async {
    await owner();
    for (final code in [401, 403, 404, 409, 500, 503]) {
      g.labCode = code;
      await expectLater(
        client.run(LabAccessAction.status),
        throwsA(isA<LabAccessException>()),
      );
    }
  });
}
