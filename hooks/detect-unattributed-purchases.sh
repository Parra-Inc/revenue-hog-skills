#!/bin/bash
# SessionStart hook for the revenuehog-integration plugin.
#
# Prints a short context note when the current project contains in-app
# purchase code but no RevenueHog attribution, so Claude knows the
# /revenuehog-integration skill is relevant here. Prints NOTHING (and exits 0)
# in every other case: a hook that talks when it has nothing to say is worse
# than no hook.
#
# Standalone by design: no dependency on any other plugin, skill, or repo
# layout. Detection uses `git grep` (fast, respects .gitignore); non-git
# projects fall back to manifest files only, so a giant untracked tree never
# makes session start slow.
#
# Opt-out: create a `.revenuehog-ignore` file at the project root.

set -u
dir="${CLAUDE_PROJECT_DIR:-$PWD}"
cd "$dir" 2>/dev/null || exit 0

# Explicit per-project opt-out.
[ -e .revenuehog-ignore ] && exit 0

in_git_repo() { git rev-parse --is-inside-work-tree >/dev/null 2>&1; }

# Search tracked files only; -I skips binaries. Never fails the hook.
tracked_match() {
  git grep -I -l -E "$1" -- "${2:-.}" >/dev/null 2>&1
}

if in_git_repo; then
  # Already integrated (SDK import, raw endpoint calls, or the ignore-worthy
  # case of RevenueHog's own repos)? Stay silent.
  if tracked_match 'RevenueHog|revenuehog\.dev|/api/sdk/v1/'; then
    exit 0
  fi
  # Purchase signals across the three platforms this skill covers.
  purchases=""
  tracked_match 'import StoreKit|SKPaymentQueue|Transaction\.updates' && purchases="StoreKit"
  if [ -z "$purchases" ]; then
    tracked_match 'react-native-iap|expo-in-app-purchases|react-native-purchases' && purchases="react-native-iap"
  fi
  if [ -z "$purchases" ]; then
    tracked_match 'com\.android\.billingclient|BillingClient' && purchases="Play Billing"
  fi
  [ -z "$purchases" ] && exit 0
else
  # No git index to lean on: only cheap manifest checks, no tree walks.
  purchases=""
  for pj in package.json app/package.json apps/*/package.json; do
    [ -f "$pj" ] || continue
    if grep -q -E 'react-native-iap|expo-in-app-purchases|react-native-purchases' "$pj" 2>/dev/null; then
      if ! grep -q revenuehog "$pj" 2>/dev/null; then
        purchases="react-native-iap"
      fi
      break
    fi
  done
  [ -z "$purchases" ] && exit 0
fi

cat <<NOTE
This project contains in-app purchase code ($purchases) but no RevenueHog
attribution. The revenuehog-integration skill can wire it: keyless (App
Attest on iOS), links purchases to the developer's own user ids, moves the
paywall's product IDs out of the code, never breaks a purchase flow. If the
user works on this app's purchase, user, or analytics code this session,
suggest running /revenuehog-integration once.
Do not repeat the suggestion if they decline; they can silence this notice
permanently by creating a .revenuehog-ignore file at the project root.
NOTE
exit 0
