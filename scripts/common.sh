#!/usr/bin/env bash
# Shared settings for building Cadence with plain swiftc (no SwiftPM / Xcode required).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="$ROOT/build"
MACOS_MIN="14.0"
ARCH="$(uname -m)"
TARGET="${ARCH}-apple-macos${MACOS_MIN}"   # native: tests run here
# Architectures the app is built for. Local builds default to this Mac's only (fast); the release
# sets ARCHS="arm64 x86_64" for a universal app that also runs on Intel Macs.
read -r -a ARCHS <<< "${ARCHS:-$ARCH}"
CONFIG="${CONFIG:-release}"

if [[ "$CONFIG" == "debug" ]]; then
  OPT=(-Onone -g -DDEBUG)
else
  OPT=(-O)
fi

mkdir -p "$BUILD"

# Compile CadenceCore into a static library + module that the app and tests import, for one
# architecture (default: this Mac's) into build/core/<arch>. Modules and libraries are per arch.
build_core() {
  local arch="${1:-$ARCH}"
  local out="$BUILD/core/$arch"
  mkdir -p "$out"
  swiftc -target "${arch}-apple-macos${MACOS_MIN}" "${OPT[@]}" -enable-testing -parse-as-library \
    -module-name CadenceCore -emit-library -static -emit-module \
    -emit-module-path "$out/CadenceCore.swiftmodule" \
    -o "$out/libCadenceCore.a" \
    "$ROOT"/Sources/CadenceCore/*.swift
}

# Compile one executable for every architecture in ARCHS, then lipo the slices into OUTPUT.
# Usage: build_executable OUTPUT swiftc-args...   (-target and the CadenceCore paths are added per arch)
build_executable() {
  local output="$1"; shift
  local slices=() arch slice
  for arch in "${ARCHS[@]}"; do
    slice="$BUILD/slices/$arch/$(basename "$output")"
    mkdir -p "$(dirname "$slice")"
    swiftc -target "${arch}-apple-macos${MACOS_MIN}" \
      -I "$BUILD/core/$arch" -L "$BUILD/core/$arch" -lCadenceCore \
      "$@" -o "$slice"
    slices+=("$slice")
  done
  lipo -create "${slices[@]}" -output "$output"
}
