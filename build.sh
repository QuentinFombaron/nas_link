#!/bin/bash
# Compile NASLink.app (Apple Silicon + Intel) sans Xcode,
# avec les seuls outils en ligne de commande d'Apple.
set -euo pipefail

cd "$(dirname "$0")"
APP_NAME="NASLink"
BUNDLE_ID="fr.naslink.app"
VERSION="$(tr -d '[:space:]' < VERSION)"
# Numéro de build : nombre de commits Git s'il y en a, sinon 1.
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
MIN_MACOS="14.0"
# Icône : AppIcon (dossier, par défaut) ou AppIcon-v1 (boîtier NAS). Ex. : ICON=AppIcon-v1 ./build.sh
ICON="${ICON:-AppIcon}"
BUILD_DIR="build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"

if ! xcode-select -p >/dev/null 2>&1; then
  echo "Les outils de développement Apple sont nécessaires."
  echo "Une fenêtre va s'ouvrir : cliquez sur Installer, puis relancez ce script."
  xcode-select --install
  exit 1
fi

if [ ! -f Sources/LicensePublicKey.swift ]; then
  echo "La clé de licence n'est pas encore préparée. Lancez d'abord :"
  echo "  xcrun swift outils/licence.swift init"
  exit 1
fi

SIGN_P12="$HOME/Library/Application Support/NASLink-Licences/signature-code.p12"
SIGN_PASS_FILE="$HOME/Library/Application Support/NASLink-Licences/signature-code.motdepasse"
if [ ! -f "$SIGN_P12" ] || [ ! -f "$SIGN_PASS_FILE" ]; then
  echo "Le certificat de signature n'est pas encore créé. Lancez d'abord :"
  echo "  ./outils/certificat.sh"
  exit 1
fi

SDK="$(xcrun --show-sdk-path --sdk macosx)"
rm -rf "$BUILD_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

compile() {
  local arch="$1"
  echo "Compilation pour ${arch}…"
  xcrun swiftc \
    -swift-version 5 -O -parse-as-library \
    -target "$arch-apple-macos$MIN_MACOS" \
    -sdk "$SDK" \
    -framework SwiftUI -framework AppKit -framework Security -framework ServiceManagement -framework CryptoKit -framework IOKit \
    Sources/*.swift \
    -o "$BUILD_DIR/$APP_NAME-$arch"
}

compile arm64
compile x86_64
lipo -create "$BUILD_DIR/$APP_NAME-arm64" "$BUILD_DIR/$APP_NAME-x86_64" \
  -output "$APP_DIR/Contents/MacOS/$APP_NAME"
rm "$BUILD_DIR/$APP_NAME-arm64" "$BUILD_DIR/$APP_NAME-x86_64"

cp "Resources/${ICON}.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"

cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>fr</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>© 2026 Quentin Fombaron EI. Tous droits réservés.</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

echo "Signature…"
# Le certificat est chargé dans un trousseau temporaire, supprimé juste après :
# le trousseau de session n'est jamais modifié.
SIGN_DIR="$(mktemp -d)"
SIGN_KEYCHAIN="$SIGN_DIR/signature.keychain-db"
SIGN_KEYCHAIN_PASS="$(openssl rand -hex 16)"
cleanup_signing() {
  security delete-keychain "$SIGN_KEYCHAIN" 2>/dev/null || true
  rm -rf "$SIGN_DIR"
}
trap cleanup_signing EXIT
security create-keychain -p "$SIGN_KEYCHAIN_PASS" "$SIGN_KEYCHAIN"
security set-keychain-settings "$SIGN_KEYCHAIN"
security unlock-keychain -p "$SIGN_KEYCHAIN_PASS" "$SIGN_KEYCHAIN"
security import "$SIGN_P12" -k "$SIGN_KEYCHAIN" -P "$(cat "$SIGN_PASS_FILE")" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$SIGN_KEYCHAIN_PASS" "$SIGN_KEYCHAIN" >/dev/null
SIGN_ID="$(security find-certificate -a -Z "$SIGN_KEYCHAIN" | awk '/SHA-1 hash:/ { print $3; exit }')"
codesign --force --deep --keychain "$SIGN_KEYCHAIN" --sign "$SIGN_ID" "$APP_DIR"
cleanup_signing
trap - EXIT

echo "Création de l'archive…"
(cd "$BUILD_DIR" && ditto -c -k --keepParent "$APP_NAME.app" "$APP_NAME.zip")

echo ""
echo "Terminé : NASLink $VERSION (build $BUILD_NUMBER)"
echo "  Application : $APP_DIR"
echo "  Archive à transmettre : $BUILD_DIR/$APP_NAME.zip"
if [ -z "${NO_OPEN:-}" ]; then open "$BUILD_DIR"; fi
