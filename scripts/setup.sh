#!/bin/sh
# Tải scrcpy-server đúng phiên bản và kiểm tra SHA-256.
# Khi nâng cấp: đổi VERSION, SHA256 ở đây VÀ ScrcpyServer.version trong ScrcpySession.swift.
set -eu
VERSION=5.2
SHA256=24c077cb675b72adfa759e9d46a561585201a999fba172e196de85c71aae7e56
cd "$(dirname "$0")/.."
mkdir -p Vendor
curl -fL "https://github.com/Genymobile/scrcpy/releases/download/v$VERSION/scrcpy-server-v$VERSION" -o Vendor/scrcpy-server.tmp
if ! echo "$SHA256  Vendor/scrcpy-server.tmp" | shasum -a 256 -c -; then
  rm -f Vendor/scrcpy-server.tmp
  echo "SHA-256 mismatch, aborted." >&2
  exit 1
fi
mv Vendor/scrcpy-server.tmp Vendor/scrcpy-server
if ! command -v adb >/dev/null && [ ! -x "$HOME/Library/Android/sdk/platform-tools/adb" ]; then
  echo "adb not found. Install it with: brew install android-platform-tools"
fi
echo "Done. Run the app with: swift run DroidMirror"
