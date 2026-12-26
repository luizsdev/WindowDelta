#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
export MACOSX_DEPLOYMENT_TARGET=15.0
dest=.build/standalone
slice=Vendor/CWindowDelta.xcframework/macos-arm64
flags=(-O -swift-version 6 -package-name WindowDelta -I "$dest" -I "$slice/Headers" -L "$dest" -lWindowDelta -Xlinker -rpath -Xlinker @executable_path)
swiftc "${flags[@]}" -emit-module -emit-library -module-name WindowDeltaBlood -emit-module-path "$dest/WindowDeltaBlood.swiftmodule" Blood/Blood.swift "$slice/libCWindowDelta.a" -Xlinker -install_name -Xlinker @rpath/libWindowDeltaBlood.dylib -o "$dest/libWindowDeltaBlood.dylib"
swiftc "${flags[@]}" Bench/main.swift -lWindowDeltaBlood -o "$dest/DeltaBench"
"$dest/DeltaBench"
