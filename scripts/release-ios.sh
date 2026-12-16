#!/usr/bin/env bash
# Managed by splieth/repo-manager, don't edit.
#
# Releases an iOS app:
#
#   scripts/release-ios.sh testflight   archive, sign, upload to App Store Connect
#   scripts/release-ios.sh appstore     the same, then submit that build for review
#
# With `DEPLOY = scripts/release-ios.sh $(STAGE)` in project.mk, `make deploy
# STAGE=...` runs it: in CI for every version tag (see ci.yml), or by hand on
# a Mac.
#
# From the environment:
#   ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8
#       An App Store Connect API key; ASC_KEY_P8 is the text of the .p8 file.
#       CI needs it. Without it Xcode uses the account signed in on this Mac.
#   APPLE_TEAM_ID   the team that signs, if the project doesn't name one
#   IOS_SCHEME      the scheme to archive (default: the project's name)
#   VERSION         the marketing version (default: X.Y.Z of the tag vX.Y.Z
#                   being built, otherwise what the project says)
#   BUILD_NUMBER    default: the UTC time to the minute, which only ever grows
set -euo pipefail

stage=${1:-}
case "$stage" in
  testflight | appstore) ;;
  *)
    echo "usage: $0 testflight|appstore" >&2
    exit 2
    ;;
esac

if [ "$stage" = appstore ] && ! command -v fastlane >/dev/null; then
  echo "submitting for review needs fastlane (brew install fastlane)" >&2
  exit 1
fi

# The project is XcodeGen's to write where there is a project.yml.
if [ -f project.yml ]; then
  xcodegen generate --quiet
fi
project=$(find . -maxdepth 1 -name '*.xcodeproj' | sort | head -1)
if [ -z "$project" ]; then
  echo "no Xcode project in $(pwd)" >&2
  exit 1
fi
scheme=${IOS_SCHEME:-$(basename "$project" .xcodeproj)}

tag=""
if [ "${GITHUB_REF_TYPE:-}" = tag ]; then
  tag=${GITHUB_REF_NAME:-}
elif [ -z "${GITHUB_ACTIONS:-}" ]; then
  tag=$(git describe --tags --exact-match 2>/dev/null || true)
fi
version=${VERSION:-}
if [ -z "$version" ] && [[ $tag =~ ^v([0-9]+(\.[0-9]+){0,2}) ]]; then
  version=${BASH_REMATCH[1]}
fi
build=${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

auth=()
if [ -n "${ASC_KEY_ID:-}" ] && [ -n "${ASC_ISSUER_ID:-}" ] && [ -n "${ASC_KEY_P8:-}" ]; then
  key="$work/AuthKey_$ASC_KEY_ID.p8"
  (umask 077 && printf '%s\n' "$ASC_KEY_P8" >"$key")
  auth=(-authenticationKeyPath "$key" -authenticationKeyID "$ASC_KEY_ID"
    -authenticationKeyIssuerID "$ASC_ISSUER_ID")
elif [ -n "${GITHUB_ACTIONS:-}" ]; then
  echo "missing secrets: ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8" >&2
  exit 1
fi

settings=(CODE_SIGN_STYLE=Automatic "CURRENT_PROJECT_VERSION=$build")
if [ -n "$version" ]; then
  settings+=("MARKETING_VERSION=$version")
fi
if [ -n "${APPLE_TEAM_ID:-}" ]; then
  settings+=("DEVELOPMENT_TEAM=$APPLE_TEAM_ID")
fi

archive="$work/app.xcarchive"
echo "Archiving $scheme (version ${version:-as in the project}, build $build)"
xcodebuild archive \
  -project "$project" -scheme "$scheme" -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$archive" \
  -allowProvisioningUpdates ${auth[@]+"${auth[@]}"} \
  "${settings[@]}" -quiet

# What was really built, whatever the project made of the settings above.
property() {
  /usr/libexec/PlistBuddy -c "Print :ApplicationProperties:$1" "$archive/Info.plist"
}
bundle=$(property CFBundleIdentifier)
version=$(property CFBundleShortVersionString)
build=$(property CFBundleVersion)

options="$work/ExportOptions.plist"
cat >"$options" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
</dict>
</plist>
PLIST
if [ -n "${APPLE_TEAM_ID:-}" ]; then
  /usr/libexec/PlistBuddy -c "Add :teamID string $APPLE_TEAM_ID" "$options"
fi

echo "Uploading $bundle $version ($build) to App Store Connect"
xcodebuild -exportArchive \
  -archivePath "$archive" -exportOptionsPlist "$options" -exportPath "$work/export" \
  -allowProvisioningUpdates ${auth[@]+"${auth[@]}"} -quiet

if [ "$stage" = testflight ]; then
  echo "Uploaded. The build shows up in TestFlight once Apple has processed it."
  exit 0
fi

# App Store: fastlane waits until Apple has processed the newest build of this
# version (the one just uploaded), attaches it and submits it. Texts,
# screenshots and the release itself stay with App Store Connect.
submit=(deliver
  --app_identifier "$bundle" --app_version "$version"
  --skip_binary_upload true --skip_screenshots true --skip_metadata true
  --submit_for_review true --automatic_release false
  --run_precheck_before_submit false --force true)
if [ ${#auth[@]} -gt 0 ]; then
  # Base64 keeps the key's line breaks out of the JSON.
  cat >"$work/asc.json" <<JSON
{"key_id": "$ASC_KEY_ID", "issuer_id": "$ASC_ISSUER_ID",
 "key": "$(base64 <"$key" | tr -d '\n')", "is_key_content_base64": true}
JSON
  submit+=(--api_key_path "$work/asc.json")
fi
echo "Submitting $bundle $version ($build) for review"
# Without a Deliverfile or metadata folder deliver asks whether to set one
# up, which fails in CI. An empty Deliverfile in the work folder says no.
touch "$work/Deliverfile"
(cd "$work" && fastlane "${submit[@]}")
