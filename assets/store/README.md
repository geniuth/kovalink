# KovaLink store listing assets

## Google Play — ko-KR

- `google-play/app-icon-512.png`: approved existing K symbol, 512×512 RGBA PNG, fully opaque alpha. Upload as app icon.
- `google-play/feature-graphic-ko-KR-1024x500.png`: 1024×500 RGB PNG. Upload as feature graphic.
- `google-play/phone-ko-KR/01-road-day.png` … `04-road-city.png`: four 1080×1920 RGB phone screenshots. Upload in filename order. Actual production Flutter widgets, fixed demo scenario; no device connection, real location, account, vehicle or personal data. No fictional UI or unsupported feature is painted into these screenshots.
- `preview-contact-sheet.jpg`: review convenience only; NOT a store screenshot.
- `manifest.json`: dimensions, color mode, byte counts and SHA256 for generated images.

## Apple preparation

- `apple/app-icon-1024.png`: existing brand's opaque 1024×1024 PNG master, ready for app icon asset workflow. No pre-rounded corners.
- `source/app-icon-master-1024.png`: platform-neutral lossless source.
- **Do not upload Android/headless captures as verified iOS screenshots.** Capture the actual iOS build on a simulator/device before App Store submission. The Android images and generator provide reusable visual direction, not evidence of iOS behavior or an approved App Store listing.
- Official screenshot sizes must be rechecked at submission. Current documented medium Dynamic Island sizes include 1179×2556 and 1206×2622; large include 1260×2736, 1290×2796 and 1320×2868. iPad screenshots are needed if iPad is supported. This package does not fabricate iOS screenshots by stretching Android pixels.

## Provenance and reproduction

Source baseline: master `7a40f08` (KovaLink 1.0.57+59). Brand source: `branding/kovalink_icon/` and its original approved kovapilot K symbol. The design adds only neutral brand text and actual app captures; no third-party car imagery, logos, AI-generated UI, ranking, price, download counts or autonomous-driving promises.

Run from repository root with Flutter 3.44.8, native build prerequisites, Pillow and Noto Sans CJK KR installed:

```sh
flutter pub get --enforce-lockfile
KOVA_SHOT_DIR=assets/store/google-play/phone-ko-KR flutter test --no-pub tool/screenshots/store_capture_test.dart
python3 tool/branding/make_store_assets.py
```

`KOVA_STORE_FONT_DIR` selects the installed Noto CJK OTF directory for the generator. The Flutter capture helper currently loads host fonts from `/usr/share/fonts/google-noto-cjk`; use that documented environment or adapt the helper before regenerating elsewhere. Fonts are not copied into this asset pack. Native compilation may take several minutes on a clean checkout.

Screenshots are generated at 432×768 logical pixels with 2.5× rasterization, not scaled-up low-resolution bitmaps. They are deterministic headless captures of the real widget tree, **not screenshots of a verified installed phone build**. Review the real phone build before submission. Store assets are not listed in `pubspec.yaml` and are not added to the shipped app bundle. Changing store artwork does not change app behavior.

## Official references

- Google preview assets: https://support.google.com/googleplay/android-developer/answer/9866151?hl=en
- Google metadata: https://support.google.com/googleplay/android-developer/answer/9898842?hl=en
- Apple screenshot specifications: https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/
- Apple accurate metadata: https://developer.apple.com/app-store/review/guidelines/#accurate-metadata

These files are listing inputs, not automatic store submission or approval. Account setup, privacy disclosures and actual iOS verification remain separate.
