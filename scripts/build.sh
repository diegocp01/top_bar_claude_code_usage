#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Claude Code Usage Menu Bar"
BUNDLE_ID="com.local.claude-code-usage-menu-bar"
VERSION="${VERSION:-0.1.0}"
OUT_DIR="${OUT_DIR:-$ROOT_DIR/.build/release}"
APP_DIR="$OUT_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
BINARY="$MACOS_DIR/ClaudeCodeUsageMenuBar"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$ROOT_DIR/.build/module-cache"

env CLANG_MODULE_CACHE_PATH="$ROOT_DIR/.build/module-cache" \
  clang "$ROOT_DIR/Sources/ClaudeCodeUsageMenuBar/main.m" \
  -arch arm64 -arch x86_64 \
  -mmacosx-version-min=13.0 \
  -fobjc-arc \
  -framework Cocoa \
  -framework ServiceManagement \
  -O2 \
  -o "$BINARY"

if [[ -f /Applications/Claude.app/Contents/Resources/electron.icns ]]; then
  cp /Applications/Claude.app/Contents/Resources/electron.icns "$RESOURCES_DIR/AppIcon.icns"
fi

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>ClaudeCodeUsageMenuBar</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>$APP_NAME</string>
  <key>CFBundleDisplayName</key>
  <string>$APP_NAME</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>$VERSION</string>
  <key>CFBundleVersion</key>
  <string>$VERSION</string>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.developer-tools</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
PLIST

# Record where this build came from, for Check for Updates.
GIT_COMMIT="$(git -C "$ROOT_DIR" rev-parse HEAD 2>/dev/null || true)"
plutil -insert ClaudeUsageGitCommit -string "$GIT_COMMIT" "$CONTENTS_DIR/Info.plist"
plutil -insert ClaudeUsageSourceRepo -string "$ROOT_DIR" "$CONTENTS_DIR/Info.plist"

xattr -cr "$APP_DIR" 2>/dev/null || true
find "$APP_DIR" -name '.DS_Store' -delete 2>/dev/null || true
# Sign with a real identity when one exists, else ad-hoc. Keychain access does not
# depend on this: the app goes through /usr/bin/security, which the credentials
# item already trusts. Prefer $CODESIGN_IDENTITY, else the first available
# code-signing identity that Apple has not revoked. `find-identity -v` still lists
# revoked certificates, and macOS blocks apps signed with one as malware.
is_revoked() {
  local pem result
  pem="$(mktemp)"
  security find-certificate -a -Z -p 2>/dev/null \
    | awk -v want="$1" '/^SHA-1 hash:/ { hit = ($3 == want) } hit && /^-----BEGIN/ { p = 1 } p { print } /^-----END/ { p = 0 }' >"$pem"
  result="$(security verify-cert -c "$pem" -p codeSign -R ocsp 2>&1 || true)"
  rm -f "$pem"
  [[ "$result" == *CERT_REVOKED* ]]
}
if [ -z "${CODESIGN_IDENTITY:-}" ]; then
  CODESIGN_IDENTITY=""
  while read -r hash; do
    if is_revoked "$hash"; then
      echo "note: skipping revoked signing certificate $hash" >&2
    else
      CODESIGN_IDENTITY="$hash"
      break
    fi
  done < <(security find-identity -v -p codesigning 2>/dev/null \
    | sed -n 's/^ *[0-9]*) \([0-9A-F]\{40\}\) .*/\1/p')
fi
if [ -z "$CODESIGN_IDENTITY" ]; then
  echo "note: no code-signing identity found; signing ad-hoc" >&2
  CODESIGN_IDENTITY="-"
fi
codesign --force --deep --sign "$CODESIGN_IDENTITY" --options runtime "$APP_DIR" >/dev/null
xattr -cr "$APP_DIR" 2>/dev/null || true

echo "$APP_DIR"
