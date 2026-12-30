#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE}")" && pwd)"
JNI_DIR="$ROOT_DIR/jni"
MOD_DIR="$ROOT_DIR/module"
OUT_DIR="$ROOT_DIR/dist"

if [ -z "${ANDROID_NDK_HOME:-}" ]; then
    for candidate in "$HOME/Android/Sdk/ndk"/* /opt/android-ndk* /usr/lib/android-ndk*; do
        if [ -d "$candidate" ]; then
            ANDROID_NDK_HOME="$candidate"
        fi
    done
fi

if [ -z "${ANDROID_NDK_HOME:-}" ] || [ ! -d "$ANDROID_NDK_HOME" ]; then
    echo "ERROR: Set ANDROID_NDK_HOME to your NDK r26+ installation path."
    exit 1
fi

HOST_TAG="$(uname -s | tr '[:upper:]' '[:lower:]')-$(uname -m)"
TOOLCHAIN="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/$HOST_TAG/bin"
[ ! -d "$TOOLCHAIN" ] && TOOLCHAIN="$(find "$ANDROID_NDK_HOME/toolchains/llvm/prebuilt" -maxdepth 2 -name bin | head -n1)"

CXX64="$TOOLCHAIN/aarch64-linux-android29-clang++"
CXX32="$TOOLCHAIN/armv7a-linux-androideabi29-clang++"

rm -rf "$OUT_DIR" "$MOD_DIR/zygisk" "$MOD_DIR/bin"
mkdir -p "$OUT_DIR" "$MOD_DIR/zygisk" "$MOD_DIR/bin"

echo "[1/3] Building Zygisk hook..."
"$CXX64" -std=c++20 -O2 -static-libstdc++ -fPIC -shared -fvisibility=hidden -s \
    -I"$JNI_DIR" "$JNI_DIR/hook.cpp" -o "$MOD_DIR/zygisk/arm64-v8a.so"

if [ -x "$CXX32" ]; then
    "$CXX32" -std=c++20 -O2 -static-libstdc++ -fPIC -shared -fvisibility=hidden -s \
        -I"$JNI_DIR" "$JNI_DIR/hook.cpp" -o "$MOD_DIR/zygisk/armeabi-v7a.so"
fi

echo "[2/3] Building daemon & prop_patcher..."
"$CXX64" -std=c++20 -O2 -static-libstdc++ -fPIE -pie -s \
    "$JNI_DIR/daemon.cpp" -o "$MOD_DIR/bin/daemon"

"$CXX64" -std=c++20 -O2 -static-libstdc++ -fPIE -pie -s \
    "$JNI_DIR/prop_patcher.cpp" -o "$MOD_DIR/bin/prop_patcher"

echo "[3/3] Packaging zip..."
cd "$MOD_DIR"
zip -r9 "$OUT_DIR/zGameProps.zip" ./*
echo "DONE: $OUT_DIR/zGameProps.zip"
