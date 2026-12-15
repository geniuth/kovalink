import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kovalink/src/network/ssh_public_key.dart';

// Synthetic wire fixtures only: no generated keys, secrets or device access.
List<int> _string(List<int> bytes) => [
  (bytes.length >> 24) & 255,
  (bytes.length >> 16) & 255,
  (bytes.length >> 8) & 255,
  bytes.length & 255,
  ...bytes,
];
List<int> _text(String value) => _string(utf8.encode(value));
List<int> _ed({int size = 32}) => [
  ..._text('ssh-ed25519'),
  ..._string(List.generate(size, (i) => i)),
];
List<int> _modulus(int bits) {
  final length = (bits + 7) ~/ 8;
  final first = 1 << ((bits - 1) % 8);
  return [if (first >= 128) 0, first, ...List.filled(length - 2, 1), 3];
}

List<int> _rsa({int bits = 2048, List<int>? exponent, List<int>? modulus}) => [
  ..._text('ssh-rsa'),
  ..._string(exponent ?? [1, 0, 1]),
  ..._string(modulus ?? _modulus(bits)),
];
List<int> _ec(
  String curve,
  int width, {
  List<int>? point,
  String? innerCurve,
}) => [
  ..._text('ecdsa-sha2-$curve'),
  ..._text(innerCurve ?? curve),
  ..._string(point ?? [4, ...List.filled(width * 2, 1)]),
];
String _line(String type, List<int> blob, [String? comment]) =>
    '$type ${base64Encode(blob)}${comment == null ? '' : ' $comment'}';

void _reject(String input) {
  expect(
    () => SshPublicKey.parse(input),
    throwsA(
      isA<FormatException>()
          .having((e) => e.source, 'no echoed source', isNull)
          .having((e) => e.message, 'Korean message', matches(RegExp('[가-힣]')))
          .having(
            (e) => e.toString(),
            'no secret marker',
            isNot(contains('DO_NOT_ECHO')),
          ),
    ),
  );
}

