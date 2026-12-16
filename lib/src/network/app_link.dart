// kova_kovaweb_1216_fix2 [인증 고침 A1] (D10 A, janpoo 12/16 18:46): this
// phone's read-only token for the VPN. kovaweb (logged in, 네트워크 > 앱 연결)
// makes a one-time code - 6 digits, 2 minutes, 5 tries - and shows it on that
// page only. Typed here on the comma's Wi-Fi it goes to the comma
// (`POST /v1/app-link/confirm`), which answers the token once, to this app
// only. The token reads the comma (over the VPN too) and changes nothing:
// every change is on kovaweb. It never leaves the token store.
import 'dart:convert';

import 'package:kovalink/src/network/gateway_session.dart';

sealed class AppLinkResult {
  const AppLinkResult();
}

/// The comma gave this read-only [token].
class AppLinkAccepted extends AppLinkResult {
  const AppLinkAccepted(this.token);
  final String token;
}

class AppLinkWrong extends AppLinkResult {
  const AppLinkWrong(this.remaining);
  final int? remaining;
}

class AppLinkFailed extends AppLinkResult {
  const AppLinkFailed(this.message);

  /// Korean, user-facing.
  final String message;
}

abstract final class AppLinkText {
  static const expired = '코드가 만료됐거나 이미 썼어요. kovaweb에서 새 코드를 만들어 주세요.';
  static const unavailable =
      '이 콤마는 지금 VPN 보기 연결을 줄 수 없어요. 콤마와 같은 Wi-Fi에서 kovaweb 코드를 넣어 주세요.';
  static const unsupported =
      '이 콤마의 kovapilot은 VPN 보기 연결을 지원하지 않아요. kovapilot을 업데이트해 주세요.';
  static const wifiOnly = '콤마와 같은 Wi-Fi에 연결한 뒤 코드를 넣어 주세요.';
  static const failed = '콤마에 연결하지 못했어요. 같은 Wi-Fi인지 확인하고 다시 해 주세요.';

  /// kovalink_review_fixes (L3): the phone's secure storage did not keep the
  /// token. The comma has used the code up, so a new one is needed.
  static const notSaved =
      '이 휴대폰에 연결 정보를 저장하지 못했어요. kovaweb에서 새 코드를 만들어 다시 넣어 주세요.';
}

class AppLinkClient {
  const AppLinkClient(
    this.session, {
    this.timeout = const Duration(seconds: 8),
  });

  final GatewaySession session;
  final Duration timeout;

  static final codePattern = RegExp(r'^[0-9]{6}$');
  static final _tokenPattern = RegExp(r'^[0-9a-f]{64}$');

  static Object? _json(String body) {
    try {
      return jsonDecode(body);
    } on FormatException {
      return null;
    }
  }

  Future<AppLinkResult> confirm(String code) async {
    if (!codePattern.hasMatch(code)) return const AppLinkWrong(null);
    try {
      final response = await session.transport.postJson(
        Uri.parse('${session.endpoints.origin}/v1/app-link/confirm'),
        jsonEncode({'code': code}),
        timeout,
      );
      final json = _json(response.body);
      if (response.statusCode == 200) {
        final token = json is Map ? json['token'] : null;
        final access = json is Map ? json['access'] : null;
        if (token is String &&
            _tokenPattern.hasMatch(token) &&
            access == 'read') {
          return AppLinkAccepted(token);
        }
        return const AppLinkFailed(AppLinkText.failed);
      }
      final error = json is Map ? json['error'] : null;
      final kind = error is Map ? error['code'] : null;
      if (response.statusCode == 403 && kind == 'app_link_code_invalid') {
        final remaining = error is Map ? error['remainingAttempts'] : null;
        return AppLinkWrong(remaining is int ? remaining : null);
      }
      return AppLinkFailed(switch (response.statusCode) {
        410 => AppLinkText.expired,
        404 when kind == 'app_link_unavailable' => AppLinkText.unavailable,
        // a kovapilot without this route: refused as an unknown change, or not found
        403 when kind == 'link_read_only' => AppLinkText.unsupported,
        404 || 405 => AppLinkText.unsupported,
        _ => AppLinkText.failed,
      });
    } on Exception {
      return const AppLinkFailed(AppLinkText.failed);
    }
  }
}
