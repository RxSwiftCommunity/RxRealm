#!/usr/bin/env bash
# Builds RxRealm.xcframework against the prebuilt RxSwift and Realm
# XCFrameworks for the versions pinned in Package.resolved, and zips all four
# into build/xcframeworks/RxRealm-XCFrameworks.zip.
#
# Usage: scripts/xcframeworks/build.sh [version]   (macOS with Xcode and xcodegen)
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
out="$root/build/xcframeworks"
version="${1:-0.0.0}"
export RXREALM_VERSION="${version#v}"

pin() {
  python3 -c 'import json,sys
for p in json.load(open(sys.argv[1]))["pins"]:
    if p["identity"] == sys.argv[2]: print(p["state"]["version"])' "$root/Package.resolved" "$1"
}
rxswift=$(pin rxswift)
realm=$(pin realm-swift)
xcode=$(xcodebuild -version | awk 'NR==1 { print $2 }')
echo "RxRealm $RXREALM_VERSION, RxSwift $rxswift, RealmSwift $realm, Xcode $xcode"

rm -rf "$here/deps" "$here/RxRealm.xcodeproj" "$out"
mkdir -p "$here/deps" "$out/download" "$out/archives" "$out/RxRealm-XCFrameworks"

# RxSwift publishes one zipped XCFramework per module.
curl -fsSL -o "$out/download/RxSwift.zip" \
  "https://github.com/ReactiveX/RxSwift/releases/download/$rxswift/RxSwift.xcframework.zip"
unzip -q "$out/download/RxSwift.zip" -d "$out/download/rxswift"
mv "$(find "$out/download/rxswift" -name RxSwift.xcframework -type d | head -1)" "$here/deps/"

# Realm publishes one zip with a folder of XCFrameworks per Xcode version.
curl -fsSL -o "$out/download/realm.zip" \
  "https://github.com/realm/realm-swift/releases/download/v$realm/realm-swift-$realm.zip"
unzip -q "$out/download/realm.zip" -d "$out/download/realm"
echo "Realm builds available:"
find "$out/download/realm" -maxdepth 4 -name RealmSwift.xcframework -type d | sort
realm_dir=""
for candidate in "$xcode" "${xcode%.*}" "${xcode%%.*}"; do
  realm_dir=$(find "$out/download/realm" -maxdepth 4 -type d -path "*/$candidate/RealmSwift.xcframework" | head -1)
  [ -n "$realm_dir" ] && break
done
if [ -z "$realm_dir" ]; then
  echo "::error::No Realm XCFrameworks built with Xcode $xcode in realm-swift $realm"
  exit 1
fi
realm_dir=$(dirname "$realm_dir")
echo "Using Realm XCFrameworks from $realm_dir"
cp -R "$realm_dir/Realm.xcframework" "$realm_dir/RealmSwift.xcframework" "$here/deps/"

cd "$here"
xcodegen generate --quiet

args=()
for destination in iOS "iOS Simulator" macOS tvOS "tvOS Simulator" watchOS "watchOS Simulator"; do
  archive="$out/archives/${destination// /-}.xcarchive"
  xcodebuild archive \
    -project RxRealm.xcodeproj -scheme RxRealm \
    -destination "generic/platform=$destination" \
    -archivePath "$archive" \
    -quiet
  args+=(-archive "$archive" -framework RxRealm.framework)
done

xcodebuild -create-xcframework "${args[@]}" -output "$out/RxRealm-XCFrameworks/RxRealm.xcframework"
cp -R deps/RxSwift.xcframework deps/Realm.xcframework deps/RealmSwift.xcframework "$out/RxRealm-XCFrameworks/"
cat > "$out/RxRealm-XCFrameworks/README.md" <<README
# RxRealm $RXREALM_VERSION XCFrameworks

Built with Xcode $xcode against RxSwift $rxswift and RealmSwift $realm.
Add all four XCFrameworks to your target and embed them. Use these exact
versions of RxSwift and Realm; other versions are not binary compatible.
README

cd "$out"
ditto -c -k --keepParent RxRealm-XCFrameworks RxRealm-XCFrameworks.zip
shasum -a 256 RxRealm-XCFrameworks.zip | tee RxRealm-XCFrameworks.zip.sha256
