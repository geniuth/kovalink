import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// A bounded, structurally validated OpenSSH public key (never a private key).
/// Parsing does not prove ownership or authenticate the key. Callers must use
/// [normalizedLine] as data, never interpolate it into a shell command.
class SshPublicKey {
  const SshPublicKey._(this.type, this.normalizedLine, this.fingerprint);

  final String type;

  /// Canonical base64, single field separators, no newline. Optional comment
  /// preserved except for surrounding ASCII spaces.
  final String normalizedLine;

  /// OpenSSH SHA256 fingerprint without base64 padding.
  final String fingerprint;

  /// Supports ED25519, RSA >=2048 bits, and NIST ECDSA public keys.
  /// Only ASCII spaces separate fields. One terminal LF or CRLF is accepted;
  /// other control characters and embedded line breaks are rejected.
  /// Complete input including comment/newline is at most 8192 UTF-8 bytes.
  /// All failures are Korean [FormatException]s without input/source.
  static SshPublicKey parse(String input) {
    if (input.length > 8192 || utf8.encode(input).length > 8192) {
      throw const FormatException('SSH 공개키는 8192바이트 이내로 입력해 주세요.');
    }
    var line = input;
    if (line.endsWith('\r\n')) {
      line = line.substring(0, line.length - 2);
    } else if (line.endsWith('\n')) {
      line = line.substring(0, line.length - 1);
    }
    // Controls, Unicode line separators, bidi/format controls and malformed
    // UTF-16 could make the displayed and wire contents disagree.
    for (final rune in line.runes) {
      if (rune < 0x20 ||
          (rune >= 0x7f && rune <= 0x9f) ||
          rune == 0xad ||
          rune == 0x61c ||
          (rune >= 0x200b && rune <= 0x200f) ||
          (rune >= 0x2028 && rune <= 0x202e) ||
          (rune >= 0x2060 && rune <= 0x206f) ||
          rune == 0xfeff ||
          (rune >= 0xd800 && rune <= 0xdfff)) {
        throw const FormatException('SSH 공개키 한 줄만 입력해 주세요. 제어 문자는 사용할 수 없습니다.');
      }
    }
    line = line.replaceAll(RegExp(r'^ +| +$'), '');
    final fields = RegExp(
      r'^(\S+) +([A-Za-z0-9+/]+={0,2})(?: +(.*))?$',
    ).firstMatch(line);
    if (fields == null) _invalid();
    final type = fields.group(1)!;
    const curves = {
      'ecdsa-sha2-nistp256': ('nistp256', 32),
      'ecdsa-sha2-nistp384': ('nistp384', 48),
      'ecdsa-sha2-nistp521': ('nistp521', 66),
    };
    if (type != 'ssh-ed25519' &&
        type != 'ssh-rsa' &&
        !curves.containsKey(type)) {
      throw const FormatException('지원하는 SSH 공개키는 ED25519, RSA, NIST ECDSA입니다.');
    }
    final encoded = fields.group(2)!;
    late final Uint8List blob;
    try {
      blob = base64Decode(encoded);
    } on FormatException {
      _invalid();
    }
    // Dart also accepts omitted padding and nonzero unused bits. Round trip
    // enforces the one canonical OpenSSH base64 representation.
    if (base64Encode(blob) != encoded) _invalid();
    final wire = _SshWire(blob);
    if (!_sameBytes(wire.string(), ascii.encode(type))) _invalid();
    if (type == 'ssh-ed25519') {
      if (wire.string().length != 32) _invalid();
    } else if (type == 'ssh-rsa') {
      final exponent = wire.positiveMpint();
      final modulus = wire.positiveMpint();
      if ((exponent.last & 1) == 0 ||
          (exponent.length == 1 && exponent.single < 3) ||
          (modulus.last & 1) == 0) {
        _invalid();
      }
      final bits = (modulus.length - 1) * 8 + modulus.first.bitLength;
      if (bits < 2048) {
        throw const FormatException('RSA 공개키는 2048비트 이상이어야 합니다.');
      }
      if (exponent.length > modulus.length ||
          (exponent.length == modulus.length &&
              _compareBytes(exponent, modulus) >= 0)) {
        _invalid();
      }
    } else {
      final curve = curves[type]!;
      if (!_sameBytes(wire.string(), ascii.encode(curve.$1))) _invalid();
      final point = wire.string();
      // OpenSSH uses SEC1 uncompressed X/Y pairs. Check wire shape, not
      // mathematical curve membership (the SSH server performs that check).
      if (point.length != 1 + 2 * curve.$2 || point.first != 4) _invalid();
      if (curve.$1 == 'nistp521' && (point[1] > 1 || point[67] > 1)) {
        _invalid();
      }
    }
    if (!wire.atEnd) _invalid();
    final comment = fields.group(3);
    final normalized =
        '$type $encoded'
        '${comment == null || comment.isEmpty ? '' : ' $comment'}';
    final digest = base64Encode(sha256.convert(blob).bytes).replaceAll('=', '');
    return SshPublicKey._(type, normalized, 'SHA256:$digest');
  }
}

Never _invalid() =>
    throw const FormatException('올바른 OpenSSH 공개키 한 줄을 입력해 주세요.');

bool _sameBytes(List<int> a, List<int> b) =>
    a.length == b.length && _compareBytes(a, b) == 0;

int _compareBytes(List<int> a, List<int> b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return a[i].compareTo(b[i]);
  }
  return 0;
}

class _SshWire {
  _SshWire(this.bytes);

  final Uint8List bytes;
  int offset = 0;
  bool get atEnd => offset == bytes.length;

  Uint8List string() {
    if (bytes.length - offset < 4) _invalid();
    final size = ByteData.sublistView(bytes, offset, offset + 4).getUint32(0);
    offset += 4;
    if (size > bytes.length - offset) _invalid();
    final result = Uint8List.sublistView(bytes, offset, offset + size);
    offset += size;
    return result;
  }

  /// Canonical positive SSH mpint returned without sign padding.
  Uint8List positiveMpint() {
    final value = string();
    if (value.isEmpty || (value.first & 0x80) != 0) _invalid();
    if (value.first != 0) return value;
    if (value.length < 2 || (value[1] & 0x80) == 0) _invalid();
    return Uint8List.sublistView(value, 1);
  }
}
