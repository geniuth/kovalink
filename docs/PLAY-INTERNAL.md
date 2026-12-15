# Google Play 내부 테스트 자동 게시

## 흐름

`master`의 검증된 변경을 `release` 브랜치에 병합하면 GitHub Actions가 분석/테스트 → 업로드 키로 서명한 ARM64 AAB → Google Play **internal** 트랙 게시를 실행한다. production 트랙은 사용하지 않는다. 최초 설정 중에는 `PLAY_AUTO_UPLOAD`가 없으므로 push로 서명 AAB만 만들고 게시하지 않는다. 첫 Console 등록 후 `play-internal` Environment variable `PLAY_AUTO_UPLOAD=true`로 자동 게시를 활성화한다. 수동 실행에서 `upload=true`를 명시하면 해당 실행은 게시한다. `release`에 대한 모든 push가 트리거이므로 PR 병합만 허용하려면 GitHub branch protection으로 직접 push를 제한한다. `play-internal` Environment의 deployment branch도 `release`만 허용한다. 자동 게시를 원하면 환경 수동 승인자를 설정하지 않는다.

- Flutter 3.44.8, JDK17, Android SDK36 / NDK28.2 / CMake3.22.1 고정.
- `pubspec.yaml`의 버전 이름을 사용. Play versionCode는 이 workflow의 `1000 + github.run_number`이다. 최초 코드보다 이미 Play에 등록한 코드가 크면 이 offset을 먼저 올린다. workflow 이름/파일 재생성으로 counter가 초기화될 때도 조정한다. 동일 run 재실행은 같은 코드라 업로드가 이미 성공했다면 다시 업로드하지 않는다.
- arm64 전용: 기존 지원 범위를 보존하며 x86/32-bit 지원을 주장하지 않는다.
- 테스트 통과에는 실차/실기기·GPU opt-in 테스트가 포함되지 않을 수 있다. 실제 폰트 기반 레이아웃 테스트는 아래 고정 폰트 설치로 CI에서도 실행한다.
- 빌드 실패/서명 누락이면 업로드하지 않는다. 서명된 AAB와 checksum은 Actions artifact에 14일 보관한다. keystore는 임시 폴더에만 복호화하고 종료 시 제거한다.

## CI 레이아웃 테스트 폰트

두 workflow는 `sudo bash tool/install-review-fonts.sh`로 테스트 전에 Noto Sans CJK KR 2.004의 Regular/Medium/Bold/Black OTF와 SIL OFL 1.1 라이선스를 설치한다. 유지 관리되는 `notofonts/noto-cjk`의 immutable commit `523d033d6cb47f4a80c58a35753646f5c3608a78`에서 받아 파일별 SHA-256을 설치 전후 검증한다. 이 네 OTF는 기존 Worker의 `google-noto-sans-cjk-kr-fonts-20230817-2.amzn2023.0.1` 파일과 byte-identical하다.

설치 위치 `/usr/share/fonts/google-noto-cjk`는 기존 `loadReviewFonts()` 및 실제 폰트 테스트의 직접 파일 경로와 일치한다. Ubuntu의 `fonts-noto-cjk` TTC 패키지 설치만으로는 이 OTF 경로를 제공하지 않는다. 폰트가 없으면 일부 테스트는 Ahem 대체 글꼴로 다른 치수를 측정하고, 다른 실제 폰트 테스트는 skip된다. 다운로드/해시 오류는 즉시 실패시키며 테스트 assertion/skip 조건이나 앱 폰트는 변경하지 않는다. fontconfig 설정이나 캐시 갱신은 필요 없다.

로컬 격리 검증에는 `bash tool/install-review-fonts.sh /writable/temporary/fonts`로 설치 결과를 확인할 수 있다. 이 선택 경로는 테스트 로더 경로를 변경하지 않는다. 폰트 버전을 바꿀 때는 네 파일의 hash와 라이선스를 함께 갱신하고 전체 레이아웃 회귀를 검증한다.

## 계정 소유자가 최초 한 번 준비할 항목

1. Google Play Console 개발자 계정과 앱을 만들고 패키지 `io.kova.kovalink`를 등록한다. 비용이 발생하는 계정 가입은 소유자가 결정한다. 앱 정보/데이터 보안/개인정보처리방침/콘텐츠 등 Console 요구항목을 실제 앱 동작에 맞게 작성한다.
2. **Play App Signing**을 설정하고 전용 upload keystore를 소유자 관리 환경에서 준비·백업한다. 기존 앱은 Android debug key 서명이라 Play용으로 사용할 수 없다. Google이 관리하는 앱 서명키가 기존 APK 서명과 다르면 기존 사이드로드 앱 위에 Play 앱을 바로 업데이트할 수 없다. 삭제/재설치는 사용자 판단이며 로컬 설정 손실 가능성을 알린다. 자동 삭제하지 않는다.
3. Google Cloud에서 Android Publisher API를 활성화한다. 게시용 서비스 계정을 Console Users and permissions에서 해당 앱에만 초대하고 내부 테스트 게시에 필요한 최소 권한을 준다. 생산 배포 권한은 주지 않는다.
4. GitHub 저장소 Settings → Environments → `play-internal`을 만들고 다음 **Environment secrets**를 직접 등록한다. Discord나 저장소 파일에 비밀을 붙여 넣지 않는다.
   - `ANDROID_UPLOAD_KEYSTORE_BASE64`: 업로드 keystore의 base64
   - `ANDROID_KEYSTORE_PASSWORD`
   - `ANDROID_KEY_ALIAS` (`androiddebugkey` 불가)
   - `ANDROID_KEY_PASSWORD`
   - `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON`: 서비스 계정 JSON 전체
