# Android ARM64 Build Guide

## Prerequisites
- Flutter SDK `stable` (Dart SDK `^3.11.4` per `pubspec.yaml`)
- Java JDK 21 (Temurin recommended)
- Android SDK & NDK compatible with AGP / Flutter toolchains

## Build Commands

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi --target-platform android-arm64
```

Output APK path:
`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`

## CI Builds
Automated Android ARM64 builds + SHA-256 checksums execute on `ubuntu-latest` in `.github/workflows/ci.yml` and `.github/workflows/release.yml`.
