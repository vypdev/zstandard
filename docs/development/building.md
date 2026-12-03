# Building

For the current Apple dependency policy, see
[Apple Dependency Strategy](apple-dependencies.md).

This document describes how to build the Zstandard plugin, its native libraries, and the CLI package.

The commands below are for local development and disposable validation builds.
Publishable versions, WebAssembly and precompiled CLI libraries are produced by
Copilot's deployment `prepare` phase on its managed release branch. The complete
candidate is retained and tested before publication starts; do not manually
assemble or upload release binaries. See the
[release process and artifact map](release-process.md#artifact-storage-and-handoff).

## All-in-one (macOS)

From the repository root, you can run sync, bindings, all macOS-runnable builds, and all tests in sequence:

```bash
./scripts/run_all_macos.sh
```

This runs: sync zstd (iOS + macOS) → regenerate bindings → build Android → build CLI (dylibs) → build iOS → build web → build macOS → test Android → test CLI → test iOS → test web → test macOS. Requires macOS, Flutter 3.44+, Xcode, CocoaPods (for compatibility-mode checks), Android SDK/NDK (for Android), and CMake. All platforms use the single canonical source at `zstandard_native/src/zstd/` (see workflow below). Stops on first failure.

## Flutter Plugin (All Platforms)

### Build the example app

From the repository root:

```bash
cd zstandard/example
flutter pub get
flutter run
```

Select the target platform (Android, iOS, macOS, Windows, Linux, web). This will compile the plugin and, for native platforms, the platform-specific native code as part of the Flutter build.

### Build local example applications

```bash
cd zstandard/example
flutter build apk          # Android
flutter build ios           # iOS
flutter build macos         # macOS
flutter build windows       # Windows
flutter build linux         # Linux
flutter build web           # Web
```

The native libraries (e.g. Android .so, iOS framework, Windows DLL, Linux .so) are built automatically by Flutter’s build system when you build the app that uses the plugin.

## Native Libraries (Platform Packages)

All platforms use a **single source of truth** for the zstd C library: **`zstandard_native/src/zstd/`**. Android, Linux, and Windows compile directly from that path via CMake (`zstd_build/`). Swift Package Manager exposes the same path through the repository-level `Package.swift` for iOS and macOS. CocoaPods uses an ignored generated compatibility copy under each plugin’s `Classes/zstd/` (see below); those generated copies should not be edited.

If you are developing or modifying a platform package’s native code:

### Android

- The plugin builds the native library via `zstandard_android/zstd_build/CMakeLists.txt`. Gradle reads the consuming app or workspace's `.dart_tool/package_config.json`, resolves the exact `zstandard_native` file URI and passes its `src/zstd` path to CMake. The plugin and native package can both live in a versioned Pub cache outside the consuming app, including Windows paths with spaces.
- The Android plugin uses Built-in Kotlin with AGP 9 and newer. The Android examples exercise this path with Flutter 3.47+.
- Building the Android app (e.g. `flutter build apk` or running from Android Studio) triggers the native build via Gradle/CMake.
- Ensure the NDK is installed and that `zstandard_native` is available (e.g. `flutter pub get` so the canonical `zstandard_native/src/zstd/` is resolved).
- For an explicit source override, set the Gradle property `ZSTD_ROOT` (or its environment variable) to the directory containing `zstd.h`; direct CMake callers use `-DZSTD_ROOT=...`. Overrides take precedence. With no consumer package configuration, a direct repository build can use the sibling native package. A missing or invalid configured dependency fails rather than selecting a different cached package.

### iOS / macOS

- The canonical source is **`zstandard_native/src/zstd/`**. Swift Package Manager consumes it through the repository-level `Package.swift`; the Apple plugin manifests link the shared `zstandard-native` product and do not carry a second C source tree.
- CocoaPods only sees files inside the pod, so each podspec synchronizes that directory into `zstandard_ios/ios/Classes/zstd/` or `zstandard_macos/macos/Classes/zstd/` during evaluation, before CocoaPods enumerates its source files. Flutter uses local development pods, which skip `prepare_command`. A prepare command for downloaded pods and a build script phase also refresh the copies. No `pre_install` in the app Podfile is required.
- The iOS and macOS generated copies are retained after the build and ignored by Git; this prevents cleanup phases from deleting files while Xcode is compiling them.
- To build with Swift Package Manager, use Flutter 3.44 or newer and enable it with `flutter config --enable-swift-package-manager`. To build with CocoaPods, use `flutter config --no-enable-swift-package-manager`, run `pod install`, and then build the example app.
- The checked-in Apple examples target iOS 15.0 and macOS 12.0, matching the minimum deployment targets enforced by the Flutter 3.47.2 SDK used in CI.
- Both managers retain the FFI symbols through plugin registration. Dart loads an embedded CocoaPods framework when present and otherwise resolves statically linked symbols from the process, including SwiftPM and static CocoaPods builds.

The Apple workflows run the example applications through a matrix covering both
dependency managers (`swiftpm` and `cocoapods`) and both native-source layouts
(the repository workspace and an exact external path selected through Dart
package configuration). The setup action installs or reuses Flutter 3.47.2 in
the runner's versioned cache and isolates settings in a private job profile.
iOS integration jobs use a disposable SDK copy with the simulator log-readiness
backport. Each job builds and launches its example on an owned iOS simulator or
the macOS desktop; cleanup restores the job's preference and removes only its
owned temporary resources. See the [runner contract](self-hosted-ci.md).

### Linux

- The plugin builds the zstd library via `zstandard_linux/zstd_build/CMakeLists.txt`, which compiles sources from `zstandard_native/src/zstd/` (resolved from the repo or pub cache), and links it into the plugin.
- From the example app: `flutter build linux` or `flutter run -d linux` will invoke CMake and produce `libzstandard_linux_plugin.so`.

### Windows

- The plugin builds the zstd DLL via `zstandard_windows/zstd_build/CMakeLists.txt`, which compiles sources from `zstandard_native/src/zstd/` (resolved from the repo or pub cache).
- From the example app: `flutter build windows` or `flutter run -d windows` will invoke CMake and produce the plugin DLL and the bundled `zstandard_windows.dll`.

### Web

- No native “build” in the C sense. You need `zstd.js` and `zstd.wasm` in the app’s `web/` directory.
- To regenerate them: use Emscripten to compile the facebook/zstd C library and add the `compressData`/`decompressData` wrappers. See [Web Implementation](../architecture/web-implementation.md) and the zstandard_web README.

## CLI Package

The CLI is pure Dart plus FFI; it uses **precompiled** native libraries shipped with the package (macOS, Windows, Linux).

### Run tests

```bash
cd zstandard_cli
dart test
```

### Run the CLI entry points

```bash
dart run zstandard_cli:compress <file> <level>
dart run zstandard_cli:decompress <file.zstd>
```

### Building a standalone executable (optional)

```bash
cd zstandard_cli
dart compile exe bin/compress.dart   # if the package exposes such a script
# or use the package’s documented entry point
```

The compiled executable will still need the native library (e.g. .dylib, .dll, .so) to be available at runtime as the package expects.

## Workflow: updating zstd and running the app (do not edit native zstd)

**Do not modify the native zstd C library by hand.** All platforms use the single **`zstandard_native/src/zstd/`** directory. The flow is:

1. **Update the canonical zstd source**  
   From repo root:
   ```bash
   ./scripts/update_zstd.sh        # reviewed pinned upstream commit
   ./scripts/update_zstd.sh v1.5.6 # specific tag or branch
   ```
   This fetches from the [official repo](https://github.com/facebook/zstd) and updates `zstandard_native/src/zstd/`.

2. **Refresh the CocoaPods compatibility trees when needed**:
   ```bash
   bash zstandard_ios/scripts/sync_zstd.sh
   bash zstandard_macos/scripts/sync_zstd.sh
   ```
   These copy `zstandard_native/src/zstd/` and the shared FFI retention shim into each plugin’s ignored `Classes/zstd/` tree. The **podspecs** also run the scripts during evaluation, through `prepare_command` for downloaded pods, and before headers at build time. Swift Package Manager does not use these generated trees.

   The iOS and macOS podspecs keep their generated `Classes/zstd` directories after the build. Never commit or edit them.

3. **Regenerate FFI bindings** (from repo root):
   ```bash
   ./scripts/regenerate_bindings.sh
   ```
   This runs `dart run ffigen` in each platform package (android, ios, macos, linux, windows, cli). Commit any changed `*_bindings_generated.dart` files.

4. **Run the app** (e.g. `flutter run` from `zstandard/example` for the desired platform).

Because all platforms reference the same `zstandard_native/src/zstd/` directory, a single `update_zstd.sh` updates every platform at once.

## FFI Bindings Regeneration (manual)

If you only need to regenerate bindings for one package:

1. Install **ffigen** (and LLVM if required): see the Dart FFI documentation.
2. From the package directory (e.g. `zstandard_ios`), run: `dart run ffigen --config ffigen.yaml`.
3. Commit the updated `*_bindings_generated.dart` file.

## Troubleshooting

- **Native library not found at runtime**: Ensure you built for the correct platform/architecture and that the library is in the path or next to the executable as the plugin expects.
- **CMake errors**: Install the required build tools (CMake, C compiler) and ensure the zstd source path in CMake matches the package layout.
- **Apple dependency errors**: For Swift Package Manager, run `flutter clean`, reset package caches in Xcode, and retry with Flutter 3.44+. For CocoaPods, run `flutter config --no-enable-swift-package-manager` followed by `pod install` in the example’s `ios/` or `macos/` directory.

See [Troubleshooting](../troubleshooting/common-issues.md) for more.
