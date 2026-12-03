#!/usr/bin/env bash
# Sync the canonical zstd C source into the ignored CocoaPods compatibility
# tree. Swift Package Manager consumes the repository-level native product and
# does not use this generated directory. Works in repo and in the pub cache.
#
# Usage: ./scripts/sync_zstd.sh
# Resolves zstd from a repository sibling or the exact package selected in
# package_config.json. It never guesses among versioned Pub-cache directories.

set -e
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
DEST="$PLUGIN_ROOT/ios/Classes/zstd"

# 1. Repo: sibling zstandard_native
SRC="$PLUGIN_ROOT/../zstandard_native/src/zstd"
if [[ ! -d "$SRC" || ! -f "$SRC/zstd.h" ]]; then
  SRC=""
  # 2. package_config.json (walk up from plugin: plugin itself or app that depends on it)
  if [[ -z "$SRC" ]]; then
    SEARCH="$PLUGIN_ROOT"
    while [[ -n "$SEARCH" ]]; do
      if [[ -f "$SEARCH/.dart_tool/package_config.json" ]]; then
        NATIVE_ROOT=$(grep -A 2 '"name": "zstandard_native"' "$SEARCH/.dart_tool/package_config.json" 2>/dev/null | grep '"rootUri"' | sed -n 's/.*"rootUri": "file:\/\/\([^"]*\)".*/\1/p' | head -1)
        if [[ -n "$NATIVE_ROOT" && -d "$NATIVE_ROOT/src/zstd" && -f "$NATIVE_ROOT/src/zstd/zstd.h" ]]; then
          SRC="$NATIVE_ROOT/src/zstd"
          break
        fi
      fi
      SEARCH="${SEARCH%/*}"
      [[ "$SEARCH" = "${SEARCH%/*}" ]] && break
    done
  fi
fi

if [[ -z "$SRC" || ! -d "$SRC" || ! -f "$SRC/zstd.h" ]]; then
  echo "Error: zstd source not found (expected zstandard_native/src/zstd with zstd.h)."
  echo "  Run from app or plugin: flutter pub get"
  exit 1
fi

FFI_SRC="$(dirname "$SRC")/swiftpm"
if [[ ! -f "$FFI_SRC/zstandard_ffi.c" || ! -f "$FFI_SRC/include/zstandard_ffi.h" ]]; then
  echo "Error: native FFI symbol-retention shim not found in $FFI_SRC."
  exit 1
fi

echo "Syncing zstd from $SRC -> $DEST"
rm -rf "$DEST"
mkdir -p "$DEST"
rsync -a "$SRC/" "$DEST/"
# Share the retained FFI entry points with SwiftPM without editing upstream zstd.
cp "$FFI_SRC/zstandard_ffi.c" "$FFI_SRC/include/zstandard_ffi.h" "$DEST/"
if [[ -f "$DEST/module.modulemap" ]]; then
  rm -f "$DEST/module.modulemap"
  echo "  Removed module.modulemap from iOS copy (legacy ZSTD_parameters conflict)."
fi
