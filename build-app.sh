#!/bin/zsh
# Assemble Frappe.app à partir de Sources/Frappe/main.swift, signée en local (certificat « Tray local », sinon ad hoc).
# --install la copie dans /Applications et la relance.
set -e
cd -- "${0:A:h}"
APP="build/Frappe.app"
CONTENTS="$APP/Contents"

rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
swift build -c release --product Frappe
cp .build/release/Frappe "$CONTENTS/MacOS/Frappe"
rm -rf build/AppIcon.iconset
swift Tools/make-icon.swift build/AppIcon.iconset
iconutil -c icns -o "$CONTENTS/Resources/AppIcon.icns" build/AppIcon.iconset

cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Frappe</string>
<key>CFBundleDisplayName</key><string>Frappe</string>
<key>CFBundleIdentifier</key><string>local.frappe</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleExecutable</key><string>Frappe</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>14.4</string>
</dict></plist>
PLIST

# Avec le certificat « Tray local » (Tools/make-certificate.sh de Tray), l'autorisation d'écouter le clavier
# survit aux recompilations sans qu'un programme du même identifiant puisse la reprendre. Sans lui, elle est à
# redonner à chaque fois.
CERT="$(security find-certificate -c "Tray local" -Z 2>/dev/null | awk '/SHA-1/ {print $NF}')"
if [[ -n "$CERT" ]]; then
  codesign --force --sign "$CERT" --identifier local.frappe \
    -r="designated => identifier \"local.frappe\" and certificate leaf = H\"$CERT\"" "$APP"
else
  codesign --force --sign - --identifier local.frappe "$APP"
fi
echo "$APP prête"

if [[ "$1" == "--install" ]]; then
  pkill -x Frappe && sleep 1 || true
  rm -rf /Applications/Frappe.app
  cp -R "$APP" /Applications/
  open /Applications/Frappe.app
  echo "Installée dans /Applications et lancée"
fi
