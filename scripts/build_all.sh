#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/build"
OUT="$ROOT/build-frameworks"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
CXX="$(xcrun --sdk iphoneos --find clang++)"

LLAMA_SHA="f48be4fe737031fc660e2fc8955b47f27f69af71"
SD_SHA="400a53052b71177602590abfb33f8a39829d7d0a"

mkdir -p "$WORK" "$OUT"

clone_at() {  # $1 url, $2 sha, $3 dir
  if [ ! -d "$3/.git" ]; then
    mkdir -p "$3"
    git -C "$3" init -q
    git -C "$3" remote add origin "$1" 2>/dev/null || true
    git -C "$3" fetch --depth 1 origin "$2"
    git -C "$3" checkout -q FETCH_HEAD
  fi
}

XCODE_SIGN_ARGS=(
  -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED=NO
  -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGN_IDENTITY=""
  -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO
  -DCMAKE_XCODE_ATTRIBUTE_SUPPORTED_PLATFORMS=iphoneos
)

EXTRA_C="-Wno-macro-redefined -Wno-shorten-64-to-32 -Wno-unused-command-line-argument"

echo "==== [0/6] 环境检查 ===="
sw_vers || true
xcodebuild -version
cmake --version | head -n 1
swift --version 2>&1 | head -n 2 || true
echo "SDK=$SDK"
sysctl -n hw.memsize hw.ncpu || true

if [ ! -f "$ROOT/ios/LiuguangAI/App.swift" ]; then
  echo "ERROR: missing ios/LiuguangAI sources" >&2
  exit 2
fi

echo "==== [1/6] 拉取源码 ===="
clone_at https://github.com/ggml-org/llama.cpp "$LLAMA_SHA" "$WORK/llama.cpp"
clone_at https://github.com/leejet/stable-diffusion.cpp "$SD_SHA" "$WORK/stable-diffusion.cpp"
cp "$ROOT/ios/patches/vocab.cpp" "$WORK/stable-diffusion.cpp/src/tokenizers/vocab/vocab.cpp"
if [ ! -f "$WORK/stable-diffusion.cpp/ggml/CMakeLists.txt" ]; then
  git -C "$WORK/stable-diffusion.cpp" submodule update --init --depth 1 ggml || git -C "$WORK/stable-diffusion.cpp" submodule update --init ggml
fi

if [ ! -f "$WORK/build-llama/src/Release-iphoneos/libllama.a" ]; then
echo "==== [2/6] 编译 llama.cpp (iOS arm64 + Metal) ===="
cmake -S "$WORK/llama.cpp" -B "$WORK/build-llama" -G Xcode \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_OSX_SYSROOT=iphoneos \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=16.0 \
  -DGGML_METAL=ON \
  -DGGML_METAL_EMBED_LIBRARY=ON \
  -DGGML_METAL_TARGET_OS=ios \
  -DGGML_OPENMP=OFF \
  -DGGML_ACCELERATE=ON \
  -DGGML_BLAS=ON \
  -DGGML_BLAS_VENDOR=Apple \
  -DBUILD_SHARED_LIBS=OFF \
  -DLLAMA_BUILD_APP=OFF \
  -DLLAMA_BUILD_COMMON=OFF \
  -DLLAMA_BUILD_EXAMPLES=OFF \
  -DLLAMA_BUILD_TOOLS=OFF \
  -DLLAMA_BUILD_TESTS=OFF \
  -DLLAMA_BUILD_SERVER=OFF \
  -DLLAMA_BUILD_MTMD=OFF \
  -DLLAMA_OPENSSL=OFF \
  -DMTMD_VIDEO=OFF \
  "${XCODE_SIGN_ARGS[@]}" \
  -DCMAKE_C_FLAGS="$EXTRA_C" \
  -DCMAKE_CXX_FLAGS="$EXTRA_C"
cmake --build "$WORK/build-llama" --config Release -j 4 -- -quiet
fi
echo "--- llama static libs ---"
find "$WORK/build-llama" -name '*.a' | sort