5. 최초 Console 등록은 수동 AAB 업로드가 필요할 수 있다. workflow를 기본 브랜치 `master`에 먼저 병합해야 수동 실행이 가능하다. 설정이 끝난 후 `release` 브랜치를 만들고 `workflow_dispatch`의 `upload=false`로 실행해 signed AAB artifact를 내려받는다. 최초 브랜치 push도 빌드하지만 `PLAY_AUTO_UPLOAD` 미설정이면 API 게시를 하지 않는다. 생성된 signed AAB artifact를 사용한다. Console에서 첫 내부 테스트 릴리즈·테스터 그룹·참여 링크를 준비한다.
6. 최초 Console 내부 테스트 등록이 완료되면 `play-internal` Environment variable `PLAY_AUTO_UPLOAD`를 `true`로 설정한다. 이후 `release` 병합으로 자동 업로드한다. 기존 코드로 수동 첫 업로드했다면 같은 workflow run으로 다시 게시하지 말고 새 run을 생성한다. 최초 앱 상태에서는 API의 completed 게시가 거절될 수 있으므로 Console의 초기 설정·초기 릴리즈 완료 후 재시도한다.

## 검증과 보안

직접 사용하는 Actions는 immutable commit SHA로 고정하고 Flutter action의 전이 cache action은 비활성화한다. runner에는 차량/워커 SSH 키를 제공하지 않는다. 기존 로컬 APK 빌드는 signing env가 없으면 예전 debug signing을 보존하지만 `KOVALINK_PLAY_BUILD=true`는 모든 서명 변수가 없거나 일부만 있으면 Gradle 구성 단계에서 실패한다. 실제 서명 키는 이 작업에서 생성하지 않는다.

16KB 대응은 기존 네이티브 linker 설정에 포함되어 있으나 새 AAB의 전체 라이브러리와 Play 생성 APK 및 16KB 기기에서 최종 검증해야 한다. 로컬 APK 성공은 Play 심사/설치 성공 증거가 아니다. 서비스 계정 JSON 대신 향후 GitHub OIDC/Google Workload Identity Federation으로 장기 키를 없앨 수 있지만 Cloud provider 설정을 별도로 완료해야 한다.

## 운영 점검

- 실패한 Actions 로그를 확인하고 버전코드 중복, 업로드 인증서 불일치, 초기 앱 등록/권한 누락을 구분한다.
- API 업로드 성공 후 Console internal 트랙에 해당 versionCode가 나타나는지 확인한다.
- Console의 테스터 참여 URL로 실제 설치/업데이트 검증한다. GitHub AAB artifact는 직접 설치하는 APK가 아니다.

## 한국어 출시노트 자동 생성

`tool/play_release_notes.py`는 직전 실제 업로드 성공 이후 앱 입력(lib/assets/android/ios/third_party/pubspec) 변경 커밋의 검토된 한국어 제목을 중복 제거·축약하여 `whatsnew-ko-KR`에 500자 이내로 저장한다. 기능 개선을 추측하거나 CI 변경을 앱 기능으로 설명하지 않는다. 앱 변경이 없으면 배포 절차만 변경했다고 명시한다. 앱 커밋은 한국어 제목을 사용하며, 영문만 있는 앱 커밋이나 제목 없는 merge-only 앱 변경은 게시 전 실패한다.

첫 기준은 소유자가 수동 AAB 업로드 완료를 확인한 `39d9af2fc3416296a0da3e4af17ce9f525e4e8c5`이다. 이후 같은 workflow의 실제 업로드 단계 성공 SHA를 찾는다. build-only 성공은 제외하고, 게시 후 cleanup 실패 및 이전 attempt 게시 성공도 반영한다. API 실패·조회 상한·비조상 SHA는 게시하지 않고 오류로 종료한다. Actions 게시 이력을 삭제하면 수동 최초 기준으로 돌아갈 수 있어 이전 항목이 재포함될 수 있으므로 이력 삭제 전 기준을 갱신한다.

출시노트와 기준 SHA/원본 제목은 서명 AAB artifact에 함께 보관한다. 텍스트는 UTF-8, 확장자·Console용 언어 태그 없이 전달한다. 내부 트랙 API 게시 성공과 실기기 설치 검증은 별개다.
