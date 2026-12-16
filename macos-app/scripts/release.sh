#!/bin/bash
# Developer ID build + notarization for personal distribution (no App Store).
# Usage: ./scripts/release.sh [check|build|notarize]
# One-time setup: create a "Developer ID Application" certificate in Xcode → Settings → Accounts,
# then: xcrun notarytool store-credentials <HUMANOIT_NOTARY_PROFILE from .env>
set -euo pipefail
cd "$(dirname "$0")/.."
. ./scripts/load-env.sh

MODE="${1:-check}"
PROFILE="$HUMANOIT_NOTARY_PROFILE"
ARCHIVE="build-release/Humanoit.xcarchive"
APP="$ARCHIVE/Products/Applications/Humanoit.app"

check() {
	if ! security find-identity -v -p codesigning | grep -q "Developer ID Application"; then
		echo "✗ No Developer ID Application certificate. Create one in Xcode → Settings → Accounts → Manage Certificates." >&2
		return 1
	fi
	if ! xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
		echo "✗ No notarytool profile '$PROFILE'. Run: xcrun notarytool store-credentials $PROFILE" >&2
		return 1
	fi
	echo "✓ Ready to build and notarize"
}

build() {
	./scripts/generate-project.sh
	# Manual Developer ID signing during archive, so embed-resources.sh signs the Node helper
	# with the same identity. Xcode's export step would re-sign it and drop its JIT entitlements.
	xcodebuild -project Humanoit.xcodeproj -scheme Humanoit -configuration Release \
		-archivePath "$ARCHIVE" archive \
		CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Developer ID Application" \
		DEVELOPMENT_TEAM="$HUMANOIT_TEAM_ID" PROVISIONING_PROFILE_SPECIFIER=""
	codesign --verify --deep --strict --verbose=2 "$APP"
}

notarize() {
	ditto -c -k --keepParent "$APP" build-release/Humanoit-submit.zip
	xcrun notarytool submit build-release/Humanoit-submit.zip --keychain-profile "$PROFILE" --wait
	xcrun stapler staple "$APP"
	spctl -a -vv "$APP"
	ditto -c -k --keepParent "$APP" build-release/Humanoit.zip
	echo "✓ Notarized: build-release/Humanoit.zip"
}

case "$MODE" in
	check) check ;;
	build) check && build ;;
	notarize) check && build && notarize ;;
	*) echo "Usage: $0 [check|build|notarize]" >&2; exit 1 ;;
esac
