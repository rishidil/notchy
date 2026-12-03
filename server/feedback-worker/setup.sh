#!/bin/bash
# One-time setup of Notchy's feedback server on Cloudflare's free plan: ./server/feedback-worker/setup.sh
# Safe to run again: it reuses the database and repo if they already exist.
#
# You need: a free Cloudflare account, Node.js 20+, and the GitHub CLI (gh) signed in as the repo owner.
# Nothing here costs money: Workers (100,000 requests a day) and D1 (5 GB) are on the free plan, and there's no R2.
set -euo pipefail
cd "$(dirname "$0")"
W="npx --yes wrangler@4"
REPO=$(sed -n 's/^FEEDBACK_REPO = "\(.*\)"/\1/p' wrangler.toml)

for tool in node npx gh openssl; do command -v "$tool" >/dev/null || { echo "Install $tool first." >&2; exit 1; }; done

echo "1/6  Signing in to Cloudflare (a browser window opens)…"
$W whoami >/dev/null 2>&1 || $W login

echo "2/6  Database…"
ID=$($W d1 list --json 2>/dev/null | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{try{const db=JSON.parse(s).find(d=>d.name==="notchy-feedback");console.log(db?db.uuid:"")}catch{console.log("")}})')
if [ -z "$ID" ]; then
  ID=$($W d1 create notchy-feedback | grep -Eo '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' | head -1)
fi
[ -n "$ID" ] || { echo "Couldn't create the database. Run: $W d1 create notchy-feedback" >&2; exit 1; }
sed -i.bak "s/^database_id = \".*\"/database_id = \"$ID\"/" wrangler.toml && rm -f wrangler.toml.bak
$W d1 execute notchy-feedback --remote --file schema.sql >/dev/null
echo "     notchy-feedback ($ID) is ready."

echo "3/6  Private feedback repo $REPO…"
gh repo view "$REPO" >/dev/null 2>&1 || gh repo create "$REPO" --private --add-readme \
  --description "Bug reports and ideas from Notchy's Developer mode (filed automatically)" >/dev/null
gh label create from-notchy --repo "$REPO" --color D97757 --description "Sent from Notchy" --force >/dev/null
gh label create bug --repo "$REPO" --color d73a4a --force >/dev/null
gh label create enhancement --repo "$REPO" --color a2eeef --force >/dev/null
echo "     $REPO is ready (private)."

echo "4/6  Deploying the server…"
URL=$($W deploy 2>&1 | grep -Eo 'https://[a-z0-9.-]+\.workers\.dev' | head -1)

echo "5/6  Secrets (typed here, stored only in Cloudflare)…"
cat <<EOF
     Create a GitHub token that can only file issues in $REPO:
       1. Open https://github.com/settings/personal-access-tokens/new
       2. Name: notchy-feedback. Expiration: 1 year.
       3. Repository access: Only select repositories → $REPO
       4. Permissions → Repository: Issues = Read and write, Contents = Read and write
       5. Generate, copy it, and paste it below.
EOF
$W secret put GITHUB_TOKEN
echo "     Now choose a password for the dashboard (a few random words works well)."
$W secret put ADMIN_PASSWORD
openssl rand -hex 32 | $W secret put RATE_SALT >/dev/null

echo "6/6  Done."
echo
echo "     Server:     ${URL:-https://notchy-feedback.<your-subdomain>.workers.dev}"
echo "     Dashboard:  ${URL:-…}/dashboard  (any user name + the dashboard password)"
echo "     Notchy sends reports and stats to this address (it goes into the app with the reports update)."
