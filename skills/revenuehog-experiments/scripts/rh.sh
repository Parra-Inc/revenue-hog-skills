#!/bin/bash
# RevenueHog device-flow auth + API helper.
#
# Sign a terminal in without a browser of its own (OAuth 2.0 device
# authorization grant, RFC 8628), cache the session token, and call the
# dashboard API with it. curl and python3 only, both present on macOS and any
# Linux box that can run a build.
#
#   rh.sh login              start the device flow, wait for approval
#   rh.sh whoami             who the cached token belongs to
#   rh.sh logout             forget the cached token
#   rh.sh apps               id + bundle id for every app in the workspace
#   rh.sh get  <path>        GET  an API path, pretty-printed
#   rh.sh put  <path> <json> PUT  a JSON body (reads stdin when json is "-")
#   rh.sh post <path> <json> POST a JSON body (reads stdin when json is "-")
#
# The token is an ordinary session token: it expires like a session and can be
# revoked by logging out of the dashboard. It is NOT an API key, so never paste
# it into a config file, a CI secret, or a commit.

set -euo pipefail

RH_API="${RH_API:-https://revenuehog.dev}"
RH_CLIENT_ID="${RH_CLIENT_ID:-claude-code}"
RH_HOME="${RH_HOME:-$HOME/.revenuehog}"
TOKEN_FILE="$RH_HOME/token.json"

die() { printf '%s\n' "$*" >&2; exit 1; }

need() { command -v "$1" >/dev/null 2>&1 || die "$1 is required but not installed."; }
need curl
need python3

# Read one top-level string field out of a JSON document on stdin. Absent or
# non-string reads as empty, so callers can test with [ -z ].
json_field() {
  python3 -c '
import json, sys
try:
    doc = json.load(sys.stdin)
except Exception:
    sys.exit(0)
value = doc.get(sys.argv[1]) if isinstance(doc, dict) else None
if value is not None and not isinstance(value, (dict, list)):
    print(value)
' "$1"
}

save_token() {
  mkdir -p "$RH_HOME"
  chmod 700 "$RH_HOME"
  # Written via a 600 temp file so the token is never briefly world-readable.
  local tmp
  tmp="$(mktemp "$RH_HOME/.token.XXXXXX")"
  chmod 600 "$tmp"
  printf '%s' "$1" > "$tmp"
  mv "$tmp" "$TOKEN_FILE"
}

read_token() {
  [ -f "$TOKEN_FILE" ] || return 1
  json_field access_token < "$TOKEN_FILE"
}

require_token() {
  local token
  token="$(read_token || true)"
  [ -n "$token" ] || die "Not signed in. Run: $0 login"
  printf '%s' "$token"
}

