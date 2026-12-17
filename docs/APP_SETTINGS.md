# App settings

설정 changes only what the app shows and how it behaves. There are no
vehicle controls (steering, acceleration, braking, engagement), no safety
parameters, no kovapilot developer switches (for example
`ENABLE_CANFD_LONGITUDINAL_STAGING`), and the app never writes vehicle
Params directly.

The 설정 screen keeps three parts that are never mixed (앱, kovapilot, 설치
안내). Since 12/17 21:50 (kovalink_mockup_1217, janpoo: the approved 시안 01
제대로 반영) there is no tab bar: 앱 is the summary, the other two and 더 많은
앱 설정 are detail screens with a back arrow, and a bottom bar (연결 · 로드뷰 ·
설정) stays at the bottom of every settings screen.

- 앱 (summary, 시안 01): 앱 설정, 내 콤마 (the connection state and 장치 연결
  관리), 콤마 설정 웹 열기 (opens the kovapilot part), 화면과 로드뷰 (밝기
  테마, 속도 단위, 화면 꺼짐 방지), then 더 많은 앱 설정 with the links 설치 안내 ·
  진단 · 앱 정보 (the app version in a sheet).
- 더 많은 앱 설정: 콤마 자동으로 찾기, 로드뷰 화면 (시점, 밝기), 로드뷰 표시 항목,
  정차 쇼룸, 데모, 화면에 표시할 차량, 진단, then the app version. The settings,
  keys and what they do are the same as before; only where they sit changed.
- kovapilot (콤마 설정 웹): the picked comma's settings web (kovaweb) inside the
  app, with kovaweb 다시 열기, 장치 연결 and Git·차량 정보 above it. kovapilot
  user settings stay on the device; see [PROTOCOL.md](PROTOCOL.md).
- 설치 안내: the install guide.

Back (the back arrow, the system back, the bottom bar's 설정) from a detail
screen is the summary; back from the summary, or 로드뷰, is the drive screen.
The summary's 장치 연결 관리 and the bottom bar's 연결 open 장치 연결. On iOS the edge
swipe goes back from the summary; on a detail screen it is off (it would skip
the summary), the back arrow is the way back there.

Colors, corner radii and text sizes are the shared kova design tokens
(`docs/design/kova_design_tokens.json`, the same bytes as kovaweb's
`kova_design_tokens.json`, pinned by `test/kova_design_tokens_test.dart`).
The driving HUD keeps its own colors.

## Items

| Group | Setting | Values (default) |
| --- | --- | --- |
| 주행 화면 | 시점 | 뒤 (chase) · 위 (topDown) · 운전석 (driver) |
| | 도로 테마 | 맑음 (clear) · 흐림 (overcast) |
| | 속도 단위 | km/h · mph |
| | 앱 테마 | 시스템 · 밝게 · 어둡게 (어둡게) |
| | 화면 밝기 | 40–100 % (100 %), dims the road view |
| | 설정 화면 자동 꺼짐 방지 | off; drive and showroom pages stay on by default |
| 표시 항목 | 차선 · 주변 차량 · 경로 · 배경 · HUD 수치 | on |
| 데모 | 데모 모드 | off; enable to try a simulated drive |
| | 데모 경로 | 도심 · 고속도로 (도심) |
| 연결 장치 주소 | Telemetry WebSocket / Camera signaling / kovapilot 설정 (HTTP) | `ws://comma.local:8082/v1/telemetry`, `http://comma.local:8082/v1/stream`, `http://comma.local:8082` |
| 차량 모델 | select / preview / delete / 파일 가져오기 | `khronos-toy-car` |
| | GLB 3D 모델 겹치기 (실험) | off |

Addresses are saved only if `LocalEndpointPolicy` accepts them (loopback,
`.local`, private IPv4, link-local / unique-local IPv6 literals). Public
hosts are refused with "KovaLink는 로컬·사설 네트워크 gateway에만
연결합니다." The connect screen starts from the saved addresses. The
kovapilot settings address (`settingsEndpoint`) is an origin only: a path,
query, fragment or user-info is refused.

- 화질 (`renderQuality`): 자동 (default; GPU where the device has it, falls
  back to software if the GPU view cannot start or averages over 70 ms per
  update for 90 updates) / 고품질 (always GPU when available) / 절약
  (software renderer).
- 도로 테마 (`sceneTheme`) also offers 노을, 밤 and 비.

## Storage

- `AppSettings` (`lib/src/settings/app_settings.dart`) is serialized as JSON
  (`schemaVersion: 1`) to `<application support>/kovalink_settings.json`
  (`path_provider`). Writes go to `…json.tmp` and are renamed.
- Reading is tolerant per field: an unknown or invalid value falls back to
  that field's default; stored addresses are re-checked against the
  local-only policy; invalid model ids are dropped.
- If storage fails, the app keeps working with in-memory settings and shows
  the problem in 설정.

## Packages

- `path_provider` (flutter.dev, BSD-3-Clause): app support directory.
- `file_picker` (MIT, incl. `android_file_picker` MIT): system document
  picker for `.kovamodel` import. The file size is checked before reading.
