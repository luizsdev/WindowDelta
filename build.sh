#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=15.0
mkdir -p .build/standalone
slice=Vendor/CWindowDelta.xcframework/macos-arm64
swiftc -O -whole-module-optimization -I "$slice/Headers" -emit-library -emit-module \
  -module-name WindowDelta -emit-module-path .build/standalone/WindowDelta.swiftmodule \
  Sources/*.swift "$slice/libCWindowDelta.a" -Xlinker -install_name -Xlinker @rpath/libWindowDelta.dylib \
  -o .build/standalone/libWindowDelta.dylib
swiftc -O -I .build/standalone -I "$slice/Headers" -L .build/standalone -lWindowDelta -Xlinker -rpath -Xlinker @executable_path \
  Examples/main.swift -o .build/standalone/windowdelta