cmd_login() {
  local start
  start="$(curl -fsS -X POST "$RH_API/api/auth/device/code" \
    -H 'content-type: application/json' \
    -d "{\"client_id\":\"$RH_CLIENT_ID\"}")" \
    || die "Couldn't start the device flow against $RH_API."

  local device_code user_code verify interval expires
  device_code="$(printf '%s' "$start" | json_field device_code)"
  user_code="$(printf '%s' "$start" | json_field user_code)"
  verify="$(printf '%s' "$start" | json_field verification_uri_complete)"
  interval="$(printf '%s' "$start" | json_field interval)"
  expires="$(printf '%s' "$start" | json_field expires_in)"
  [ -n "$device_code" ] || die "No device code in the response: $start"
  [ -n "$interval" ] || interval=5

  # Grouped the way it is read aloud, and the way the approval page formats it.
  local pretty="$user_code"
  if [ "${#user_code}" -eq 8 ]; then
    pretty="${user_code:0:4}-${user_code:4:4}"
  fi

  cat >&2 <<EOF

  Approve this terminal in your browser:

    $verify

  Code: $pretty
  Expires in $(( ${expires:-900} / 60 )) minutes. Waiting…

EOF

  local deadline=$(( $(date +%s) + ${expires:-900} ))
  while [ "$(date +%s)" -lt "$deadline" ]; do
    sleep "$interval"
    local body status
    body="$(curl -sS -o - -w '\n%{http_code}' -X POST "$RH_API/api/auth/device/token" \
      -H 'content-type: application/json' \
      -d "{\"grant_type\":\"urn:ietf:params:oauth:grant-type:device_code\",\"device_code\":\"$device_code\",\"client_id\":\"$RH_CLIENT_ID\"}")"
    status="$(printf '%s' "$body" | tail -n1)"
    body="$(printf '%s' "$body" | sed '$d')"

    if [ "$status" = "200" ]; then
      save_token "$body"
      printf 'Signed in. Token cached at %s\n' "$TOKEN_FILE" >&2
      cmd_whoami
      return 0
    fi

    case "$(printf '%s' "$body" | json_field error)" in
      authorization_pending) ;;                      # not approved yet, keep waiting
      slow_down) interval=$(( interval + 5 )) ;;     # RFC 8628 says back off, so back off
      access_denied) die "Approval was denied in the browser." ;;
      expired_token) die "The code expired. Run login again." ;;
      *) die "Device token exchange failed: $body" ;;
    esac
  done
  die "Timed out waiting for approval."
}

cmd_logout() {
  rm -f "$TOKEN_FILE"
  printf 'Token forgotten. The session itself stays valid until it expires or you log out of the dashboard.\n' >&2
}

api() {
  local method="$1" path="$2" data="${3:-}"
  local token; token="$(require_token)"
  local args=(-sS -o - -w '\n%{http_code}' -X "$method" "$RH_API$path"
              -H "authorization: Bearer $token" -H 'content-type: application/json')
  if [ -n "$data" ]; then
    if [ "$data" = "-" ]; then data="$(cat)"; fi
    args+=(-d "$data")
  fi

  local out status
  out="$(curl "${args[@]}")"
  status="$(printf '%s' "$out" | tail -n1)"
  out="$(printf '%s' "$out" | sed '$d')"

  if [ "$status" = "401" ]; then
    die "Token rejected (401). It expired or the session was revoked. Run: $0 login"
  fi
  printf '%s' "$out" | python3 -m json.tool 2>/dev/null || printf '%s\n' "$out"
  # A non-2xx is the caller's problem to see, not something to swallow.
  case "$status" in 2*) return 0 ;; *) return 1 ;; esac
}

cmd_whoami() {
  api GET /api/mobile/me
}

# Printed as "<appId>  <bundleId>  <name>": the appId is what every paywall call
# takes, and the bundle id is what a local project can actually be matched on.
APPS_FORMATTER='
import json, sys
doc = json.load(sys.stdin)
apps = doc.get("apps", [])
if not apps:
    print("No apps in this workspace yet.")
for a in apps:
    bundle = a.get("bundleId") or "(no bundle id)"
    name = a.get("storeName") or a.get("name") or ""
    print("{}  {:<40} {}".format(a["id"], bundle, name))
'

cmd_apps() {
  # status=all so an app still in review is visible; the default is live only.
  api GET '/api/mobile/apps-overview?status=all' | python3 -c "$APPS_FORMATTER"
}

case "${1:-}" in
  login) cmd_login ;;
  logout) cmd_logout ;;
  whoami) cmd_whoami ;;
  apps) cmd_apps ;;
  get) shift; [ $# -ge 1 ] || die "usage: $0 get <path>"; api GET "$1" ;;
  put) shift; [ $# -ge 2 ] || die "usage: $0 put <path> <json|->"; api PUT "$1" "$2" ;;
  post) shift; [ $# -ge 2 ] || die "usage: $0 post <path> <json|->"; api POST "$1" "$2" ;;
  *) awk 'NR>1 && /^#/ { sub(/^# ?/, ""); print; next } NR>1 { exit }' "$0"; exit 1 ;;
esac