if [ ! -f "$WORK/build-sd/src/Release-iphoneos/libstable-diffusion.a" ]; then
echo "==== [3/6] 编译 stable-diffusion.cpp (iOS arm64 + Metal) ===="
cmake -S "$WORK/stable-diffusion.cpp" -B "$WORK/build-sd" -G Xcode \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_OSX_SYSROOT=iphoneos \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=16.0 \
  -DSD_METAL=ON \
  -DGGML_METAL_EMBED_LIBRARY=ON \
  -DGGML_METAL_TARGET_OS=ios \
  -DGGML_OPENMP=OFF \
  -DGGML_ACCELERATE=ON \
  -DGGML_BLAS=ON \
  -DGGML_BLAS_VENDOR=Apple \
  -DBUILD_SHARED_LIBS=OFF \
  -DSD_BUILD_SHARED_LIBS=OFF \
  -DSD_BUILD_EXAMPLES=OFF \
  -DSD_OPENSSL=OFF \
  -DSD_WEBP=OFF \
  -DSD_WEBM=OFF \
  -DSD_OPUS=OFF \
  -DSD_BUILD_PCH=OFF \
  "${XCODE_SIGN_ARGS[@]}" \
  -DCMAKE_C_FLAGS="$EXTRA_C" \
  -DCMAKE_CXX_FLAGS="$EXTRA_C"
cmake --build "$WORK/build-sd" --config Release -j 4 -- -quiet
fi
echo "--- sd static libs ---"
find "$WORK/build-sd" -name '*.a' | sort

mkdir -p "$WORK/obj"
ARCH_FLAGS=(-arch arm64 -miphoneos-version-min=16.0 -isysroot "$SDK")

echo "==== [4/6] 链接 LLMEngine.framework ===="
LLAMA_SRC="$WORK/llama.cpp"
"$CXX" "${ARCH_FLAGS[@]}" -std=c++17 -O2 -fvisibility=hidden -fvisibility-inlines-hidden \
  -I"$LLAMA_SRC/include" -I"$LLAMA_SRC/ggml/include" -I"$ROOT/ios/engine" \
  -c "$ROOT/ios/engine/llm_core.cpp" -o "$WORK/obj/llm_core.o"
"$CXX" "${ARCH_FLAGS[@]}" -std=c++17 -O2 -fvisibility=hidden -fvisibility-inlines-hidden -fobjc-arc \
  -I"$LLAMA_SRC/include" -I"$LLAMA_SRC/ggml/include" -I"$ROOT/ios/engine" -I"$ROOT/ios/bridge" \
  -c "$ROOT/ios/bridge/LLMBridge.mm" -o "$WORK/obj/LLMBridge.o"

FW="$OUT/LLMEngine.framework"
rm -rf "$FW"; mkdir -p "$FW/Headers" "$FW/Modules"
LLAMA_FORCE=()
while IFS= read -r a; do [ -n "$a" ] && LLAMA_FORCE+=("-Wl,-force_load,$a"); done < <(find "$WORK/build-llama" -name '*.a' | sort)
printf '_OBJC_CLASS_$_LLMBridge\n_OBJC_METACLASS_$_LLMBridge\n' > "$WORK/obj/exp_llm.txt"

"$CXX" "${ARCH_FLAGS[@]}" -dynamiclib \
  -install_name "@rpath/LLMEngine.framework/LLMEngine" \
  -o "$FW/LLMEngine" "$WORK/obj/llm_core.o" "$WORK/obj/LLMBridge.o" \
  "${LLAMA_FORCE[@]}" \
  -Wl,-exported_symbols_list,"$WORK/obj/exp_llm.txt" \
  -framework Foundation -framework Metal -framework Accelerate -framework CoreFoundation

cp "$ROOT/ios/bridge/LLMBridge.h" "$FW/Headers/"
cat > "$FW/Modules/module.modulemap" <<'EOF'
framework module LLMEngine {
    umbrella header "LLMBridge.h"
    export *
    module * { export * }
}
EOF
cat > "$FW/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleExecutable</key><string>LLMEngine</string>
<key>CFBundleIdentifier</key><string>com.liuguang.LLMEngine</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleName</key><string>LLMEngine</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
EOF

echo "==== [5/6] 链接 SDEngine.framework ===="
SD_SRC="$WORK/stable-diffusion.cpp"
"$CXX" "${ARCH_FLAGS[@]}" -std=c++17 -O2 -fvisibility=hidden -fvisibility-inlines-hidden \
  -I"$SD_SRC/include" -I"$SD_SRC/ggml/include" -I"$ROOT/ios/engine" \
  -c "$ROOT/ios/engine/sd_core.cpp" -o "$WORK/obj/sd_core.o"
