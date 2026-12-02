#!/bin/bash
# Notarizes a Developer-ID-signed Undertone.app with Apple and staples the ticket.
#
#   scripts/org_notarize.sh <Undertone.app> [keychain-profile]   (default profile: undertone-notary)
#
# The profile is created once with: xcrun notarytool store-credentials undertone-notary --apple-id … --team-id …
set -euo pipefail
APP="$1"
PROFILE="${2:-undertone-notary}"
[ -d "$APP/Contents" ] || { echo "Keine App: $APP" >&2; exit 1; }
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
ZIP="$WORK/Undertone-notarize.zip"
ditto -c -k --keepParent --norsrc --noextattr --noqtn "$APP" "$ZIP"
echo "Notarisierung bei Apple ($(du -h "$ZIP" | cut -f1)) …"
OUT="$WORK/result.json"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait --output-format json > "$OUT"
STATUS=$(/usr/bin/python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get("status",""))' "$OUT")
ID=$(/usr/bin/python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get("id",""))' "$OUT")
echo "Notarisierung $ID: $STATUS"
if [ "$STATUS" != "Accepted" ]; then
    xcrun notarytool log "$ID" --keychain-profile "$PROFILE" >&2 || true
    exit 1
fi
# Right after acceptance Apple's ticket service sometimes is not ready yet: retry stapling.
for attempt in 1 2 3 4 5; do
    if xcrun stapler staple "$APP" && xcrun stapler validate "$APP"; then break; fi
    [ "$attempt" = 5 ] && { echo "Stapeln fehlgeschlagen" >&2; exit 1; }
    echo "Stapeln noch nicht möglich, neuer Versuch in 30 s …"; sleep 30
done
spctl --assess --type execute --verbose=2 "$APP"
