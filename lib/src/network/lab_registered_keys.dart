import 'dart:convert';

import 'package:kovalink/src/kova_params/kova_params_client.dart';
import 'package:kovalink/src/network/lab_access.dart';
import 'package:kovalink/src/network/gateway_session.dart';
import 'package:kovalink/src/network/gateway_pin.dart';
import 'package:kovalink/src/services/comma_link.dart';

final _digest = RegExp(r'^[0-9a-f]{64}$');
final _fingerprint = RegExp(r'^SHA256:[A-Za-z0-9+/]{43}$');

class RegisteredLabKey {
  const RegisteredLabKey({
    required this.id,
    required this.fingerprint,
    required this.type,
    required this.comment,
    required this.restricted,
    required this.occurrences,
  });
  final String id;
  final String fingerprint;
  final String type;
  final String? comment;
  final bool restricted;
  final int occurrences;
}

class LabKeySnapshot {
  const LabKeySnapshot({
    required this.revision,
    required this.keys,
    required this.unreadableLines,
    required this.canChange,
    required this.sshEnabled,
    this.removed,
    this.alreadyAbsent,
  });
  final String revision;
  final List<RegisteredLabKey> keys;
  final int unreadableLines;
  final bool canChange;
  final bool sshEnabled;
  final int? removed;
  final bool? alreadyAbsent;

  static LabKeySnapshot decode(
    KovaHttpResponse response, {
    bool removal = false,
  }) {
    if (response.statusCode != 200) {
      String? code;
      try {
        final body = jsonDecode(response.body);
        if (body is Map &&
            body['error'] is Map &&
            body['error']['code'] is String) {
          code = body['error']['code'] as String;
        }
      } on FormatException {
        /* Never display raw responses. */
      }
      throw LabKeyException(switch ((response.statusCode, code)) {
        (409, 'lab_access_keys_changed') =>
          '등록 키가 바뀌었어요. 목록을 새로 확인한 뒤 다시 선택하고 확인해 주세요.',
        (409, 'lab_access_last_key') =>
          '마지막 읽을 수 있는 키예요. 목록을 새로 확인한 뒤 마지막 키 삭제에 명시적으로 동의해 주세요.',
        (409, 'lab_access_offroad') =>
          '지금은 삭제할 수 없어요. P·시동 꺼짐 상태에서 목록을 새로 확인해 주세요.',
        (401 || 403, _) => '이 장치의 소유자 연결을 확인해 주세요.',
        (404, _) => '이 콤마는 등록 키 관리를 지원하지 않아요. kovapilot을 업데이트해 주세요.',
        (503, _) =>
          '삭제 결과가 불확실해요. 일부 변경이 저장됐을 수 있어요. 재시도 전에 반드시 목록을 새로 확인해 주세요.',
        _ => '삭제 결과 또는 목록을 확인하지 못했어요. 목록을 새로 확인해 주세요.',
      });
    }
    try {
      final body = jsonDecode(response.body);
      if (body is! Map<String, dynamic> ||
          body['keyManagementSupported'] != true ||
          body['revision'] is! String ||
          !_digest.hasMatch(body['revision'] as String) ||
          body['keys'] is! List ||
          body['unreadableLines'] is! int ||
          (body['unreadableLines'] as int) < 0 ||
          body['canChange'] is! bool ||
          body['ssh'] is! Map ||
          body['ssh']['enabled'] is! bool ||
          body['ssh']['user'] != 'comma') {
        throw const FormatException();
      }
      final keys = <RegisteredLabKey>[];
      final ids = <String>{};
      for (final key in body['keys'] as List) {
        if (key is! Map ||
            key['id'] is! String ||
            !_digest.hasMatch(key['id'] as String) ||
            !ids.add(key['id'] as String) ||
            key['fingerprint'] is! String ||
            !_fingerprint.hasMatch(key['fingerprint'] as String) ||
            key['type'] is! String ||
            !RegExp(
              r'^[A-Za-z0-9][A-Za-z0-9@._+-]*$',
            ).hasMatch(key['type'] as String) ||
            !key.containsKey('comment') ||
            (key['comment'] != null && key['comment'] is! String) ||
            key['restricted'] is! bool ||
            key['occurrences'] is! int ||
            (key['occurrences'] as int) < 1) {
          throw const FormatException();
        }
        keys.add(
          RegisteredLabKey(
            id: key['id'] as String,
            fingerprint: key['fingerprint'] as String,
            type: key['type'] as String,
            comment: key['comment'] as String?,
            restricted: key['restricted'] as bool,
            occurrences: key['occurrences'] as int,
          ),
        );
      }
      int? removed;
      bool? absent;
      if (removal) {
        final changed = body['changed'];
        if (changed is! Map ||
            changed['removed'] is! int ||
            (changed['removed'] as int) < 0 ||
            changed['alreadyAbsent'] is! bool) {
          throw const FormatException();
        }
        removed = changed['removed'] as int;
        absent = changed['alreadyAbsent'] as bool;
        if (absent != (removed == 0)) throw const FormatException();
      }
      return LabKeySnapshot(
        revision: body['revision'] as String,
        keys: List.unmodifiable(keys),
        unreadableLines: body['unreadableLines'] as int,
        canChange: body['canChange'] as bool,
        sshEnabled: body['ssh']['enabled'] as bool,
        removed: removed,
        alreadyAbsent: absent,
      );
    } on FormatException {
      throw const LabKeyException('등록 키 응답 형식이 올바르지 않아요. 목록을 새로 확인해 주세요.');
    }
  }
}

