#!/bin/sh
# Writes Config/Local.xcconfig from .env (both gitignored), then generates Humanoit.xcodeproj.
# Re-run after editing .env.
set -eu
cd "$(dirname "$0")/.."
. ./scripts/load-env.sh
mkdir -p Config
cat > Config/Local.xcconfig <<EOF
// Generated from .env by scripts/generate-project.sh. Do not edit or commit.
HUMANOIT_TEAM_ID = $HUMANOIT_TEAM_ID
HUMANOIT_BUNDLE_ID = $HUMANOIT_BUNDLE_ID
EOF
xcodegen generate
