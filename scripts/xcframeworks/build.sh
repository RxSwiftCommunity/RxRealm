#!/usr/bin/env bash
# Builds RxRealm.xcframework against the prebuilt RxSwift and Realm
# XCFrameworks for the versions pinned in Package.resolved, and zips all four
# into build/xcframeworks/RxRealm-XCFrameworks.zip.
#
# Usage: scripts/xcframeworks/build.sh [version]   (macOS with Xcode, xcodegen and gh)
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

# Download the release asset of $1 at tag $2 whose name matches the regex $3.
download() {
  local repo=$1 tag=$2 pattern=$3 dest=$4 name
  echo "Assets of $repo $tag:"
  gh api "repos/$repo/releases/tags/$tag" --jq '.assets[].name' | sed 's/^/  /'
  name=$(gh api "repos/$repo/releases/tags/$tag" --jq '.assets[].name' | grep -E "$pattern" | head -1)
  if [ -z "$name" ]; then
    echo "::error::No asset matching $pattern in $repo $tag"
    exit 1
  fi
  echo "Downloading $name"
  gh release download "$tag" --repo "$repo" --pattern "$name" --output "$dest"
}

destinations=(iOS "iOS Simulator" macOS tvOS "tvOS Simulator" watchOS "watchOS Simulator")

# Archive scheme $2 of project $1 for every destination and combine the
# framework $3 into $4.
build_xcframework() {
  local project=$1 scheme=$2 framework=$3 output=$4 args=() archive
  for destination in "${destinations[@]}"; do
    archive="$out/archives/$scheme-${destination// /-}.xcarchive"
    xcodebuild archive \
      -project "$project" -scheme "$scheme" \
      -destination "generic/platform=$destination" \
      -archivePath "$archive" \
      SKIP_INSTALL=NO BUILD_LIBRARY_FOR_DISTRIBUTION=YES CODE_SIGNING_ALLOWED=NO \
      -quiet
    args+=(-archive "$archive" -framework "$framework")
  done
  xcodebuild -create-xcframework "${args[@]}" -output "$output"
}

# Realm publishes one zip with a folder of XCFrameworks per Xcode version.
download realm/realm-swift "v$realm" "^realm-swift-$realm\\.zip$" "$out/download/realm.zip"
unzip -q "$out/download/realm.zip" -d "$out/download/realm"
echo "Realm builds available:"
find "$out/download/realm" -maxdepth 4 -name RealmSwift.xcframework -type d | sort
# Realm's Swift frameworks only work with the exact Xcode they were built with,
# so switch to the newest installed Xcode that has a matching Realm build.
realm_dir=""
for app in $(ls -d /Applications/Xcode_*.app 2>/dev/null | sort -t_ -k2 -V -r); do
  v=$(basename "$app" .app); v=${v#Xcode_}
  for candidate in "$v" "${v%.*}" "${v%%.*}"; do
    realm_dir=$(find "$out/download/realm" -maxdepth 4 -type d -path "*/$candidate/RealmSwift.xcframework" | head -1)
    if [ -n "$realm_dir" ]; then
      export DEVELOPER_DIR="$app/Contents/Developer"
      xcode=$v
      break 2
    fi
  done
done
if [ -z "$realm_dir" ]; then
  echo "::error::No installed Xcode matches a Realm build in realm-swift $realm"
  ls -d /Applications/Xcode_*.app
  exit 1
fi
echo "Using Xcode $xcode ($DEVELOPER_DIR)"
realm_dir=$(dirname "$realm_dir")
echo "Using Realm XCFrameworks from $realm_dir"
# The Objective-C Realm.xcframework isn't tied to an Xcode version, so it may
# sit outside the per-Xcode folder.
realm_objc="$realm_dir/Realm.xcframework"
[ -d "$realm_objc" ] || realm_objc=$(find "$out/download/realm" -maxdepth 4 -type d -name Realm.xcframework | head -1)
echo "Using $realm_objc"
cp -R "$realm_objc" "$realm_dir/RealmSwift.xcframework" "$here/deps/"


# RxSwift doesn't publish XCFrameworks, so build it from its own project.
git clone --quiet --depth 1 --branch "$rxswift" https://github.com/ReactiveX/RxSwift.git "$out/download/RxSwift"
build_xcframework "$out/download/RxSwift/Rx.xcodeproj" RxSwift RxSwift.framework "$here/deps/RxSwift.xcframework"

cd "$here"
xcodegen generate --quiet

build_xcframework RxRealm.xcodeproj RxRealm RxRealm.framework "$out/RxRealm-XCFrameworks/RxRealm.xcframework"
cp -R deps/RxSwift.xcframework deps/Realm.xcframework deps/RealmSwift.xcframework "$out/RxRealm-XCFrameworks/"
cat > "$out/RxRealm-XCFrameworks/README.md" <<README
# RxRealm $RXREALM_VERSION XCFrameworks

Built with Xcode $xcode against RxSwift $rxswift and RealmSwift $realm.
Add all four XCFrameworks to your target and embed them. Use these exact
versions of RxSwift and Realm; other versions are not binary compatible.
README

# Show what shipped, and fail if RxSwift or Realm got compiled into RxRealm
# instead of being linked as separate frameworks.
for xcf in "$out"/RxRealm-XCFrameworks/*.xcframework; do
  echo "$(basename "$xcf"): $(ls "$xcf" | grep -v Info.plist | tr '\n' ' ')"
done
binary=$(find "$out/RxRealm-XCFrameworks/RxRealm.xcframework" -path '*ios-arm64/RxRealm.framework/RxRealm' | head -1)
otool -L "$binary"
for dep in RxSwift Realm RealmSwift; do
  otool -L "$binary" | grep -q "@rpath/$dep.framework/$dep" || { echo "::error::RxRealm doesn't link $dep.framework"; exit 1; }
done
if nm -gU "$binary" | grep -qE '\$s7RxSwift10ObservableCMn$'; then
  echo "::error::RxRealm contains RxSwift symbols"; exit 1
fi
find "$out/RxRealm-XCFrameworks/RxRealm.xcframework" -name '*.swiftinterface' | sed "s|$out/||"

cd "$out"
ditto -c -k --keepParent RxRealm-XCFrameworks RxRealm-XCFrameworks.zip
shasum -a 256 RxRealm-XCFrameworks.zip | tee RxRealm-XCFrameworks.zip.sha256
