#!/usr/bin/env bash
# Build an Apple Silicon (arm64) macOS binary from a crate. Needs Xcode CLT only.
# Wraps it in a .app bundle (icon, Info.plist) and zips that for distribution.
# The published artifact is the `.app` zip. There is no in-app Mach-O swap.
#
# Optional signing / notarization when Apple credentials are present:
#   MACOS_CODESIGN_IDENTITY   e.g. "Developer ID Application: …"
#   MACOS_NOTARY_PROFILE      notarytool keychain profile (from `xcrun notarytool store-credentials`)
# Without those env vars the .app is ad-hoc signed (fine for local / internal RC).
#
# Usage: scripts/build-macos.sh [crate-dir, default crates/app] [binary-or-example-name, default: the crate's only binary]
set -euo pipefail
repoRoot="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
crateDir="$(realpath "${1:-$repoRoot/crates/app}")"
binaryName="${2:-}"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$repoRoot/target}"
# Keep in sync with .cargo/config.toml. macOS 14 is the minimum: screen and
# window sharing use SCContentSharingPicker. Info.plist's LSMinimumSystemVersion uses it.
deploymentTarget="${MACOSX_DEPLOYMENT_TARGET:-14.0}"
case "$deploymentTarget" in
  *.*.*) deploymentTarget="${deploymentTarget%.0}" ;;
  *.*) ;;
  *) deploymentTarget="$deploymentTarget.0" ;;
esac
deploymentMajor="${deploymentTarget%%.*}"
if ! [[ "$deploymentMajor" =~ ^[0-9]+$ ]] || [ "$deploymentMajor" -lt 14 ]; then
  echo "error: MACOSX_DEPLOYMENT_TARGET=$deploymentTarget, the app needs macOS 14.0 or later" >&2
  exit 1
fi
export MACOSX_DEPLOYMENT_TARGET="$deploymentTarget"
export PATH="$HOME/.cargo/bin:$PATH"
entitlements="$repoRoot/scripts/macos/RustyTeams.entitlements"
target="aarch64-apple-darwin"

rustup target add "$target" >/dev/null

version="$(sed -n 's/^version = "\(.*\)"/\1/p' "$repoRoot/Cargo.toml" | head -1)"

buildArguments=(build --release)
slicePathInTarget="release"
if [ -n "$binaryName" ] && [ -f "$crateDir/examples/$binaryName.rs" ]; then
  buildArguments+=(--example "$binaryName")
  slicePathInTarget="release/examples"
elif [ -n "$binaryName" ]; then
  buildArguments+=(--bin "$binaryName")
fi

# TEAMS_RELEASE_TAG enables the in-app update checker. Use the caller-supplied
# value, or derive a tag from the crate version + date+time so multiple builds
# on the same day each get a unique, correctly-ordered tag (YYYYMMDD.HHMM).
releaseTag="${TEAMS_RELEASE_TAG:-v${version}-$(date +%Y%m%d.%H%M)}"
(cd "$crateDir" && TEAMS_RELEASE_TAG="$releaseTag" cargo "${buildArguments[@]}" --target "$target")

sliceDirectory="$CARGO_TARGET_DIR/$target/$slicePathInTarget"
if [ -n "$binaryName" ]; then
  output="$sliceDirectory/$binaryName"
