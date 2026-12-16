#!/bin/sh
# Xcode post-build step: copy staged resources into the bundle and sign the Node helper.
# Xcode's own CodeSign step runs after this and seals the bundle, including Contents/Helpers.
set -eu
BUILD="$SRCROOT/build"
APP="$TARGET_BUILD_DIR/$WRAPPER_NAME"
RES="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"

rm -rf "$RES/editor" "$RES/repo" "$RES/server"
/usr/bin/ditto "$BUILD/editor" "$RES/editor"
/usr/bin/ditto "$BUILD/repo" "$RES/repo"
mkdir -p "$RES/server"
for module in app-server gate router static native-files; do
	/usr/bin/ditto "$SRCROOT/server/$module.mjs" "$RES/server/$module.mjs"
done

mkdir -p "$APP/Contents/Helpers"
/usr/bin/ditto "$BUILD/helpers/node" "$APP/Contents/Helpers/node"

IDENTITY="${EXPANDED_CODE_SIGN_IDENTITY:--}"
TIMESTAMP="--timestamp=none"
if [ "$CONFIGURATION" = "Release" ]; then TIMESTAMP="--timestamp"; fi
/usr/bin/codesign --force --options runtime $TIMESTAMP \
	--entitlements "$SRCROOT/Resources/Node.entitlements" \
	--sign "$IDENTITY" "$APP/Contents/Helpers/node"
