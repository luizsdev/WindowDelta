#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=14.0
mkdir -p .build/standalone
cp Sources/Resources/libWindowDeltaKernel.dylib .build/standalone/
swiftc -O -whole-module-optimization -swift-version 6 -package-name WindowDelta -emit-library -emit-module \
  -module-name WindowDelta -emit-module-path .build/standalone/WindowDelta.swiftmodule \
  Sources/*.swift -Xlinker -install_name -Xlinker @rpath/libWindowDelta.dylib \
  -o .build/standalone/libWindowDelta.dylib
swiftc -O -I .build/standalone -swift-version 6 -package-name WindowDelta -L .build/standalone -lWindowDelta -Xlinker -rpath -Xlinker @executable_path \
  Examples/main.swift -o .build/standalone/windowdelta