else
  candidates=("$sliceDirectory"/*)
  [ "${#candidates[@]}" -eq 1 ] && [ -f "${candidates[0]}" ] ||
    { echo "more than one binary in $sliceDirectory, pass the name" >&2; exit 1; }
  output="${candidates[0]}"
fi

minos="$(vtool -arch arm64 -show-build "$output" | awk '$1 == "minos" { print $2 }')"
if [ "$minos" != "$MACOSX_DEPLOYMENT_TARGET" ]; then
  echo "error: arm64 binary targets macOS ${minos:-unknown}, expected $MACOSX_DEPLOYMENT_TARGET" >&2
  exit 1
fi

outputDirectory="$CARGO_TARGET_DIR/$target/release"
mkdir -p "$outputDirectory"

# Wrap the binary in a .app so Finder and the Dock treat it as an application:
# double-clickable, with the icon, and with the camera / microphone / screen
# permission prompts (macOS keys those off the bundle, not a bare binary).
app="$outputDirectory/Rusty Teams.app"
binary="$(basename "$output")"
version="$(sed -n 's/^version = "\(.*\)"/\1/p' "$repoRoot/Cargo.toml" | head -1)"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$output" "$app/Contents/MacOS/$binary"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>Rusty Teams</string>
    <key>CFBundleDisplayName</key>
    <string>Rusty Teams</string>
    <key>CFBundleIdentifier</key>
    <string>org.rusty-teams.teams</string>
    <key>CFBundleExecutable</key>
    <string>$binary</string>
    <key>CFBundleIconFile</key>
    <string>icon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$version</string>
    <key>CFBundleVersion</key>
    <string>$version</string>
    <key>LSMinimumSystemVersion</key>
    <string>$MACOSX_DEPLOYMENT_TARGET</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>org.rusty-teams.teams.msteams</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>msteams</string>
                <string>web+msteams</string>
            </array>
        </dict>
    </array>
    <key>NSMicrophoneUsageDescription</key>
    <string>Rusty Teams uses your microphone for calls.</string>
    <key>NSCameraUsageDescription</key>
    <string>Rusty Teams uses your camera for video calls.</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>Rusty Teams shares your screen in meetings.</string>
</dict>
</plist>
PLIST

# The same icon the Windows exe embeds (assets/icon/app.rc); iconutil compiles
# whatever sizes the set has, all downscaled from the 1024px original with the
# margin Apple's icon grid expects (the other platforms get it edge to edge).
iconset="$(mktemp -d)/teams.iconset"
mkdir -p "$iconset"
png="$repoRoot/crates/app/assets/icon/teams-rust-macos-1024.png"
for size in 16 32 64 128 256 512 1024; do
  sips -z "$size" "$size" "$png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
done
cp "$iconset/icon_32x32.png" "$iconset/icon_16x16@2x.png"
cp "$iconset/icon_64x64.png" "$iconset/icon_32x32@2x.png"
cp "$iconset/icon_256x256.png" "$iconset/icon_128x128@2x.png"
cp "$iconset/icon_512x512.png" "$iconset/icon_256x256@2x.png"
mv "$iconset/icon_1024x1024.png" "$iconset/icon_512x512@2x.png"
iconutil -c icns "$iconset" -o "$app/Contents/Resources/icon.icns"

# Developer ID signing when a certificate is configured in the build environment;
# otherwise ad-hoc sign the bundle so the CodeDirectory is bound to Info.plist
# (CFBundleIdentifier) instead of leaving the arm64 binary linker-signed (which
# breaks TCC matching on Apple Silicon).
if [ -n "${MACOS_CODESIGN_IDENTITY:-}" ]; then
  echo "codesign with $MACOS_CODESIGN_IDENTITY"
  codesign --force --options runtime --timestamp \
    --entitlements "$entitlements" \
    --sign "$MACOS_CODESIGN_IDENTITY" \
    "$app/Contents/MacOS/$binary"
  codesign --force --options runtime --timestamp \
    --entitlements "$entitlements" \
    --sign "$MACOS_CODESIGN_IDENTITY" \
    "$app"
  codesign --verify --deep --strict --verbose=2 "$app"
else
  echo "codesign ad-hoc (-)"
  codesign --force --sign - "$app"
  codesign --verify --deep --strict --verbose=2 "$app"
fi

# Write an install helper that strips the macOS quarantine xattr, which
# Gatekeeper adds to anything downloaded from the internet.
installScript="$outputDirectory/install-rusty-teams.sh"
cat > "$installScript" <<'SCRIPT'
#!/usr/bin/env bash
# Run once after downloading: removes the macOS Gatekeeper quarantine flag so
# you can open Rusty Teams.app without an "unverified developer" block.
# Optional: pass --install to also copy the app to /Applications.
set -euo pipefail
dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
app="$dir/Rusty Teams.app"
if [ ! -d "$app" ]; then
  echo "error: 'Rusty Teams.app' not found next to this script" >&2
  exit 1
fi
echo "Removing quarantine from Rusty Teams.app …"
xattr -dr com.apple.quarantine "$app" 2>/dev/null || true
if [ "${1:-}" = "--install" ]; then
  dest=/Applications
  [ -w "$dest" ] || dest="$HOME/Applications"
  mkdir -p "$dest"
  rm -rf "$dest/Rusty Teams.app"
  cp -R "$app" "$dest/"
  echo "Installed to $dest/Rusty Teams.app"
else
  echo "Done. Double-click Rusty Teams.app to open, or re-run with --install to copy to /Applications."
fi
SCRIPT
chmod +x "$installScript"
# ditto keeps the bundle intact (plain zip would not); then add the helper.
ditto -c -k --keepParent "$app" "$outputDirectory/teams-macos.zip"
(cd "$outputDirectory" && zip -g teams-macos.zip install-rusty-teams.sh)
rm "$installScript"

if [ -n "${MACOS_CODESIGN_IDENTITY:-}" ] && [ -n "${MACOS_NOTARY_PROFILE:-}" ]; then
  echo "notarize with profile $MACOS_NOTARY_PROFILE"
  xcrun notarytool submit "$outputDirectory/teams-macos.zip" \
    --keychain-profile "$MACOS_NOTARY_PROFILE" \
    --wait
  xcrun stapler staple "$app"
  # Re-zip after staple so the published .app zip carries the notarization ticket.
  # Regenerate the install helper and include it again.
  cat > "$installScript" <<'SCRIPT'
#!/usr/bin/env bash
# Notarized build: Gatekeeper should accept it without xattr, but this script
# can still remove quarantine if needed. Pass --install to copy to /Applications.
set -euo pipefail
dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
app="$dir/Rusty Teams.app"
[ -d "$app" ] || { echo "error: 'Rusty Teams.app' not found"; exit 1; }
xattr -dr com.apple.quarantine "$app" 2>/dev/null || true
if [ "${1:-}" = "--install" ]; then
  dest=/Applications; [ -w "$dest" ] || dest="$HOME/Applications"
  mkdir -p "$dest"; rm -rf "$dest/Rusty Teams.app"; cp -R "$app" "$dest/"
  echo "Installed to $dest/Rusty Teams.app"
else
  echo "Done."; fi
SCRIPT
  chmod +x "$installScript"
  ditto -c -k --keepParent "$app" "$outputDirectory/teams-macos.zip"
  (cd "$outputDirectory" && zip -g teams-macos.zip install-rusty-teams.sh)
  rm "$installScript"
fi

file "$output"
ls -la "$output" "$app/Contents/MacOS/$binary" \
  "$outputDirectory/teams-macos.zip"
