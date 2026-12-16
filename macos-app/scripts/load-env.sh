#!/bin/sh
# Sourced by the other scripts: loads macos-app/.env and validates the required settings.
ENV_FILE="$(cd "$(dirname "$0")/.." && pwd)/.env"
if [ ! -f "$ENV_FILE" ]; then
	echo "✗ Missing $ENV_FILE. Copy .env.sample to .env and fill it in." >&2
	exit 1
fi
set -a
. "$ENV_FILE"
set +a
if ! printf '%s' "${HUMANOIT_TEAM_ID:-}" | grep -Eq '^[A-Z0-9]{10}$'; then
	echo "✗ HUMANOIT_TEAM_ID in .env must be your 10-character Apple Team ID." >&2
	exit 1
fi
if ! printf '%s' "${HUMANOIT_BUNDLE_ID:-}" | grep -Eq '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$'; then
	echo "✗ HUMANOIT_BUNDLE_ID in .env must be a reverse-DNS identifier, e.g. com.example.humanoit." >&2
	exit 1
fi
HUMANOIT_NOTARY_PROFILE="${HUMANOIT_NOTARY_PROFILE:-humanoit-notary}"
