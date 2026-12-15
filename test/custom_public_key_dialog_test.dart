import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/features/connect/custom_public_key_dialog.dart';
import 'package:kovalink/src/network/ssh_public_key.dart';

String fixtureKey() {
  final kind = utf8.encode('ssh-ed25519');
  return 'ssh-ed25519 ${base64Encode([0, 0, 0, kind.length, ...kind, 0, 0, 0, 32, ...List.generate(32, (i) => i + 1)])} test';
}

void main() {
  Future<void> open(
    WidgetTester tester, {
    bool Function()? current,
    void Function(SshPublicKey?)? result,
    double scale = 1,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final key = await showDialog<SshPublicKey>(
                  context: context,
                  builder: (_) =>
                      CustomPublicKeyDialog(isCurrent: current ?? () => true),
                );
                result?.call(key);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'valid input previews fingerprint; explicit confirm returns only public key',
    (tester) async {
      SshPublicKey? result;
      await open(tester, result: (k) => result = k);
      await tester.enterText(
        find.byKey(const ValueKey('lab-custom-input')),
        fixtureKey(),
      );
      await tester.tap(find.text('지문 확인'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(find.textContaining('sudo'), findsOneWidget);
      expect(
        find.text(SshPublicKey.parse(fixtureKey()).fingerprint),
        findsOneWidget,
      );
      await tester.tap(find.text('추가하고 SSH 켜기'));
      await tester.pumpAndSettle();
      expect(result?.normalizedLine, fixtureKey());
    },
  );
  testWidgets('private input cannot advance and error does not echo secret', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(
      find.byKey(const ValueKey('lab-custom-input')),
      '-----BEGIN OPENSSH PRIVATE KEY-----\nsecret',
    );
    await tester.tap(find.text('지문 확인'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lab-custom-fingerprint')), findsNothing);
    expect(find.text('추가하고 SSH 켜기'), findsNothing);
  });
  testWidgets('cancel writes nothing and reopening clears text', (
    tester,
  ) async {
    SshPublicKey? result;
    await open(tester, result: (k) => result = k);
    await tester.enterText(find.byType(TextField), fixtureKey());
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
  });
  testWidgets('session change after preview blocks confirmation', (
    tester,
  ) async {
    var current = true;
    SshPublicKey? result;
    await open(tester, current: () => current, result: (k) => result = k);
    await tester.enterText(find.byType(TextField), fixtureKey());
    await tester.tap(find.text('지문 확인'));
    await tester.pumpAndSettle();
    current = false;
    await tester.tap(find.text('추가하고 SSH 켜기'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.textContaining('연결된 콤마가 바뀌었어요'), findsOneWidget);
  });
  for (final size in [const Size(320, 568), const Size(800, 400)]) {
    testWidgets('input and confirmation fit $size at 2x text', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await open(tester, scale: 2);
      await tester.enterText(find.byType(TextField), fixtureKey());
      expect(find.text('지문 확인').hitTestable(), findsOneWidget);
      await tester.tap(find.text('지문 확인'));
      await tester.pumpAndSettle();
      expect(find.text('추가하고 SSH 켜기').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
