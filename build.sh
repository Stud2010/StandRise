#!/bin/bash
# Сборка SRESP.dylib одной командой (macOS + Xcode, либо раннер GitHub Actions macos-*).
# Результат: ./build/SRESP.dylib
#
#   ./build.sh              обычная сборка
#   MIN_IOS=14.0 ./build.sh  другая минимальная версия iOS
#   ARCH=arm64e ./build.sh   другой слайс (по умолчанию arm64)

set -euo pipefail
cd "$(dirname "$0")"

OUT_NAME="SRESP.dylib"
OUT_DIR="build"
ARCH="${ARCH:-arm64}"
MIN_IOS="${MIN_IOS:-13.0}"

SRC=(
  src/main.mm
  src/game.mm
  src/il2cpp_api.mm
  src/esp.mm
  src/stealth.mm
  src/skins.mm
  src/skinmenu.mm
)

# --- проверки окружения ------------------------------------------------------
if ! command -v xcrun >/dev/null 2>&1; then
  echo "[-] нет xcrun: нужен macOS с Xcode (или раннер GitHub Actions macos-14)"
  exit 1
fi

SDK="$(xcrun --sdk iphoneos --show-sdk-path 2>/dev/null || true)"
if [ -z "${SDK}" ] || [ ! -d "${SDK}" ]; then
  echo "[-] не найден iPhoneOS SDK. Поставь Xcode: xcode-select --install / App Store"
  echo "    доступные SDK:"
  xcodebuild -showsdks 2>/dev/null || true
  exit 1
fi

for f in "${SRC[@]}"; do
  [ -f "$f" ] || { echo "[-] не найден исходник: $f"; exit 1; }
done

mkdir -p "${OUT_DIR}"
rm -f "${OUT_DIR}/${OUT_NAME}"

echo "[*] SDK : ${SDK}"
echo "[*] arch: ${ARCH}   min iOS: ${MIN_IOS}"

# --- сборка -----------------------------------------------------------------
xcrun --sdk iphoneos clang++ \
  -arch "${ARCH}" \
  -miphoneos-version-min="${MIN_IOS}" \
  -isysroot "${SDK}" \
  -fobjc-arc \
  -std=c++17 \
  -O2 \
  -fvisibility=hidden \
  -fno-exceptions \
  -Wno-deprecated-declarations \
  -Wno-nullability-completeness \
  -dynamiclib \
  -undefined dynamic_lookup \
  -install_name "@executable_path/${OUT_NAME}" \
  -framework UIKit \
  -framework Foundation \
  -framework QuartzCore \
  -framework AudioToolbox \
  "${SRC[@]}" \
  -o "${OUT_DIR}/${OUT_NAME}"

# --- проверка результата ----------------------------------------------------
if [ ! -s "${OUT_DIR}/${OUT_NAME}" ]; then
  echo "[-] сборка не дала файл ${OUT_DIR}/${OUT_NAME}"
  exit 1
fi

echo "[+] готово: ${OUT_DIR}/${OUT_NAME}"
file "${OUT_DIR}/${OUT_NAME}"
ls -lh "${OUT_DIR}/${OUT_NAME}"
