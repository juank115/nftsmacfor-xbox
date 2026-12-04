#!/bin/zsh
# Compila NfsT.app (universal) y genera dist/NfsT.dmg
set -euo pipefail
cd "${0:A:h}"
VERSION=2.0
[[ -x vendor/mkntfs ]] || ./scripts/build-mkntfs.sh
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/NfsT"

rm -rf dist
APP=dist/NfsT.app
RES="$APP/Contents/Resources"
mkdir -p "$APP/Contents/MacOS" "$RES" dist/dmg/.background
cp "$BIN" "$APP/Contents/MacOS/NfsT"
cp vendor/mkntfs vendor/COPYING-ntfs-3g.txt vendor/ORIGEN-mkntfs.txt "$RES/"
python3 -I scripts/localize.py "$RES"
swift scripts/icon.swift dist/NfsT.iconset
iconutil -c icns dist/NfsT.iconset -o "$RES/NfsT.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>NfsT</string>
<key>CFBundleIdentifier</key><string>local.nfst.app</string>
<key>CFBundleExecutable</key><string>NfsT</string>
<key>CFBundleIconFile</key><string>NfsT</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>2</string>
<key>CFBundleDevelopmentRegion</key><string>es</string>
<key>CFBundleLocalizations</key><array><string>es</string><string>en</string></array>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSRemovableVolumesUsageDescription</key><string>NfsT necesita preparar y copiar archivos en tus USB.</string>
</dict></plist>
PLIST
codesign --force --sign - "$RES/mkntfs"
codesign --force --sign - "$APP"

cp -R "$APP" dist/dmg/
ln -s /Applications dist/dmg/Applications
swift scripts/dmg-background.swift dist/dmg/.background/fondo.png
hdiutil create -volname NfsT -srcfolder dist/dmg -fs HFS+ -ov -format UDRW dist/rw.dmg
MOUNT="$(hdiutil attach dist/rw.dmg -noautoopen | grep -o '/Volumes/.*')"
# Disposición de la ventana; si Finder no lo permite, el DMG queda simple.
perl -e 'alarm 60; exec @ARGV' osascript - "${MOUNT:t}" <<'OSA' || echo "AVISO: no se pudo aplicar el diseño del DMG"
on run argv
  tell application "Finder"
    tell disk (item 1 of argv)
      open
      set current view of container window to icon view
      set toolbar visible of container window to false
      set statusbar visible of container window to false
      set bounds of container window to {200, 120, 800, 548}
      set opts to icon view options of container window
      set arrangement of opts to not arranged
      set icon size of opts to 110
      set background picture of opts to file ".background:fondo.png"
      set position of item "NfsT.app" of container window to {160, 190}
      set position of item "Applications" of container window to {440, 190}
      update without registering applications
      delay 2
      close
    end tell
  end tell
end run
OSA
sync
hdiutil detach "$MOUNT"
hdiutil convert dist/rw.dmg -format UDZO -o dist/NfsT.dmg
rm -rf dist/rw.dmg dist/dmg dist/NfsT.iconset
echo "Listo: $PWD/dist/NfsT.dmg"
