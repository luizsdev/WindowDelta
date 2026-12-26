#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=15.0
if [[ "$(uname -m)" != arm64 || "$(blood --version)" != "blood 0.0.23 "* ]]; then
  echo "Use Blood 0.0.23 on Apple Silicon." >&2
  exit 1
fi
root=Vendor/CWindowDelta.xcframework
slice="$root/macos-arm64"
mkdir -p "$slice/Headers" Vendor/Blood
(
  cd Kernel
  blood build vision --emit staticlib --emit-header "../$slice/Headers/kernel.h" -o "../$slice/libCWindowDelta.a"
  blood build vision --emit cdylib -o ../Sources/Resources/libWindowDeltaKernel.dylib
)
echo 'module CWindowDelta { header "kernel.h" export * }' > "$slice/Headers/module.modulemap"
python3 - "$root" <<'PY'
import pathlib, plistlib, sys
root = pathlib.Path(sys.argv[1])
info = {
    "CFBundlePackageType": "XFWK",
    "XCFrameworkFormatVersion": "1.0",
    "AvailableLibraries": [{
        "LibraryIdentifier": "macos-arm64",
        "LibraryPath": "libCWindowDelta.a",
        "HeadersPath": "Headers",
        "SupportedArchitectures": ["arm64"],
        "SupportedPlatform": "macos",
    }],
}
(root / "Info.plist").write_bytes(plistlib.dumps(info))
PY
digest=$(shasum -a 256 Sources/Resources/libWindowDeltaKernel.dylib | cut -d ' ' -f 1)
printf 'let kernelDigest = "%s"\n' "$digest" > Sources/KernelDigest.swift
for notice in LICENSE THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt; do
  cp "${BLOOD_HOME:-$HOME/.blood}/default/$notice" Vendor/Blood/
done
