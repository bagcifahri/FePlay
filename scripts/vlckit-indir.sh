#!/bin/bash
# VLCKit'i Vendor klasörüne indirir. Dosyanın özeti, VideoLAN'ın CocoaPods kaydındaki değerdir.
set -euo pipefail

SURUM="MobileVLCKit-3.7.5-a213fd11-6de05adc"
OZET="a76f7a6cfcde4209b56f943e6e18400659d8a7a93ff482f8b1d059468d11e6be"

cd "$(dirname "$0")/.."
[ -d Vendor/MobileVLCKit.xcframework ] && exit 0

GECICI=$(mktemp -d)
trap 'rm -rf "$GECICI"' EXIT
curl -fsSL --retry 5 --retry-delay 5 -o "$GECICI/paket.tar.xz" \
  "https://download.videolan.org/pub/cocoapods/prod/$SURUM.tar.xz"
echo "$OZET  $GECICI/paket.tar.xz" | shasum -a 256 -c -
tar -xf "$GECICI/paket.tar.xz" -C "$GECICI"
mkdir -p Vendor
mv "$GECICI/MobileVLCKit-binary/MobileVLCKit.xcframework" Vendor/
