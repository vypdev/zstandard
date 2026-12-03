import 'dart:ffi';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kiri_check/kiri_check.dart';
import 'package:leak_tracker/leak_tracker.dart';
import 'package:leak_tracker_testing/leak_tracker_testing.dart';
import 'package:zstandard_macos/zstandard_macos.dart';

/// macOS integration tests: single file to avoid Flutter bug with multiple
/// integration test files on desktop (second file fails to start app).
/// Run: flutter test integration_test/macos_integration_test.dart -d macos
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('ZstandardMacOS', () {
    late ZstandardMacOS zstandard;

    setUp(() {
      zstandard = ZstandardMacOS();
    });

    test('FFI streaming symbols and a size-less frame are available', () async {
      final library = () {
        try {
          return DynamicLibrary.open(
            'zstandard_macos.framework/zstandard_macos',
          );
        } on ArgumentError {
          return DynamicLibrary.process();
        }
      }();
      for (final symbol in [
        'ZSTD_compress',
        'ZSTD_decompress',
        'ZSTD_compressBound',
        'ZSTD_isError',
        'ZSTD_getErrorName',
        'ZSTD_getFrameContentSize',
        'ZSTD_createDStream',
        'ZSTD_initDStream',
        'ZSTD_decompressStream',
        'ZSTD_freeDStream',
        'ZSTD_DStreamOutSize',
      ]) {
        expect(
          library.providesSymbol(symbol),
          isTrue,
          reason: '$symbol missing',
        );
      }
      // Independent zstd fixture: no content size, one final raw block.
      final frame = Uint8List.fromList([
        0x28,
        0xb5,
        0x2f,
        0xfd,
        0x00,
        0x00,
        0x29,
        0x00,
        0x00,
        1,
        2,
        3,
        4,
        5,
      ]);
      expect(await zstandard.decompress(frame), [1, 2, 3, 4, 5]);
    });

    test('compress and decompress small data', () async {
      final data = Uint8List.fromList([1, 2, 3, 4, 5]);
      expect(data, isNotEmpty);
      final compressed = await zstandard.compress(data, 3);
      expect(compressed, isNotNull);
      expect(compressed!.isNotEmpty, isTrue);
      expect(compressed, isNot(equals(data)));
      final decompressed = await zstandard.decompress(compressed);
      expect(decompressed, equals(data));
    });

    test('compress and decompress large data', () async {
      final data =
          Uint8List.fromList(List<int>.generate(100000, (i) => i % 256));
      expect(data, isNotEmpty);
      final compressed = await zstandard.compress(data, 3);
      expect(compressed, isNotNull);
      expect(compressed!.isNotEmpty, isTrue);
      final decompressed = await zstandard.decompress(compressed);
      expect(decompressed, equals(data));
    });

    test('compress and decompress empty data', () async {
      final data = Uint8List(0);
      final compressed = await zstandard.compress(data, 3);
      expect(compressed, isNotNull);
      expect(compressed!.isNotEmpty, isTrue);
      final decompressed = await zstandard.decompress(compressed);
      expect(decompressed, equals(data));
    });

    test('compress with levels 1, 3, 10, 22', () async {
      final data = Uint8List.fromList(List.filled(1000, 42));
      expect(data, isNotEmpty);
      for (final level in [1, 3, 10, 22]) {
        final compressed = await zstandard.compress(data, level);
        expect(compressed, isNotNull);
        expect(compressed!.isNotEmpty, isTrue);
        final decompressed = await zstandard.decompress(compressed);
        expect(decompressed, equals(data));
      }
    });

    test('decompress corrupted data returns null', () async {
      final corrupted = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
      final result = await zstandard.decompress(corrupted);
      expect(result, isNull);
    });

    test('decompress random bytes returns null', () async {
      final random =
          Uint8List.fromList(List.generate(64, (i) => (i * 31) % 256));
      final result = await zstandard.decompress(random);
      expect(result, isNull);
    });

    test('compress and decompress do not leak', () async {
      final data = Uint8List.fromList([1, 2, 3, 4, 5]);
      expect(data, isNotEmpty);
      final compressed = await zstandard.compress(data, 3);
      expect(compressed, isNotNull);
      expect(compressed!.isNotEmpty, isTrue);
      final decompressed = await zstandard.decompress(compressed);
      expect(decompressed, equals(data));
      if (LeakTracking.isStarted) {
        final leaks = await LeakTracking.collectLeaks();
        expect(leaks, isLeakFree);
      }
    });
  });

  group('Property-based tests', () {
    property(
      'roundtrip: decompress(compress(x)) == x',
      () {
        forAll(
          binary(minLength: 1, maxLength: 1000),
          (List<int> data) async {
            final input = Uint8List.fromList(data);
            expect(input, isNotEmpty);
            final z = ZstandardMacOS();
            final compressed = await z.compress(input, 3);
            expect(compressed, isNotNull);
            expect(compressed!.isNotEmpty, isTrue);
            final decompressed = await z.decompress(compressed);
            expect(decompressed, isNotNull);
            expect(List<int>.from(decompressed!), data);
          },
          maxExamples: 100,
        );
      },
    );
  });
}