"$CXX" "${ARCH_FLAGS -std=c++17" -O2 -fvisibility=hidden -fvisibility-inlines-hidden -fobjc-arc \
  -I"$SD_SRC/include" -I"$SD_SRC/ggml/include" -I"$ROOT/ios/engine" -I"$ROOT/ios/bridge" \
  -c "$ROOT/ios/bridge/SDBridge.mm" -o "$WORK/obj/SDBridge.o"

FW="$OUT/SDEngine.framework"
rm -rf "$FW"; mkdir -p "$FW/Headers" "$FW/Modules"
SD_FORCE=()
SD_EXTRA=()
while IFS= read -r a; do
  [ -z "$a" ] && continue
  case "$(basename "$a")" in
    libstable-diffusion.a|libggml*.a) SD_FORCE+=("-Wl,-force_load,$a") ;;
    *) SD_EXTRA+=("$a") ;;
  esac
done < <(find "$WORK/build-sd" -name '*.a' | sort)
printf '_OBJC_CLASS_$_SDBridge\n_OBJC_METACLASS_$_SDBridge\n' > "$WORK/obj/exp_sd.txt"

"$CXX" "${ARCH_FLAGS[@]}" -dynamiclib \
  -install_name "@rpath/SDEngine.framework/SDEngine" \
  -o "$FW/SDEngine" "$WORK/obj/sd_core.o" "$WORK/obj/SDBridge.o" \
  "${SD_FORCE[@]}" \
  "${SD_EXTRA[@]}" \
  -Wl,-exported_symbols_list,"$WORK/obj/exp_sd.txt" \
  -framework Foundation -framework Metal -framework Accelerate -framework CoreFoundation -framework CoreGraphics -framework ImageIO

cp "$ROOT/ios/bridge/SDBridge.h" "$FW/Headers/"
cat > "$FW/Modules/module.modulemap" <<'EOF'
framework module SDEngine {
    umbrella header "SDBridge.h"
    export *
    module * { export * }
}
EOF
cat > "$FW/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleExecutable</key><string>SDEngine</string>
<key>CFBundleIdentifier</key><string>com.liuguang.SDEngine</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleName</key><string>SDEngine</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
EOF

echo "==== [6/6] 编译 SwiftUI App 并打包未签名 IPA ===="
APP="$WORK/app/LiuguangAI.app"
rm -rf "$WORK/app"; mkdir -p "$APP/Frameworks"
SWIFTC="$(xcrun --sdk iphoneos --find swiftc)"
"$SWIFTC" -target arm64-apple-ios16.0 -sdk "$SDK" -O -whole-module-optimization -swift-version 5 -parse-as-library \
  -F "$OUT" -framework LLMEngine -framework SDEngine \
  -Xlinker -rpath -Xlinker @executable_path/Frameworks \
  -o "$APP/LiuguangAI" \
  "$ROOT/ios/LiuguangAI/App.swift" \
  "$ROOT/ios/LiuguangAI/Theme.swift" \
  "$ROOT/ios/LiuguangAI/AppModel.swift" \
  "$ROOT/ios/LiuguangAI/ChatPage.swift" \
  "$ROOT/ios/LiuguangAI/Draw.swift" \
  "$ROOT/ios/LiuguangAI/DrawPage.swift" \
  "$ROOT/ios/LiuguangAI/ModelsPage.swift"
cp "$ROOT/ios/Info.plist" "$APP/Info.plist"
printf 'APPL????' > "$APP/PkgInfo"
cp -R "$OUT/LLMEngine.framework" "$APP/Frameworks/"
cp -R "$OUT/SDEngine.framework" "$APP/Frameworks/"

du -sh "$APP" "$APP/Frameworks/"*
rm -rf "$WORK/ipa"; mkdir -p "$WORK/ipa/Payload"
cp -R "$APP" "$WORK/ipa/Payload/"
IPA="$ROOT/LiuguangAI_v1.0_unsigned.ipa"
rm -f "$IPA"
( cd "$WORK/ipa" && zip -qry "$IPA" Payload )
ls -lh "$IPA"
echo "==== DONE: $IPA ===="