class LabKeyException implements Exception {
  const LabKeyException(this.message);
  final String message;
}

/// Bound to the owner session that opened the manager, including confirmations.
class LabKeyClient {
  LabKeyClient(this.link, {required this.supported})
    : _session = link.session,
      _pin = link.registered?.pin;
  final CommaLink link;
  final bool supported;
  final GatewayPin? _pin;
  final GatewaySession? _session;
  bool _invalidated = false;
  LabKeySnapshot? _snapshot;
  bool get current {
    if (_invalidated ||
        _session == null ||
        _session.isClosed ||
        !identical(link.session, _session) ||
        link.registered?.pin != _pin ||
        !LabAccessClient(link).canManage) {
      _invalidated = true;
      return false;
    }
    return true;
  }

  void _guard() {
    if (!current) {
      throw const LabKeyException('연결된 콤마가 바뀌었어요. 창을 닫고 다시 열어 주세요.');
    }
    if (!supported) throw const LabKeyException('이 콤마는 등록 키 관리를 지원하지 않아요.');
  }

  Future<LabKeySnapshot> refresh() async {
    _guard();
    _snapshot = null;
    try {
      final response = await _session!.transport.get(
        Uri.parse('${_session.endpoints.origin}/v1/lab-access/keys'),
        const Duration(seconds: 8),
      );
      _guard();
      return _snapshot = LabKeySnapshot.decode(response);
    } catch (_) {
      _guard();
      rethrow;
    }
  }

  Future<LabKeySnapshot> remove(
    LabKeySnapshot snapshot,
    RegisteredLabKey key, {
    required bool confirmLast,
  }) async {
    _guard();
    if (!identical(_snapshot, snapshot) ||
        !snapshot.canChange ||
        !snapshot.keys.contains(key) ||
        (snapshot.keys.length == 1 && !confirmLast)) {
      throw const LabKeyException('목록을 새로 확인하고 삭제할 키를 다시 확인해 주세요.');
    }
    // Invalidate before sending: an uncertain write can never be silently retried.
    _snapshot = null;
    try {
      final response = await _session!.transport.postJson(
        Uri.parse('${_session.endpoints.origin}/v1/lab-access/keys/remove'),
        jsonEncode({
          'id': key.id,
          'revision': snapshot.revision,
          'confirmLast': confirmLast,
        }),
        const Duration(seconds: 8),
      );
      _guard();
      final result = LabKeySnapshot.decode(response, removal: true);
      if (result.keys.any((entry) => entry.id == key.id) ||
          (result.alreadyAbsent != true && result.removed != key.occurrences)) {
        throw const LabKeyException('삭제 결과가 선택한 키와 달라요. 목록을 새로 확인해 주세요.');
      }
      return _snapshot = result;
    } catch (_) {
      _guard();
      rethrow;
    }
  }
}
