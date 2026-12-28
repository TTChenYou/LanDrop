#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if ! command -v flutter >/dev/null 2>&1; then
  echo "未找到 Flutter。请先安装 Flutter 3.35 或更高版本。" >&2
  exit 1
fi

temp_root="$(mktemp -d)"
cleanup() {
  rm -rf -- "$temp_root"
}
trap cleanup EXIT

(
  cd "$temp_root"
  flutter create \
    --project-name lan_drop \
    --org com.landrop \
    --platforms android,ios,windows \
    .
)

generated=""
for platform in android ios windows; do
  if [[ -d "$project_root/$platform" ]]; then
    echo "保留已有目录：$project_root/$platform"
  else
    cp -R "$temp_root/$platform" "$project_root/$platform"
    generated="$generated $platform"
  fi
done

# Existing projects already contain these settings and more.
if [[ "$generated" == *android* ]]; then
  cp "$project_root/platform_overrides/android/AndroidManifest.xml" \
    "$project_root/android/app/src/main/AndroidManifest.xml"
fi
if [[ "$generated" == *ios* ]]; then
  cp "$project_root/platform_overrides/ios/Info.plist" \
    "$project_root/ios/Runner/Info.plist"
  cp "$project_root/platform_overrides/ios/DebugProfile.entitlements" \
    "$project_root/ios/Runner/DebugProfile.entitlements"
  cp "$project_root/platform_overrides/ios/Release.entitlements" \
    "$project_root/ios/Runner/Release.entitlements"
fi

xcode_project="$project_root/ios/Runner.xcodeproj/project.pbxproj"
if ! grep -q 'CODE_SIGN_ENTITLEMENTS = Runner/Release.entitlements;' "$xcode_project"; then
  awk '
    /INFOPLIST_FILE = Runner\/Info.plist;/ {
      print "\t\t\t\tCODE_SIGN_ENTITLEMENTS = Runner/Release.entitlements;"
    }
    { print }
  ' "$xcode_project" > "$xcode_project.tmp"
  mv "$xcode_project.tmp" "$xcode_project"
fi

gradle_kts="$project_root/android/app/build.gradle.kts"
gradle_groovy="$project_root/android/app/build.gradle"
if [[ -f "$gradle_kts" ]]; then
  sed -i.bak 's/minSdk = flutter.minSdkVersion/minSdk = 24/' "$gradle_kts"
  rm -f -- "$gradle_kts.bak"
elif [[ -f "$gradle_groovy" ]]; then
  sed -i.bak 's/minSdkVersion flutter.minSdkVersion/minSdkVersion 24/' "$gradle_groovy"
  rm -f -- "$gradle_groovy.bak"
fi

cd "$project_root"
flutter pub get
echo "平台工程生成完毕。"
