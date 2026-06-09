#!/usr/bin/env bash
# Enable Google Account Sync on Chromium (Linux, including ARM64 / snap builds).
#
# Two ways to run:
#   1) Interactive (it asks for the 3 values):
#        bash setup-chromium-sync.sh
#   2) Non-interactive / curl-friendly (paste the 3 values inline):
#        GOOGLE_API_KEY=AIza... \
#        GOOGLE_DEFAULT_CLIENT_ID=...apps.googleusercontent.com \
#        GOOGLE_DEFAULT_CLIENT_SECRET=GOCSPX-... \
#        bash <(curl -fsSL https://raw.githubusercontent.com/clover1417/chromium-google-sync/main/setup-chromium-sync.sh)
#
# Get the 3 values from https://console.cloud.google.com (see README).
set -euo pipefail

echo "== Chromium <-> Google account sync setup =="

API_KEY="${GOOGLE_API_KEY:-}"
CLIENT_ID="${GOOGLE_DEFAULT_CLIENT_ID:-}"
CLIENT_SECRET="${GOOGLE_DEFAULT_CLIENT_SECRET:-}"

# Prompt only if a value was not supplied via environment.
[ -z "$API_KEY" ]       && read -rp "API key (AIza...): "                         API_KEY
[ -z "$CLIENT_ID" ]     && read -rp "Client ID (...apps.googleusercontent.com): " CLIENT_ID
[ -z "$CLIENT_SECRET" ] && read -rp "Client secret (GOCSPX-...): "                CLIENT_SECRET

if [ -z "$API_KEY" ] || [ -z "$CLIENT_ID" ] || [ -z "$CLIENT_SECRET" ]; then
  echo "ERROR: all three values are required." >&2
  exit 1
fi

CONF_DIR="$HOME/.config/environment.d"
CONF="$CONF_DIR/50-chrome-sync.conf"
mkdir -p "$CONF_DIR"
umask 077
cat > "$CONF" <<EOF
# Chromium <-> Google account sync credentials (auto-generated; keep private).
GOOGLE_API_KEY=$API_KEY
GOOGLE_DEFAULT_CLIENT_ID=$CLIENT_ID
GOOGLE_DEFAULT_CLIENT_SECRET=$CLIENT_SECRET
EOF
chmod 600 "$CONF"

echo
echo "Wrote $CONF  (chmod 600)"
echo
echo "Test RIGHT NOW (no logout needed):"
echo "  pkill -f chromium 2>/dev/null; env \$(grep -v '^#' \"$CONF\" | xargs) chromium &"
echo
echo "Make it permanent: log out and back in, then verify with:"
echo "  printenv | grep -i google"
echo
echo "Finally, in Chromium:  Settings -> Turn on sync -> sign in."
echo "(Google can take up to ~30 min to start syncing the first time.)"
