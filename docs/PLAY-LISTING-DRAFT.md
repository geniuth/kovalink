# Google Play 등록 문안 및 제출 전 확인

작성 기준: 2026-12-15, 소스 5973b64 (1.0.57+59). 설명 초안이며 실제 Console 제출이나 개인정보 선언 승인은 아님.

## 짧은 설명
KovaPilot 연결 기기의 주행 정보와 도로 화면을 확인하는 실험용 동반 앱

## 전체 설명
KovaLink는 KovaPilot을 사용하는 호환 comma 기기와 연결하여 주행 정보와 도로 장면을 휴대폰에서 확인하는 연구·개발용 동반 앱입니다.

주요 기능
- 속도, 기어, 주행 보조 상태, 방향지시등과 제공되는 길 안내 정보 표시
- 차선, 주행 경로와 주변 객체를 보여 주는 도로 시각화
- 연결 기기가 제공하는 도로 카메라 영상 보기
- 같은 Wi-Fi·핫스팟에서 기기 검색 및 주소로 연결
- 연결 기기가 지원하는 설정과 차량·모델 정보 확인
- 화면 테마와 표시 항목 설정 및 차량 모델 파일 가져오기
- 기기 연결 없이 체험할 수 있는 도심·고속도로 데모

실시간 기능에는 호환 기기, KovaPilot Gateway 및 연결 가능한 네트워크가 필요합니다. 표시되는 정보와 사용 가능한 기능은 기기와 Gateway 버전에 따라 달라집니다. 일부 관리 기능에는 소유자 등록이 필요합니다.

KovaLink는 실험용 소프트웨어입니다. 안전한 곳에 주차한 상태에서 조작하고, 주행 중에는 운전에 집중하세요. 앱의 표시 정보는 운전자의 판단과 안전 확인을 대신하지 않습니다.

## 개인정보 선언 작성용 기술 근거 — 제출용 최종 정책 아님

- 텔레메트리·영상: 연결한 Gateway에서 주행·차선·객체·도로명·길 안내를 수신. 실시간 RoadScene은 메모리 처리, WebRTC 영상은 RecvOnly. 조사 경로에서 원시 텔레메트리/영상 녹화·클라우드 업로드는 발견하지 못함. 도로명·길 안내 때문에 위치 관련 데이터 해당 여부는 별도 판단 필요.
  - `lib/src/services/gateway_controller.dart:236–265,300–347`
  - `lib/src/services/web_rtc_road_stream.dart:104–175,188–203`
- 영구 저장: `kovalink_settings.json`에 화면 설정·연결 기기 정보. 인증 토큰은 secure storage. `vehicle_support.json`에 차량·지원 기능·모델 정보·확인 시각·인증서 지문 캐시. 일수 기반 자동 삭제는 확인되지 않음. 등록 해제 시 인증 토큰 삭제와 차량 캐시 삭제를 혼동하지 말 것.
  - `lib/src/settings/app_settings.dart:218–248,369–396`
  - `lib/src/network/comma_registry.dart:102–136`
  - `lib/src/services/comma_link.dart:382–395`
  - `lib/src/services/vehicle_support_controller.dart:32–114`
- 파일: 시스템 문서 선택기로 `.kovamodel` 또는 인증서 파일을 선택. 모델은 앱 전용 폴더에 복사·로컬 사용하며 삭제 가능. 해당 모델 가져오기 흐름에서 네트워크 업로드는 발견하지 못함.
  - `lib/src/features/settings/vehicle_model_import.dart:15–79`
  - `lib/src/vehicle_pack/vehicle_model_library.dart:43–47,125–180`
- 네트워크: 일반 기기는 HTTPS/WSS, loopback 개발 연결은 HTTP/WS 허용. 사설 주소·mDNS·Tailscale 연결 지원. 선택적 VPN 등록은 외부 Tailscale 로그인 페이지를 열 수 있음.
  - `lib/src/network/kovapilot_endpoints.dart:24–93`
  - `lib/src/network/local_endpoint_policy.dart:61–119`
  - `lib/src/network/tailscale_vpn.dart:16–105`
- 운영 관리 기능: 설정 변경, Git 적용, 재시작, VPN, 실험실 접속 공개키 설치 API 존재. “차량을 변경하지 않는다”는 포괄적 설명은 부정확.
  - `lib/src/kova_params/kova_params_client.dart:407–463`
  - `lib/src/kovapilot_git/git_client.dart:380–385`
  - `lib/src/network/lab_access.dart:90–109`, `docs/LAB_ACCESS.md`
- 직접 의존성/lockfile 조사에서 Firebase Analytics/Crashlytics, Sentry, Mixpanel, Amplitude, AppsFlyer, AdMob은 발견하지 못함. 모든 네이티브/전이 의존성 무수집 인증은 아님.

## 빌드 권한 확인

checker-play-internal-1215 작업트리의 1.0.57+59 release 병합 Manifest에서 INTERNET, CHANGE_WIFI_MULTICAST_STATE, BLUETOOTH(maxSdkVersion=30), MODIFY_AUDIO_SETTINGS, 앱 자체 signature 권한 확인. CAMERA/RECORD_AUDIO/위치 권한은 해당 Manifest에 없음. usesCleartextTraffic=true이며 allowBackup/dataExtractionRules/fullBackupContent 명시 없음. OS 백업·복원 및 secure storage 잔존 범위를 별도 검증해야 함. 최초 실제 upload-key 서명 AAB에서 다시 확인할 것.

## 소유자 확인이 필요한 사실

1. 개인정보처리자 명칭·고객지원 이메일·정책 시행일.
2. 운영자가 Gateway/지원 요청/진단 로그·영상·IP 등을 별도 수집하는지, 수집한다면 목적·기간·삭제 요청 절차.
3. 선택적 Tailscale·실험실 접속의 실제 접근자, 접근 후 데이터 처리, 철회 절차.
4. 대상 연령·배포 국가 및 최종 정책 선언 승인.

위 사실을 확정한 뒤 공개 개인정보처리방침을 작성·게시하고 Console에 연결한다. 이 문서를 그대로 정책 URL로 제출하지 않는다. “수집 없음 / 공유 없음 / 모두 암호화 / 요청 시 전체 삭제”를 일괄 선택하지 않는다.

## 제출 이미지

`assets/store/README.md` 참고. 승인된 K 심벌, Play 아이콘 512×512, 피처 그래픽 1024×500, 실제 앱 데모 위젯 화면 1080×1920 4장 포함. 실기기 캡처나 iOS 검증으로 표현하지 않는다.
