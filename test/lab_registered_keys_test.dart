import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/kova_params/kova_params_client.dart';
import 'package:kovalink/src/network/lab_access.dart';
import 'package:kovalink/src/network/lab_registered_keys.dart';
import 'package:kovalink/src/network/comma_registry.dart';
import 'package:kovalink/src/network/device_discovery.dart';
import 'package:kovalink/src/services/comma_link.dart';
import 'package:kovalink/src/settings/app_settings.dart';
import 'support/fake_wifi_gateway.dart';
import 'support/lab_key_fixtures.dart';

void main() {
  LabKeySnapshot decode(Object body, {bool removal = false}) =>
      LabKeySnapshot.decode(
        KovaHttpResponse(200, jsonEncode(body)),
        removal: removal,
      );
  test('strict listing metadata, grouped duplicates, and removal schema', () {
    final value = decode(listingFixture());
    expect(value.keys.first.occurrences, 2);
    expect(value.keys.first.restricted, isTrue);
    expect(value.unreadableLines, 1);
    final bad = <Object>[
      [],
      {},
      listingFixture()..['keyManagementSupported'] = false,
      listingFixture()..['revision'] = 'bad',
      listingFixture()..['unreadableLines'] = -1,
      listingFixture()..['canChange'] = 'true',
      listingFixture()..['ssh'] = {'enabled': true, 'user': 'root'},
      listingFixture()..['keys'] = [keyFixture(), keyFixture()],
    ];
    for (final field in [
      'id',
      'fingerprint',
      'type',
      'comment',
      'restricted',
      'occurrences',
    ]) {
      bad.add(listingFixture()..['keys'] = [keyFixture()..remove(field)]);
    }
    for (final field in [
      'id',
      'fingerprint',
      'type',
      'restricted',
      'occurrences',
    ]) {
      bad.add(listingFixture()..['keys'] = [keyFixture()..[field] = null]);
    }
    bad.add(listingFixture()..['keys'] = [keyFixture(occurrences: 0)]);
    for (final body in bad) {
      expect(() => decode(body), throwsA(isA<LabKeyException>()));
    }
    for (final changed in [
      null,
      {'removed': -1, 'alreadyAbsent': false},
      {'removed': 0, 'alreadyAbsent': false},
      {'removed': 2, 'alreadyAbsent': true},
    ]) {
      expect(
        () => decode(
          listingFixture(removal: true)..['changed'] = changed,
          removal: true,
        ),
        throwsA(isA<LabKeyException>()),
      );
    }
    expect(
      decode(
        listingFixture(removal: true, absent: true),
        removal: true,
      ).alreadyAbsent,
      isTrue,
    );
  });
  test('errors never echo backend data and distinguish required recovery', () {
    for (final (status, code, expected) in [
      (409, 'lab_access_keys_changed', '다시 선택'),
      (409, 'lab_access_last_key', '명시적으로 동의'),
      (409, 'lab_access_offroad', 'P·시동 꺼짐'),
      (503, 'lab_access_unavailable', '일부 변경'),
      (403, 'forbidden', '소유자'),
      (404, 'missing', '업데이트'),
    ]) {
      expect(
        () => LabKeySnapshot.decode(
          KovaHttpResponse(
            status,
            jsonEncode({
              'error': {'code': code, 'message': 'SECRET'},
            }),
          ),
        ),
        throwsA(
          isA<LabKeyException>().having(
            (e) => e.message,
            'safe message',
            allOf(contains(expected), isNot(contains('SECRET'))),
          ),
        ),
      );
    }
  });

  group('pinned owner session', () {
    late SettingsController settings;
    late CommaLink link;
    late FakeWifiGateway g;
    late LabKeyClient client;
    setUp(() async {
      settings = SettingsController(store: MemorySettingsStore());
      link = CommaLink(settings: settings, tokens: MemoryCommaTokenStore());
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
      await link.requestOwnerCode();
      await link.confirmOwnerCode(g.pairCode);
      g.labKeyManagementSupported = true;
      g.labKeyListing = listingFixture();
      g.labKeyRemoval = listingFixture(removal: true);
      client = LabKeyClient(link, supported: true);
    });
    tearDown(() async {
      link.dispose();
      settings.dispose();
      await g.close();
    });
    test('owner credential loss prevents any listing or removal', () async {
      final snapshot = await client.refresh();
      await link.forget();
      await expectLater(
        client.remove(snapshot, snapshot.keys.first, confirmLast: false),
        throwsA(isA<LabKeyException>()),
      );
      await expectLater(client.refresh(), throwsA(isA<LabKeyException>()));
      expect(g.labKeyRemoveBodies, isEmpty);
    });
    test('capability defaults off; unsupported client sends nothing', () async {
      g.labKeyManagementSupported = false;
      expect(
        (await LabAccessClient(
          link,
        ).run(LabAccessAction.status)).keyManagementSupported,
        isFalse,
      );
      await expectLater(
        LabKeyClient(link, supported: false).refresh(),
        throwsA(isA<LabKeyException>()),
      );
      expect(g.labKeyReads, 0);
    });
    test(
      'read then exact id/revision/confirmLast write only; no key content',
      () async {
        final snapshot = await client.refresh();
        expect(g.labKeyRemoveBodies, isEmpty);
        final result = await client.remove(
          snapshot,
          snapshot.keys.first,
          confirmLast: false,
        );
        expect(result.removed, 2);
        expect(g.labKeyRemoveBodies, [
          {'id': keyA, 'revision': revisionA, 'confirmLast': false},
        ]);
        expect(g.requests.last.authorization, 'Bearer ${g.issuedToken}');
      },
    );
    test(
      'last readable group needs explicit confirmation despite unreadable lines',
      () async {
        g.labKeyListing = listingFixture(last: true);
        g.labKeyRemoval = listingFixture(removal: true, empty: true);
        final snapshot = await client.refresh();
        await expectLater(
          client.remove(snapshot, snapshot.keys.single, confirmLast: false),
          throwsA(isA<LabKeyException>()),
        );
        expect(g.labKeyRemoveBodies, isEmpty);
        await client.remove(snapshot, snapshot.keys.single, confirmLast: true);
        expect(g.labKeyRemoveBodies.single['confirmLast'], isTrue);
      },
    );
    test('already absent is idempotent success', () async {
      g.labKeyRemoval = listingFixture(removal: true, absent: true);
      final snapshot = await client.refresh();
      expect(
        (await client.remove(
          snapshot,
          snapshot.keys.first,
          confirmLast: false,
        )).removed,
        0,
      );
    });
    test(
      'all uncertain/409 writes invalidate snapshot until explicit read',
      () async {
        for (final (code, error) in [
          (409, 'lab_access_keys_changed'),
          (409, 'lab_access_last_key'),
          (409, 'lab_access_offroad'),
          (503, 'lab_access_unavailable'),
        ]) {
          final snapshot = await client.refresh();
          g.labKeyCode = code;
          g.labKeyError = error;
          final before = g.labKeyRemoveBodies.length;
          await expectLater(
            client.remove(snapshot, snapshot.keys.first, confirmLast: false),
            throwsA(isA<LabKeyException>()),
          );
          await expectLater(
            client.remove(snapshot, snapshot.keys.first, confirmLast: false),
            throwsA(isA<LabKeyException>()),
          );
          expect(g.labKeyRemoveBodies.length, before + 1);
        }
      },
    );
    test(
      'retained selected id and wrong removal count cannot report success',
      () async {
        for (final response in [
          listingFixture()
            ..['changed'] = {'removed': 2, 'alreadyAbsent': false},
          listingFixture(removal: true)
            ..['changed'] = {'removed': 1, 'alreadyAbsent': false},
        ]) {
          final snapshot = await client.refresh();
          g.labKeyRemoval = response;
          await expectLater(
            client.remove(snapshot, snapshot.keys.first, confirmLast: false),
            throwsA(isA<LabKeyException>()),
          );
        }
      },
    );
    test('canChange false sends no writes', () async {
      g.labKeyListing = listingFixture(canChange: false);
      final snapshot = await client.refresh();
      await expectLater(
        client.remove(snapshot, snapshot.keys.first, confirmLast: false),
        throwsA(isA<LabKeyException>()),
      );
      expect(g.labKeyRemoveBodies, isEmpty);
    });
    test('closed session before confirmation blocks writes', () async {
      final snapshot = await client.refresh();
      link.session!.close();
      await expectLater(
        client.remove(snapshot, snapshot.keys.first, confirmLast: false),
        throwsA(isA<LabKeyException>()),
      );
      expect(g.labKeyRemoveBodies, isEmpty);
    });
    for (final removal in [false, true]) {
      test(
        'session change during ${removal ? 'remove' : 'read'} discards completion',
        () async {
          final snapshot = await client.refresh();
          g.labKeyDelay = const Duration(milliseconds: 150);
          final request = removal
              ? client.remove(snapshot, snapshot.keys.first, confirmLast: false)
              : client.refresh();
          final assertion = expectLater(
            request,
            throwsA(isA<LabKeyException>()),
          );
          await Future<void>.delayed(const Duration(milliseconds: 30));
          await settings.update(
            (value) => value.copyWith(
              registeredComma: RegisteredComma(
                pin: fixturePin(pinDeviceB),
                host: '127.0.0.3',
                port: 443,
              ),
            ),
          );
          await assertion;
        },
      );
    }
  });
}
