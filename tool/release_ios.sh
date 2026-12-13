#!/bin/bash
# 打包 iOS 並上傳到 App Store Connect（流程同 zeroegg-kids-news；Release 用手動簽章）
#
#   tool/release_ios.sh 2        # build 號碼要比上一次大
#
# 需要（都在這台 Mac，不進 git）：
#   ~/.appstoreconnect/private_keys/AuthKey_<ID>.p8   App Store Connect API 金鑰（App 管理權限）
#   ~/.appstoreconnect/kidsnews.env                     ASC_KEY_ID、ASC_ISSUER_ID（與兒童新聞共用）
#   鑰匙圈裡的「Apple Distribution」憑證與「kidsailearn AppStore API」描述檔（ios/ExportOptions.plist 指定）
set -euo pipefail
unset GIT_CONFIG_COUNT

build=${1:?用法：tool/release_ios.sh <build 號碼>}
cd "$(dirname "$0")/.."
source ~/.appstoreconnect/kidsnews.env

rm -rf .dart_tool/hooks_runner .dart_tool/flutter_build build/native_assets
flutter build ipa --release --build-number="$build" --export-options-plist=ios/ExportOptions.plist

xcrun altool --upload-app -t ios -f build/ios/ipa/*.ipa --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
