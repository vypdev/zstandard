#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint zstandard_ios.podspec` to validate before publishing.
#
# Flutter installs this as a local development pod, whose prepare_command is
# skipped. Generate the C sources before CocoaPods expands source_files.
sync_script = File.expand_path('../scripts/sync_zstd.sh', __dir__)
unless system('bash', sync_script, :out => $stderr)
  raise 'Unable to prepare zstandard_ios native sources'
end

Pod::Spec.new do |s|
  s.cocoapods_version = '>= 1.11.0'  # for script_phase :before_headers
  s.name             = 'zstandard_ios'
  s.version          = '1.5.6'
  s.summary          = 'iOS implementation of the Zstandard Flutter plugin.'
  s.description      = <<-DESC
Native Zstandard compression and bounded decompression for Flutter on iOS.
                       DESC
  s.homepage         = 'https://github.com/vypdev/zstandard'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'VypDev' => 'https://github.com/vypdev' }

  # Zstd C sources: synced from zstandard_native/src/zstd/ into Classes/zstd/ by
  # scripts/sync_zstd.sh (in this plugin). Must exist at pod install time so source_files glob finds them.
  s.source           = { :path => '.' }
  s.source_files =    'Classes/zstd/common/*.c', 'Classes/zstd/common/*.h',
                       'Classes/zstd/compress/*.c', 'Classes/zstd/compress/*.h',
                       'Classes/zstd/decompress/*.c', 'Classes/zstd/decompress/*.h',
                       'Classes/zstd/*.h', 'Classes/zstd/zstandard_ffi.c',
                       'zstandard_ios/Sources/zstandard_ios/*.swift'
  s.private_header_files = 'Classes/zstd/common/*.h', 'Classes/zstd/compress/*.h',
                           'Classes/zstd/decompress/*.h', 'Classes/zstd/zdict.h'
  # zstd.h includes zstd_errors.h; both must be public so the module build finds them.
  s.public_header_files = 'Classes/zstd/zstd.h', 'Classes/zstd/zstd_errors.h',
                          'Classes/zstd/zstandard_ffi.h'

  # Also support CocoaPods downloading this pod rather than using a local path.
  s.prepare_command = "bash '../scripts/sync_zstd.sh'"

  s.dependency 'Flutter'
  s.platform = :ios, '13.0'

  # Flutter.framework does not contain a i386 slice. Export zstd C symbols so Dart FFI can find them.
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386',
    'HEADER_SEARCH_PATHS' => '$(PODS_TARGET_SRCROOT)/Classes/zstd',
    'CLANG_ALLOW_NON_MODULAR_INCLUDES_IN_FRAMEWORK_MODULES' => 'YES',
    'OTHER_CFLAGS' => '$(inherited) -DZSTD_DISABLE_ASM -fvisibility=default',
    'GCC_WARN_INHIBIT_ALL_WARNINGS' => 'YES',
    'DEAD_CODE_STRIPPING' => 'NO',
    'STRIP_INSTALLED_PRODUCT' => 'NO',
  }

  # script_phases run at BUILD time. Sync runs before Headers via script bundled in this plugin.
  s.script_phases = [
    {
      :name => 'Sync zstd',
      :script => <<~SCRIPT,
        PLUGIN_ROOT="$(dirname "${PODS_TARGET_SRCROOT}")"
        if [ -f "$PLUGIN_ROOT/scripts/sync_zstd.sh" ]; then
          bash "$PLUGIN_ROOT/scripts/sync_zstd.sh"
        else
          echo "Error: scripts/sync_zstd.sh not found in zstandard_ios plugin"
          exit 1
        fi
      SCRIPT
      :execution_position => :before_headers,
      :output_files => ['$(PODS_TARGET_SRCROOT)/Classes/zstd/zstd.h']
    }
  ]

  s.swift_version = '5.0'
end
