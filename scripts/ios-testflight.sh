#!/usr/bin/env bash
set -euo pipefail

# 签名任务只接受已写入工程的正式标识
: "${IOS_BUNDLE_ID:?缺少 IOS_BUNDLE_ID}"
: "${IOS_TEAM_ID:?缺少 IOS_TEAM_ID}"
: "${IOS_PROFILE_NAME:?缺少 IOS_PROFILE_NAME}"
: "${IOS_DISTRIBUTION_P12_BASE64:?缺少分发证书}"
: "${IOS_DISTRIBUTION_P12_PASSWORD:?缺少证书口令}"
: "${IOS_PROVISIONING_PROFILE_BASE64:?缺少描述文件}"
: "${ASC_API_KEY_P8_BASE64:?缺少上传密钥}"
: "${ASC_API_KEY_ID:?缺少上传 Key ID}"
: "${ASC_API_ISSUER_ID:?缺少上传 Issuer ID}"
: "${GITHUB_RUN_NUMBER:?缺少运行编号}"
: "${GITHUB_RUN_ATTEMPT:?缺少运行次数}"
: "${RUNNER_TEMP:?缺少临时目录}"

if [[ ! "$IOS_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]] ||
  [[ ! "$IOS_BUNDLE_ID" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] ||
  [[ ! "$ASC_API_KEY_ID" =~ ^[A-Z0-9]{10}$ ]]; then
  echo '团队、Bundle ID 或上传 Key ID 格式不正确' >&2
  exit 1
fi

project_file=ios/Runner.xcodeproj/project.pbxproj
if [[ "$IOS_BUNDLE_ID" == com.example.yixing ]] ||
  [[ $(grep -Fc "PRODUCT_BUNDLE_IDENTIFIER = ${IOS_BUNDLE_ID};" "$project_file") -ne 3 ]] ||
  [[ $(grep -Fc "PRODUCT_BUNDLE_IDENTIFIER = ${IOS_BUNDLE_ID}.RunnerTests;" "$project_file") -ne 3 ]] ||
  grep -Fq 'PRODUCT_BUNDLE_IDENTIFIER = com.example.yixing' "$project_file"; then
  echo '工程中的 Runner 和 RunnerTests 标识尚未统一为正式 Bundle ID' >&2
  exit 1
fi

# 临时钥匙串和签名文件只留在当前运行器
temp_dir=$(mktemp -d "$RUNNER_TEMP/ios-testflight.XXXXXX")
keychain_path="$temp_dir/build.keychain-db"
profile_installed=''
old_keychains=()
while IFS= read -r keychain; do
  old_keychains+=("$keychain")
done < <(security list-keychains -d user | sed 's/^ *"//; s/"$//')
old_default_keychain=$(security default-keychain -d user | sed 's/^ *"//; s/"$//')
cleanup() {
  set +e
  if [[ -n "$profile_installed" ]]; then rm -f -- "$profile_installed"; fi
  if [[ -n "$old_default_keychain" ]]; then security default-keychain -d user -s "$old_default_keychain" >/dev/null; fi
  if ((${#old_keychains[@]})); then security list-keychains -d user -s "${old_keychains[@]}" >/dev/null; fi
  security delete-keychain "$keychain_path" >/dev/null 2>&1
  if [[ "$temp_dir" == "$RUNNER_TEMP"/ios-testflight.* ]]; then rm -rf -- "$temp_dir"; fi
}
trap cleanup EXIT

printf '%s' "$IOS_DISTRIBUTION_P12_BASE64" | openssl base64 -d -A -out "$temp_dir/distribution.p12"
printf '%s' "$IOS_PROVISIONING_PROFILE_BASE64" | openssl base64 -d -A -out "$temp_dir/profile.mobileprovision"
mkdir -p "$temp_dir/private_keys"
printf '%s' "$ASC_API_KEY_P8_BASE64" | openssl base64 -d -A -out "$temp_dir/private_keys/AuthKey_${ASC_API_KEY_ID}.p8"
chmod 600 "$temp_dir/distribution.p12" "$temp_dir/profile.mobileprovision" "$temp_dir/private_keys/AuthKey_${ASC_API_KEY_ID}.p8"

# 先核对描述文件，再导入与其匹配的分发证书
security cms -D -i "$temp_dir/profile.mobileprovision" > "$temp_dir/profile.plist"
profile_uuid=$(python3 - "$temp_dir/profile.plist" <<'PY'
import datetime
import os
import plistlib
import sys

with open(sys.argv[1], 'rb') as source:
    profile = plistlib.load(source)
team = os.environ['IOS_TEAM_ID']
bundle = os.environ['IOS_BUNDLE_ID']
if team not in profile['TeamIdentifier']:
    raise SystemExit('描述文件团队不匹配')
if profile['Entitlements']['application-identifier'] != f'{team}.{bundle}':
    raise SystemExit('描述文件 App ID 不匹配')
if profile['Name'] != os.environ['IOS_PROFILE_NAME']:
    raise SystemExit('描述文件名称不匹配')
if profile['Entitlements'].get('get-task-allow'):
    raise SystemExit('不能用开发描述文件分发')
if profile['ExpirationDate'] <= datetime.datetime.utcnow():
    raise SystemExit('描述文件已过期')
print(profile['UUID'])
PY
)
profile_dir="$HOME/Library/MobileDevice/Provisioning Profiles"
mkdir -p "$profile_dir"
profile_installed="$profile_dir/$profile_uuid.mobileprovision"
cp "$temp_dir/profile.mobileprovision" "$profile_installed"

keychain_password=$(openssl rand -hex 24)
security create-keychain -p "$keychain_password" "$keychain_path"
security set-keychain-settings -lut 21600 "$keychain_path"
security unlock-keychain -p "$keychain_password" "$keychain_path"
security list-keychains -d user -s "$keychain_path"
security default-keychain -d user -s "$keychain_path"
security import "$temp_dir/distribution.p12" -k "$keychain_path" -P "$IOS_DISTRIBUTION_P12_PASSWORD" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$keychain_password" "$keychain_path"
security find-identity -v -p codesigning "$keychain_path" | grep -Eq '[1-9][0-9]* valid identities found'

# Flutter 先生成 iOS 配置，Xcode 再归档并手动签名
build_number=$((GITHUB_RUN_NUMBER * 100 + GITHUB_RUN_ATTEMPT))
flutter pub get
flutter build ios --release --no-codesign --build-number="$build_number"
xcodebuild archive \
  -workspace ios/Runner.xcworkspace \
  -scheme Runner \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$temp_dir/Runner.xcarchive" \
  DEVELOPMENT_TEAM="$IOS_TEAM_ID" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY='Apple Distribution' \
  PROVISIONING_PROFILE_SPECIFIER="$IOS_PROFILE_NAME"

python3 - "$temp_dir/ExportOptions.plist" <<'PY'
import os
import plistlib
import sys

options = {
    'method': 'app-store-connect',
    'signingStyle': 'manual',
    'teamID': os.environ['IOS_TEAM_ID'],
    'provisioningProfiles': {
        os.environ['IOS_BUNDLE_ID']: os.environ['IOS_PROFILE_NAME'],
    },
}
with open(sys.argv[1], 'wb') as target:
    plistlib.dump(options, target)
PY
xcodebuild -exportArchive \
  -archivePath "$temp_dir/Runner.xcarchive" \
  -exportOptionsPlist "$temp_dir/ExportOptions.plist" \
  -exportPath "$temp_dir/export"

# 导出后核对包标识、构建号、签名和嵌入的描述文件
ipa_files=("$temp_dir"/export/*.ipa)
if [[ ${#ipa_files[@]} -ne 1 || ! -f ${ipa_files[0]} ]]; then
  echo 'IPA 导出数量不正确' >&2
  exit 1
fi
ipa_path=${ipa_files[0]}
mkdir -p "$temp_dir/inspect"
ditto -x -k "$ipa_path" "$temp_dir/inspect"
app_path="$temp_dir/inspect/Payload/Runner.app"
app_plist="$app_path/Info.plist"
actual_bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app_plist")
actual_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app_plist")
actual_build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app_plist")
[[ "$actual_bundle" == "$IOS_BUNDLE_ID" && "$actual_build" == "$build_number" ]]
codesign --verify --deep --strict "$app_path"
codesign -dv --verbose=4 "$app_path" 2>&1 | grep -Fx "TeamIdentifier=$IOS_TEAM_ID"
security cms -D -i "$app_path/embedded.mobileprovision" > "$temp_dir/embedded.plist"
python3 - "$temp_dir/profile.plist" "$temp_dir/embedded.plist" <<'PY'
import plistlib
import sys

with open(sys.argv[1], 'rb') as source:
    expected = plistlib.load(source)
with open(sys.argv[2], 'rb') as source:
    embedded = plistlib.load(source)
if embedded['UUID'] != expected['UUID']:
    raise SystemExit('IPA 嵌入的描述文件不匹配')
PY

# 上传成功仅代表交付给 Apple，处理状态仍须在 App Store Connect 核对
output_dir=build/ios/testflight
mkdir -p "$output_dir"
cp "$ipa_path" "$output_dir/yixing-${GITHUB_RUN_NUMBER}-${GITHUB_RUN_ATTEMPT}.ipa"
shasum -a 256 "$output_dir"/*.ipa | tee "$output_dir/sha256.txt"
{
  echo "commit=$(git rev-parse HEAD)"
  echo "bundle_id=$actual_bundle"
  echo "version=$actual_version"
  echo "build=$actual_build"
  echo "team_id=$IOS_TEAM_ID"
  sw_vers
  xcodebuild -version
  xcrun --sdk iphoneos --show-sdk-version
  flutter --version
  dart --version
  pod --version
} > "$output_dir/build-info.txt"
export API_PRIVATE_KEYS_DIR="$temp_dir/private_keys"
xcrun altool --validate-app --type ios -f "$output_dir"/*.ipa --apiKey "$ASC_API_KEY_ID" --apiIssuer "$ASC_API_ISSUER_ID"
xcrun altool --upload-app --type ios -f "$output_dir"/*.ipa --apiKey "$ASC_API_KEY_ID" --apiIssuer "$ASC_API_ISSUER_ID"
