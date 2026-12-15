import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/app/kovalink_app.dart';
import 'package:kovalink/src/features/connect/lab_access_dialog.dart';
import 'package:kovalink/src/features/connect/registered_lab_keys_dialog.dart';
import 'package:kovalink/src/network/comma_registry.dart';
import 'package:kovalink/src/network/device_discovery.dart';
import 'package:kovalink/src/services/comma_link.dart';
import 'package:kovalink/src/settings/app_settings.dart';
import 'support/fake_wifi_gateway.dart';
import 'support/lab_key_fixtures.dart';

void main() {
  late SettingsController settings;
  late CommaLink link;
  late FakeWifiGateway g;
  setUp(() {
    HttpOverrides.global = null;
    settings = SettingsController(store: MemorySettingsStore());
    link = CommaLink(settings: settings, tokens: MemoryCommaTokenStore());
  });
  tearDown(() async {
    link.dispose();
    settings.dispose();
    await g.close();
  });
  void labTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      try {
        await body(tester);
      } finally {
        await tester.pumpWidget(const SizedBox());
        link.session?.close();
        await tester.pump();
      }
    });
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(done(), isTrue);
  }

  Future<void> start(
    WidgetTester tester, {
    bool last = false,
    bool canChange = true,
    double scale = 1,
    bool supported = true,
    bool parent = false,
  }) async {
    await tester.runAsync(() async {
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
    });
    g.labKeyManagementSupported = supported;
    g.labKeyListing = listingFixture(last: last, canChange: canChange);
    g.labKeyRemoval = listingFixture(removal: true, empty: last);
    await tester.pumpWidget(
      MaterialApp(
        theme: KovaLinkApp.theme(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => parent
                    ? LabAccessDialog(link: link)
                    : RegisteredLabKeysDialog(link: link, supported: supported),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await until(
      tester,
      () => find.text(parent ? '실험실 키 없음' : '동일한 줄 수: 2').evaluate().isNotEmpty,
    );
  }

  Future<void> select(WidgetTester tester) async {
    final button = find.byKey(ValueKey('lab-key-remove-$keyA'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('lab-key-confirm-remove')));
    await until(
      tester,
      () =>
          find.byKey(const ValueKey('lab-keys-message')).evaluate().isNotEmpty,
    );
  }

  labTest(
    'read-only listing includes metadata; cancel never writes; exact group confirmation',
    (tester) async {
      await start(tester);
      expect(g.labKeyRemoveBodies, isEmpty);
      expect(find.text('접속 제한 옵션 있음'), findsNWidgets(2));
      expect(find.textContaining('Review fixture'), findsNWidgets(2));
      await select(tester);
      expect(find.text('선택한 등록 키 삭제'), findsOneWidget);
      expect(find.textContaining('삭제할 줄 수: 2'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('lab-key-confirm-fingerprint')),
        findsOneWidget,
      );
      expect(find.textContaining('기존 연결이 유지돼도'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(g.labKeyRemoveBodies, isEmpty);
      await select(tester);
      await confirm(tester);
      expect(g.labKeyRemoveBodies.single, {
        'id': keyA,
        'revision': revisionA,
        'confirmLast': false,
      });
      expect(find.textContaining('2줄을 삭제'), findsOneWidget);
    },
  );
  labTest(
    'last readable key has explicit risk acknowledgement and unreadable caveat',
    (tester) async {
      await start(tester, last: true);
      await select(tester);
      expect(find.text('마지막 읽을 수 있는 키 삭제'), findsOneWidget);
      expect(find.textContaining('새 SSH 접속이 막힐'), findsOneWidget);
      expect(find.textContaining('모든 접속 권한이 사라진다고'), findsNWidgets(2));
      await confirm(tester);
      expect(g.labKeyRemoveBodies.single['confirmLast'], isTrue);
      expect(find.text('읽을 수 있는 등록 키가 없어요.'), findsOneWidget);
      expect(find.textContaining('모든 접속 권한이 사라진다고'), findsOneWidget);
      expect(find.text('SSH 켜짐'), findsOneWidget);
    },
  );
  labTest('offroad false disables selection, still permits listing', (
    tester,
  ) async {
    await start(tester, canChange: false);
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(ValueKey('lab-key-remove-$keyA')))
          .onPressed,
      isNull,
    );
    expect(g.labKeyReads, 1);
    expect(g.labKeyRemoveBodies, isEmpty);
  });
  for (final (status, code) in [
    (409, 'lab_access_keys_changed'),
    (409, 'lab_access_last_key'),
    (409, 'lab_access_offroad'),
    (503, 'lab_access_unavailable'),
  ]) {
    labTest(
      '$code forces refresh and new confirmation; never silently retries',
      (tester) async {
        await start(tester);
        g.labKeyCode = status;
        g.labKeyError = code;
        await select(tester);
        await confirm(tester);
        expect(find.byKey(ValueKey('lab-key-remove-$keyA')), findsNothing);
        await tester.pump(const Duration(seconds: 9));
        expect(g.labKeyRemoveBodies.length, 1);
        expect(g.labKeyReads, 1);
        await tester.tap(find.byKey(const ValueKey('lab-keys-refresh')));
        await until(
          tester,
          () => find.text('동일한 줄 수: 2').evaluate().isNotEmpty,
        );
        expect(g.labKeyRemoveBodies.length, 1);
        g.labKeyCode = 200;
        await select(tester);
        expect(g.labKeyRemoveBodies.length, 1);
        await confirm(tester);
        expect(g.labKeyRemoveBodies.length, 2);
      },
    );
  }
  labTest('changed device while confirmation open prevents write', (
    tester,
  ) async {
    await start(tester);
    await select(tester);
    await tester.runAsync(
      () => settings.update(
        (value) => value.copyWith(
          registeredComma: RegisteredComma(
            pin: fixturePin(pinDeviceB),
            host: '127.0.0.3',
            port: 443,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('lab-key-confirm-remove')));
    await tester.pumpAndSettle();
    expect(g.labKeyRemoveBodies, isEmpty);
    expect(find.textContaining('콤마가 바뀌었어요'), findsOneWidget);
  });
  labTest('parent separate capability gate keeps preset add unchanged', (
    tester,
  ) async {
    await start(tester, supported: false, parent: true);
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(const ValueKey('lab-access-manage-keys')),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('lab-access-add')))
          .onPressed,
      isNotNull,
    );
    expect(g.labKeyReads, 0);
  });
  labTest(
    'parent opens separate manager; closing refreshes bundled status only',
    (tester) async {
      await start(tester, parent: true);
      await tester.tap(find.byKey(const ValueKey('lab-access-manage-keys')));
      await until(tester, () => find.text('동일한 줄 수: 2').evaluate().isNotEmpty);
      await tester.tap(find.text('닫기').last);
      await until(
        tester,
        () => g.labReads == 2 && find.text('실험실 키 없음').evaluate().isNotEmpty,
      );
      expect(g.labWrites, isEmpty);
      expect(g.labKeyRemoveBodies, isEmpty);
    },
  );
  for (final size in [const Size(320, 568), const Size(800, 400)]) {
    labTest('listing and last-key confirmation fit $size text2x', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await start(tester, last: true, scale: 2);
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('lab-keys-refresh')).hitTestable(),
        findsOneWidget,
      );
      await select(tester);
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('lab-key-confirm-remove')).hitTestable(),
        findsOneWidget,
      );
      await confirm(tester);
      expect(tester.takeException(), isNull);
    });
  }
}
