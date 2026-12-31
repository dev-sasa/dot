#!/bin/bash
# Erzeugt build/Dot-<Version>.pkg (Installer mit Willkommens-/Abschlussseite, installiert nach /Applications)
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${VERSION:-1.0.0}"
./scripts/build.sh
mkdir -p build/pkgroot build/resources
cp -R build/Dot.app build/pkgroot/
pkgbuild --root build/pkgroot --install-location /Applications \
         --identifier dev.bysasa.dot.pkg --version "$VERSION" \
         --scripts scripts/pkg build/Dot-component.pkg
cp -R scripts/installer/de.lproj scripts/installer/en.lproj scripts/installer/license.txt build/resources/
swiftc -O Tools/makebackground.swift -o build/makebackground
build/makebackground build/resources/background.png
productbuild --distribution scripts/installer/distribution.xml --resources build/resources \
             --package-path build "build/Dot-$VERSION.pkg"
rm -rf build/pkgroot build/Dot-component.pkg build/resources build/makebackground
echo "Fertig: build/Dot-$VERSION.pkg"
