#!/bin/bash
# Build an app for personal use with your own configured Apple development team.
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then
  echo "This build requires macOS and Xcode." >&2
  exit 1
fi
if [[ ! -f Local.xcconfig ]]; then
  echo "Run ./setup.sh YOUR_TEAM_ID first." >&2
  exit 1
fi
command -v xcodegen >/dev/null || { echo "Install XcodeGen first."; exit 1; }
xcodegen generate
xcodebuild -project TriliumTodo.xcodeproj -scheme TriliumTodo \
  -configuration Release -destination 'platform=macOS' \
  -derivedDataPath "$PWD/build" -allowProvisioningUpdates build
app="$PWD/build/Build/Products/Release/Trilium Widget.app"
test -d "$app/Contents/PlugIns/TriliumTodoWidget.appex"
codesign --verify --deep --strict "$app"
mkdir -p dist
# ditto preserves the app bundle and signing metadata.
# A fresh directory avoids retaining stale files from older builds.
temp="$(mktemp -d "$PWD/dist/.build.XXXXXX")"
trap 'rm -rf "$temp"' EXIT
ditto "$app" "$temp/Trilium Widget.app"
codesign --verify --deep --strict "$temp/Trilium Widget.app"
rm -rf "$PWD/dist/Trilium Widget.app"
mv "$temp/Trilium Widget.app" "$PWD/dist/"
echo "Local app: $PWD/dist/Trilium Widget.app"
echo "Development-signed for local use; not a notarized public release."
