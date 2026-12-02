#!/bin/bash
# One-time setup so GitHub can sign releases with the same certificate as every earlier release (the in-app updater
# refuses updates signed any other way). After this, merging a PR that bumps the version publishes it.
#
# 1. Open Keychain Access → login → My Certificates, right-click "Notch Island Dev" → Export "Notch Island Dev"…
#    Save it as a .p12 file and choose a password.
# 2. Run: ./scripts/setup-release-signing.sh ~/Desktop/Notch\ Island\ Dev.p12
# 3. Delete the .p12 file.
#
# The certificate and password are stored as encrypted secrets (NOTCHY_SIGNING_P12 and NOTCHY_SIGNING_PASSWORD) in a
# "release" environment that only the main branch can use, so other branches, other workflows and pull requests
# can't read them. Safe to run again: it updates the environment and secrets, and removes old repository-wide copies.
set -euo pipefail

P12="${1:?Usage: $0 path/to/certificate.p12}"
[ -f "$P12" ] || { echo "Can't find $P12" >&2; exit 1; }

read -rsp "Password you chose when exporting: " PASS
echo

# Check the file and password before uploading anything.
CHECK="$(mktemp -d)/check.keychain-db"
security create-keychain -p check "$CHECK" >/dev/null
trap 'security delete-keychain "$CHECK" 2>/dev/null || true' EXIT
if ! security import "$P12" -k "$CHECK" -P "$PASS" >/dev/null 2>&1; then
  echo "That password doesn't open $P12. Try again." >&2
  exit 1
fi
if ! security find-identity -p codesigning "$CHECK" | grep -q '"Notch Island Dev"'; then
  echo "$P12 doesn't contain the Notch Island Dev certificate. Export that one from Keychain Access." >&2
  exit 1
fi

# A "release" environment that only the main branch can deploy to.
gh api -X PUT "repos/{owner}/{repo}/environments/release" --input - >/dev/null <<'JSON'
{"deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}
JSON
POLICIES_URL="repos/{owner}/{repo}/environments/release/deployment-branch-policies"
# Remove any other branch or tag rule (say, "preview"), so only main can ever read the signing secrets.
POLICIES=$(gh api --paginate "$POLICIES_URL?per_page=100" --jq '.branch_policies[] | "\(.id)\t\(.type)\t\(.name)"')
HAS_MAIN=false
while IFS=$'\t' read -r ID TYPE NAME; do
  [ -n "$ID" ] || continue
  if [ "$TYPE" = "branch" ] && [ "$NAME" = "main" ]; then
    HAS_MAIN=true
  else
    echo "Removing the release environment's \"$NAME\" ($TYPE) rule, so only main can use it."
    gh api -X DELETE "$POLICIES_URL/$ID" >/dev/null
  fi
done <<< "$POLICIES"
if [ "$HAS_MAIN" = false ]; then
  gh api -X POST "$POLICIES_URL" -f name=main -f type=branch >/dev/null
fi

base64 -i "$P12" | gh secret set NOTCHY_SIGNING_P12 --env release
printf %s "$PASS" | gh secret set NOTCHY_SIGNING_PASSWORD --env release

# Remove repository-wide copies from earlier versions of this script; any workflow could read those.
REPO_SECRETS=$(gh secret list --json name --jq '.[].name')
for NAME in NOTCHY_SIGNING_P12 NOTCHY_SIGNING_PASSWORD; do
  if grep -qx "$NAME" <<< "$REPO_SECRETS"; then
    if ! gh secret delete "$NAME"; then
      echo "Couldn't remove the old repository-wide $NAME secret, so other branches could still read it." >&2
      echo "Delete it in GitHub → Settings → Secrets and variables → Actions, or run this script again." >&2
      exit 1
    fi
  fi
done

echo "Done. GitHub can now sign releases (only from main). Delete $P12."
