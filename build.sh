#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
export MACOSX_DEPLOYMENT_TARGET=15.0
(
  cd Kernel
  blood build vision --emit staticlib --emit-header ../.build/kernel.h -o ../.build/libkernel.a
)
echo 'module CWindowDelta { header "kernel.h" export * }' > .build/module.modulemap
swiftc -O -whole-module-optimization -I .build -emit-library -emit-module \
  -module-name WindowDelta -emit-module-path .build/WindowDelta.swiftmodule \
  Sources/*.swift .build/libkernel.a -Xlinker -install_name -Xlinker @rpath/libWindowDelta.dylib \
  -o .build/libWindowDelta.dylib
swiftc -O -I .build -L .build -lWindowDelta -Xlinker -rpath -Xlinker @executable_path \
  Examples/main.swift -o .build/windowdelta
