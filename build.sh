#!/bin/zsh
# Buduje aplikację i składa bundle build/BarGauge.app
set -e
cd "$(dirname "$0")"
# ./build.sh [install] [release|debug] – "install" also copies the app to /Applications
INSTALL=0
if [ "$1" = "install" ]; then INSTALL=1; shift; fi
CONFIG=${1:-release}
# Identyfikator zespołu z certyfikatu (OU) – wstawiany do reguł podpisu SMJobBless
TEAMID="NOTEAM"
if [ -n "$CODESIGN_IDENTITY" ]; then
  TEAMID=$(security find-certificate -c "$CODESIGN_IDENTITY" -p 2>/dev/null | openssl x509 -noout -subject 2>/dev/null | sed -n 's/.*OU=\([A-Z0-9]*\).*/\1/p')
  [ -z "$TEAMID" ] && TEAMID="NOTEAM"
fi
# --- wersjonowanie: MAJOR.MINOR.PATCH.BUILD, numer kompilacji rośnie przy każdym budowaniu
VERSION_FILE="Resources/Version.config"
source "$VERSION_FILE"
if [ "$NO_BUMP" != "1" ]; then
  BUILD=$((BUILD + 1))
  cat > "$VERSION_FILE" <<EOV
# Wersja aplikacji. MAJOR/MINOR/PATCH zmieniamy ręcznie,
# BUILD jest inkrementowany automatycznie przy każdym budowaniu (build.sh).
MAJOR=$MAJOR
MINOR=$MINOR
PATCH=$PATCH
BUILD=$BUILD
EOV
fi
SHORT_VERSION="$MAJOR.$MINOR.$PATCH"
FULL_VERSION="$SHORT_VERSION.$BUILD"
BUILD_DATE=$(date "+%Y-%m-%d %H:%M")
echo "Wersja: $FULL_VERSION"

mkdir -p Resources/gen Sources/HelperKit
# Wygenerowana stała wersji – widzi ją aplikacja i pomocnik (wspólny moduł HelperKit)
cat > Sources/HelperKit/Version.swift <<EOV
// Version.swift - PLIK GENEROWANY przez build.sh, nie edytować ręcznie.
import Foundation

public enum AppVersion {
    public static let major = $MAJOR
    public static let minor = $MINOR
    public static let patch = $PATCH
    public static let build = $BUILD
    /// „1.1.0” – wersja widoczna dla użytkownika
    public static let short = "$SHORT_VERSION"
    /// „1.1.0.123” – wersja z numerem kompilacji
    public static let full = "$FULL_VERSION"
    public static let buildDate = "$BUILD_DATE"
}
EOV
sed -e "s/@TEAMID@/$TEAMID/g" -e "s/@SHORT_VERSION@/$SHORT_VERSION/g" -e "s/@BUILD@/$BUILD/g" Resources/Helper-Info.plist.in > Resources/gen/Helper-Info.plist
sed -e "s/@TEAMID@/$TEAMID/g" -e "s/@SHORT_VERSION@/$SHORT_VERSION/g" -e "s/@BUILD@/$BUILD/g" Resources/Info.plist.in > Resources/gen/Info.plist
# Fail once, with the original compiler diagnostics; never package a stale executable.
swift build -c "$CONFIG"
BIN=$(swift build -c "$CONFIG" --show-bin-path)
"$BIN/LocalizationTool" validate --catalog Sources/App/Localization
APP="build/BarGauge.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# SwiftPM products keep the upstream names, which keeps merges from Vitals simple
cp "$BIN/Vitals" "$APP/Contents/MacOS/BarGauge"
cp "$BIN/VitalsHelper" "$APP/Contents/MacOS/BarGaugeHelper"
mkdir -p "$APP/Contents/Library/LaunchDaemons" "$APP/Contents/Library/LaunchServices"
cp Resources/io.github.nateemma.bargauge.helper.plist "$APP/Contents/Library/LaunchDaemons/"
# SMJobBless: pomocnik pod nazwą etykiety w Contents/Library/LaunchServices
cp "$BIN/VitalsHelper" "$APP/Contents/Library/LaunchServices/io.github.nateemma.bargauge.helper"
cp Resources/gen/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp -R "$BIN/Vitals_Vitals.bundle" "$APP/Contents/Resources/"
"$BIN/LocalizationTool" package --catalog Sources/App/Localization --app "$APP"
# Podpis: ustaw CODESIGN_IDENTITY="Apple Development: Imię Nazwisko (TEAMID)" aby pomocnik w tle (SMAppService) mógł być zatwierdzony.
# Bez certyfikatu pakiet dostaje podpis ad-hoc (aplikacja działa, ale macOS odrzuci rejestrację LaunchDaemon).
ID="${CODESIGN_IDENTITY:--}"
codesign --force --options runtime --sign "$ID" --identifier io.github.nateemma.bargauge.helper "$APP/Contents/MacOS/BarGaugeHelper"
codesign --force --options runtime --sign "$ID" --identifier io.github.nateemma.bargauge.helper "$APP/Contents/Library/LaunchServices/io.github.nateemma.bargauge.helper"
codesign --force --options runtime --sign "$ID" --identifier io.github.nateemma.bargauge "$APP"
[ "$ID" = "-" ] && echo "Podpis ad-hoc (brak CODESIGN_IDENTITY) – pomocnik w tle wymaga certyfikatu Apple Development." || echo "Podpisano: $ID"
echo "Gotowe: $APP ($FULL_VERSION)"
if [ "$INSTALL" = "1" ]; then
  DEST="/Applications/BarGauge.app"
  # Quit a running copy, replace the bundle whole (ditto keeps the signature intact), relaunch
  if pgrep -x BarGauge >/dev/null; then
    osascript -e 'quit app id "io.github.nateemma.bargauge"' >/dev/null 2>&1 || true
    for i in {1..50}; do pgrep -x BarGauge >/dev/null || break; sleep 0.2; done
    pgrep -x BarGauge >/dev/null && { echo "BarGauge is still running – quit it and retry." >&2; exit 1; }
  fi
  rm -rf "$DEST"
  ditto "$APP" "$DEST"
  # Drop the build copy, otherwise Launchpad and Spotlight list BarGauge twice
  LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  "$LSREGISTER" -u "$PWD/$APP" || true
  rm -rf "$APP"
  open "$DEST"
  echo "Zainstalowano: $DEST"
fi
