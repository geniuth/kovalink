import 'dart:convert';
import 'package:kovalink/src/network/ssh_public_key.dart';

import 'package:kovalink/src/kova_params/kova_params_client.dart';
import 'package:kovalink/src/network/tailscale_vpn.dart';
import 'package:kovalink/src/services/comma_link.dart';

enum LabAccessAction { status, add, addCustom }

class LabAccessStatus {
  const LabAccessStatus({
    required this.state,
    required this.sshEnabled,
    required this.willEnable,
    required this.canChange,
    required this.hostname,
    this.customKeysSupported = false,
    this.keyManagementSupported = false,
    this.fingerprint,
  });
  final bool customKeysSupported;
  final bool keyManagementSupported;
  final String? fingerprint;
  final String state;
  bool get installed => state == 'installed';
  final bool sshEnabled;
  final bool willEnable;
  final bool canChange;
  final String? hostname;
  static final _hostname = RegExp(
    r'^[a-zA-Z0-9](?:[a-zA-Z0-9.-]{0,251}[a-zA-Z0-9])?$',
  );

  static LabAccessStatus decode(
    KovaHttpResponse response,
    LabAccessAction action,
  ) {
    if (response.statusCode != 200) {
      if (response.statusCode == 409 && action == LabAccessAction.addCustom) {
        String? code;
        try {
          final body = jsonDecode(response.body);
          if (body is Map && body['error'] is Map) {
            final value = (body['error'] as Map)['code'];
            if (value is String) code = value;
          }
        } on FormatException {
          /* Do not display raw server content. */
        }
        if (code == 'lab_access_key_conflict') {
          throw const LabAccessException(
            '같은 공개키에 기존 접속 제한이 설정돼 있어요. 제한을 바꾸지 않고 추가하려면 기존 키 설정을 확인해 주세요.',
          );
        }
      }
      throw LabAccessException(switch (response.statusCode) {
        400 => '공개키 형식이 올바르지 않아요. 공개키 한 줄을 확인해 주세요.',
        401 || 403 => '이 장치의 소유자 연결을 확인해 주세요.',
        404 => '이 콤마는 실험실 키 기능을 지원하지 않아요. kovapilot을 업데이트해 주세요.',
        409 => 'P·시동 꺼짐 상태에서만 키를 추가해 주세요.',
        503 =>
          action == LabAccessAction.addCustom
              ? '키 저장 또는 SSH 활성화 결과를 확인하지 못했어요. 키는 이미 저장됐을 수 있어요. 연결과 차량 상태를 확인한 뒤 같은 공개키로 다시 시도해 주세요.'
              : '콤마의 실험실 키 서비스가 아직 준비되지 않았어요.',
        _ => '키 추가 결과를 확인할 수 없어요. 상태를 다시 확인해 주세요.',
      });
    }
    try {
      final value = jsonDecode(response.body);
      if (value is! Map<String, dynamic>) throw const FormatException();
      final key = value['key'];
      final ssh = value['ssh'];
      final host = value['hostname'];
      if (key is! Map<String, dynamic> ||
          ssh is! Map<String, dynamic> ||
          !const {'installed', 'missing', 'outdated'}.contains(key['state']) ||
          ssh['enabled'] is! bool ||
          ssh['willEnable'] is! bool ||
          ssh['user'] != 'comma' ||
          value['canChange'] is! bool ||
          !value.containsKey('hostname') ||
          (host != null && (host is! String || !_hostname.hasMatch(host)))) {
        throw const FormatException();
      }
      if (action != LabAccessAction.status) {
        final changed = value['changed'];
        if (changed is! Map<String, dynamic> ||
            changed['added'] is! bool ||
            changed['replaced'] is! int ||
            (changed['replaced'] as int) < 0 ||
            (action == LabAccessAction.addCustom && changed['replaced'] != 0) ||
            changed['sshEnabled'] is! bool) {
          throw const FormatException();
        }
      }
      final result = LabAccessStatus(
        state: key['state'] as String,
        customKeysSupported: value['customKeysSupported'] == true,
        keyManagementSupported: value['keyManagementSupported'] == true,
        fingerprint: key['fingerprint'] is String
            ? key['fingerprint'] as String
            : null,
        sshEnabled: ssh['enabled'] as bool,
        willEnable: ssh['willEnable'] as bool,
        canChange: value['canChange'] as bool,
        hostname: host as String?,
      );
      if (action != LabAccessAction.status &&
          (!result.installed || !result.sshEnabled)) {
        throw const LabAccessException('키 저장 결과가 요청과 달라요. 상태를 다시 확인해 주세요.');
      }
      return result;
    } on FormatException {
      throw const LabAccessException('콤마의 실험실 키 응답 형식이 올바르지 않아요.');
    }
  }
}

class LabAccessClient {
  const LabAccessClient(this.link);
  final CommaLink link;
  bool get canManage => TailscaleVpnClient(link).canManage;

  Future<LabAccessStatus> run(
    LabAccessAction action, {
    SshPublicKey? publicKey,
  }) async {
    if ((action == LabAccessAction.addCustom) != (publicKey != null)) {
      throw const LabAccessException('직접 추가할 공개키를 확인해 주세요.');
    }
    final session = link.session;
    final pin = link.registered?.pin;
    if (!canManage || session == null || pin == null) {
      throw const LabAccessException('같은 Wi-Fi에서 소유자 연결을 먼저 확인해 주세요.');
    }
    final base = session.endpoints.origin;
    const timeout = Duration(seconds: 8);
    late KovaHttpResponse response;
    try {
      response = action == LabAccessAction.status
          ? await session.transport.get(
              Uri.parse('$base/v1/lab-access'),
              timeout,
            )
          : await session.transport.postJson(
              Uri.parse(
                '$base/v1/lab-access/${action == LabAccessAction.addCustom ? 'keys' : 'install'}',
              ),
              publicKey == null
                  ? ''
                  : jsonEncode({'publicKey': publicKey.normalizedLine}),
              timeout,
            );
    } on Exception {
      if (!identical(link.session, session) ||
          session.isClosed ||
          link.registered?.pin != pin ||
          !canManage) {
        throw const LabAccessException('연결된 콤마가 바뀌었어요. 창을 닫고 다시 열어 주세요.');
      }
      rethrow;
    }
    if (!identical(link.session, session) ||
        session.isClosed ||
        link.registered?.pin != pin ||
        !canManage) {
      throw const LabAccessException('연결된 콤마가 바뀌었어요. 창을 닫고 다시 열어 주세요.');
    }
    final result = LabAccessStatus.decode(response, action);
    if (publicKey != null && result.fingerprint != publicKey.fingerprint) {
      throw const LabAccessException('등록된 키 지문이 요청과 달라요. 등록 결과를 확인해 주세요.');
    }
    return result;
  }
}

class LabAccessException implements Exception {
  const LabAccessException(this.message);
  final String message;
}
