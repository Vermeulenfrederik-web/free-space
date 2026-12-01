#!/bin/bash
# Bouwt Free Space.app. Gebruik: open Terminal in deze map en typ  bash build.sh
cd "$(dirname "$0")"
LOG="$PWD/build.log"
exec > >(tee "$LOG") 2>&1
echo "Bouwen gestart: $(date)"
sw_vers 2>/dev/null | tr '\n' ' '; echo
SDK="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null)"
if [ -z "$SDK" ]; then
  echo "FOUT: geen macOS SDK gevonden. Installeer de Command Line Tools: xcode-select --install"
  echo "BUILD MISLUKT"; exit 1
fi
xcrun swiftc --version 2>&1 | head -1
rm -rf build && mkdir -p build
echo "Compileren..."
# Apple Silicon (M1 en nieuwer) en Intel: allebei bouwen en samenvoegen
if ! xcrun swiftc -O -swift-version 5 -target arm64-apple-macos12.0 -sdk "$SDK" Sources/*.swift -o build/fs-arm64; then
  echo "BUILD MISLUKT"; exit 1
fi
if xcrun swiftc -O -swift-version 5 -target x86_64-apple-macos12.0 -sdk "$SDK" Sources/*.swift -o build/fs-x86_64 2>/dev/null; then
  lipo -create build/fs-arm64 build/fs-x86_64 -output build/Schijfcatalogus
else
  echo "(Intel-versie overgeslagen, alleen Apple Silicon)"; cp build/fs-arm64 build/Schijfcatalogus
fi
APP="build/Free Space.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/Schijfcatalogus "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
# de catalogus-server (Python): naast de app, of uit de add-on-map in de repository
if [ -d server ]; then SRV=server; else SRV=../free_space/app; fi
cp -R "$SRV" "$APP/Contents/Resources/server"
rm -rf "$APP/Contents/Resources/server/__pycache__"
# icoon
ICONSET="build/AppIcon.iconset"; mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/icon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null 2>&1
  d=$((s*2)); sips -z $d $d Resources/icon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null 2>&1
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null || echo "(icoon overgeslagen)"
codesign --force --deep --sign - "$APP" 2>&1
echo "BUILD OK: $PWD/$APP"
echo "Openen met:  open \"$PWD/$APP\""