void main() {
  test('ED25519 normalizes spacing, preserves comment and is idempotent', () {
    final line = _line('ssh-ed25519', _ed());
    final key = SshPublicKey.parse(
      '  ${line.replaceFirst(' ', '   ')}  내 키  laptop  \r\n',
    );
    expect(key.type, 'ssh-ed25519');
    expect(key.normalizedLine, '$line 내 키  laptop');
    expect(
      SshPublicKey.parse(key.normalizedLine).normalizedLine,
      key.normalizedLine,
    );
    for (final ending in ['', '\n', '\r\n']) {
      expect(SshPublicKey.parse('$line$ending').normalizedLine, line);
    }
  });

  test('fingerprint hashes wire bytes only and omits padding', () {
    final blob = _ed();
    final expected =
        'SHA256:${base64Encode(sha256.convert(blob).bytes).replaceAll('=', '')}';
    final key = SshPublicKey.parse(_line('ssh-ed25519', blob, 'one'));
    expect(key.fingerprint, expected);
    // Independent Python hashlib SHA256 oracle for bytes(range(32)) fixture.
    expect(
      key.fingerprint,
      'SHA256:ZkAslGjFiUHdGf/WUL8rQvkib4PTvQatUV0OUQSncCA',
    );
    expect(key.fingerprint, matches(RegExp(r'^SHA256:[A-Za-z0-9+/]{43}$')));
    expect(
      SshPublicKey.parse(_line('ssh-ed25519', blob, 'two')).fingerprint,
      key.fingerprint,
    );
  });

  test('RSA at and above minimum, including unsigned leading byte', () {
    for (final bits in [2048, 2049, 3072, 4096]) {
      final key = SshPublicKey.parse(_line('ssh-rsa', _rsa(bits: bits)));
      expect(key.type, 'ssh-rsa');
    }
    for (final bits in [1024, 2040, 2047]) {
      _reject(_line('ssh-rsa', _rsa(bits: bits)));
    }
  });

  test('RSA requires canonical positive nonzero odd exponent and modulus', () {
    for (final exponent in <List<int>>[
      [],
      [0],
      [1],
      [2],
      [0, 3],
      [128],
      [0, 0, 128],
      _modulus(2048),
      _modulus(3072),
    ]) {
      _reject(_line('ssh-rsa', _rsa(exponent: exponent)));
    }
    for (final modulus in <List<int>>[
      [],
      [0],
      [128],
      [0, 1],
      [0, 0, ..._modulus(2048)],
      [0, 128, ...List.filled(255, 0)],
    ]) {
      _reject(_line('ssh-rsa', _rsa(modulus: modulus)));
    }
  });

  test('all three NIST ECDSA shapes accepted', () {
    for (final curve in [
      ('nistp256', 32),
      ('nistp384', 48),
      ('nistp521', 66),
    ]) {
      final type = 'ecdsa-sha2-${curve.$1}';
      expect(
        SshPublicKey.parse(_line(type, _ec(curve.$1, curve.$2))).type,
        type,
      );
    }
  });

  test('ECDSA curve, point prefix, length and 521-bit width checked', () {
    const type = 'ecdsa-sha2-nistp256';
    _reject(_line(type, _ec('nistp256', 32, innerCurve: 'nistp384')));
    for (final point in <List<int>>[
      [],
      [4],
      [2, ...List.filled(64, 1)],
      [4, ...List.filled(63, 1)],
      [4, ...List.filled(65, 1)],
    ]) {
      _reject(_line(type, _ec('nistp256', 32, point: point)));
    }
    for (final index in [1, 67]) {
      final point = [4, ...List.filled(132, 1)];
      point[index] = 2;
      _reject(_line('ecdsa-sha2-nistp521', _ec('nistp521', 66, point: point)));
    }
  });

  test('no private PEM, certificates, DSA, options or unsupported key types', () {
    for (final type in [
      'ssh-dss',
      'sk-ssh-ed25519@openssh.com',
      'ssh-ed25519-cert-v01@openssh.com',
      'ecdsa-sha2-secp256k1',
    ]) {
      _reject(_line(type, [..._text(type), ..._string(List.filled(32, 1))]));
    }
    for (final input in [
      '',
      ' ',
      'DO_NOT_ECHO',
      '-----BEGIN OPENSSH PRIVATE KEY-----\nDO_NOT_ECHO\n-----END OPENSSH PRIVATE KEY-----',
      '-----BEGIN RSA PRIVATE KEY----- DO_NOT_ECHO',
      '-----BEGIN PUBLIC KEY----- DO_NOT_ECHO',
      'command="DO_NOT_ECHO" ${_line('ssh-ed25519', _ed())}',
      'restrict ${_line('ssh-ed25519', _ed())}',
      'ssh-ed25519',
    ]) {
      _reject(input);
    }
  });

  test('rejects controls and multiline injection in every field', () {
    final line = _line('ssh-ed25519', _ed());
    for (final character in [
      ...List.generate(32, String.fromCharCode),
      ...List.generate(33, (i) => String.fromCharCode(127 + i)),
      '\u00ad',
      '\u061c',
      '\u200b',
      '\u200e',
      '\u2028',
      '\u2029',
      '\u202e',
      '\u2066',
      '\ufeff',
      '\ud800',
    ]) {
      _reject('$line DO_NOT_ECHO${character}tail');
      _reject('$character$line');
      _reject(line.replaceFirst(' ', character));
    }
    for (final suffix in [
      '\r',
      '\n\n',
      '\r\n\r\n',
      '\n$line',
      '\r\n$line',
      '\n ',
    ]) {
      _reject('$line$suffix');
    }
  });

  test('strict canonical base64 including padding and unused pad bits', () {
    final blob = _rsa(bits: 3072); // A fixture needing padding.
    final encoded = base64Encode(blob);
    expect(encoded, endsWith('='));
    final alphabet =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    final padding = encoded.indexOf('=');
    final padBits =
        encoded.substring(0, padding - 1) +
        alphabet[alphabet.indexOf(encoded[padding - 1]) + 1] +
        encoded.substring(padding);
    for (final value in [
      encoded.replaceAll('=', ''),
      '$encoded=',
      padBits,
      '${encoded.substring(0, 8)}\n${encoded.substring(8)}',
      '%41${encoded.substring(1)}',
      '_${encoded.substring(1)}',
      '-${encoded.substring(1)}',
      'A',
      '====',
    ]) {
      _reject('ssh-rsa $value DO_NOT_ECHO');
    }
  });

  test('wire header mismatch, ED25519 length and trailing bytes rejected', () {
    _reject(_line('ssh-rsa', _ed()));
    _reject(_line('ssh-ed25519', _rsa()));
    for (final size in [0, 1, 31, 33, 64]) {
      _reject(_line('ssh-ed25519', _ed(size: size)));
    }
    for (final (type, blob) in [
      ('ssh-ed25519', _ed()),
      ('ssh-rsa', _rsa()),
      ('ecdsa-sha2-nistp256', _ec('nistp256', 32)),
    ]) {
      _reject(_line(type, [...blob, 0]));
      _reject(_line(type, [...blob, ..._string([])]));
      for (var end = 0; end < blob.length; end++) {
        _reject(_line(type, blob.sublist(0, end)));
      }
    }
  });

  test('declared uint32 lengths cannot overrun or allocate attacker sizes', () {
    for (final prefix in [
      [255, 255, 255, 255],
      [128, 0, 0, 0],
      [0, 0, 32, 0],
    ]) {
      _reject(_line('ssh-ed25519', prefix));
      _reject(_line('ssh-ed25519', [..._text('ssh-ed25519'), ...prefix, 1]));
    }
  });

  test('8192 byte bound includes UTF8 comment and terminal newline', () {
    final prefix = '${_line('ssh-ed25519', _ed())} ';
    final atLimit =
        prefix + List.filled(8192 - utf8.encode(prefix).length, 'a').join();
    expect(utf8.encode(atLimit), hasLength(8192));
    expect(SshPublicKey.parse(atLimit).normalizedLine, atLimit);
    _reject('${atLimit}a');
    _reject('$atLimit\n');
    final unicodeTooLong = prefix + List.filled(3000, '한').join();
    expect(unicodeTooLong.length, lessThan(8192));
    _reject(unicodeTooLong);
    _reject(List.filled(8193, 'a').join());
  });

  test(
    'bounded deterministic malformed blobs only raise safe FormatException',
    () {
      final random = Random(1215);
      for (var i = 0; i < 300; i++) {
        final blob = List.generate(
          random.nextInt(400),
          (_) => random.nextInt(256),
        );
        _reject(_line('ssh-ed25519', blob, 'DO_NOT_ECHO'));
      }
    },
  );
}
