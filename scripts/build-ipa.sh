#!/usr/bin/env bash
# 在 Mac 上直接编译出未签名 IPA（不依赖 CI）
set -euo pipefail
cd "$(dirname "$0")/.."

echo "==> 编译 Release（禁用签名）"
xcodebuild \
  -project LTX.xcodeproj \
  -scheme LTX \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  DEVELOPMENT_TEAM="" \
  ONLY_ACTIVE_ARCH=NO \
  build

APP=$(find build/Build/Products/Release-iphoneos -maxdepth 1 -name "*.app" | head -n 1)
if [ -z "${APP}" ]; then
  echo "没有找到编译产物 .app"; exit 1
fi

echo "==> 打包"
rm -rf out
mkdir -p out/Payload
cp -R "${APP}" out/Payload/
(cd out && zip -qry LTX-unsigned.ipa Payload)

echo "==> 完成：out/LTX-unsigned.ipa"
ls -lh out/LTX-unsigned.ipa
