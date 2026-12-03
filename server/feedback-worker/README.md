# Notchy feedback server

Receives anonymous stats and bug reports from Notchy's **Developer mode** (Settings → Developer). It's a Cloudflare
Worker with a D1 database, and it runs on Cloudflare's **free plan**: no card, no R2.

| Endpoint | What it does |
| --- | --- |
| `POST /v1/stats` | One day of anonymous stats from a member, saved once per member per day |
| `POST /v1/report` | A bug report or feature idea, filed as an issue in the private `rishidil/notchy-feedback` repo |
| `GET /dashboard` | Charts and recent reports, behind the dashboard password (any user name) |

## Set it up (once)

You need a free [Cloudflare account](https://dash.cloudflare.com/sign-up), Node.js 20+ and the GitHub CLI signed
in as the repo owner. Then run:

```sh
./server/feedback-worker/setup.sh
```

It signs you in to Cloudflare, creates the database, creates the private feedback repo, deploys the server and
asks for two secrets:

- **GITHUB_TOKEN**: a fine-grained token limited to the feedback repo, with Issues and Contents set to read and
  write. The script shows the exact steps. It lives only in Cloudflare and never reaches the app.
- **ADMIN_PASSWORD**: the password for the dashboard.

It prints the server's address (`https://notchy-feedback.<you>.workers.dev`). Later changes: `npm run deploy`.

## What's stored

- **Stats** (`stats` table): app and macOS version, Mac model and chip, CPU, memory and launch time, feature-use
  counts and error counts, keyed by a random member ID the app makes. Never names, content, file names or anything
  typed.
- **Reports** (`reports` table and a GitHub issue): the title and details the member typed, plus the log and the
  notch screenshot they chose to attach. Screenshots are committed to the feedback repo (`screenshots/`), the log
  goes in the issue only.
- **Rate limits** (`limits` table): counters keyed by a hash of the IP address with a salt that changes daily. IP
  addresses are never stored, and a daily cron job deletes expired counters.

## Safety

- Every field is validated strictly (`src/validate.js`); anything unexpected is rejected, never stored.
- Requests must be JSON, so a web page can't post here without a browser preflight, which the server doesn't answer.
- Rate limits: 6 reports an hour per network and 10 a day per member; 4 stats uploads a day per member.
- Report text is quoted inside code blocks with `@mentions` and `#123` links disabled, so it can't ping anyone or
  inject Markdown.
- The dashboard sends no scripts (its CSP blocks them), escapes everything, and locks an address out for an hour
  after 10 wrong passwords, even if the next guess is right.

## Free-plan limits

Workers: 100,000 requests a day, 10 ms CPU per request. D1: 5 GB, 5 million rows read and 100,000 written a day.
Notchy sends one stats upload per member per day, so this covers thousands of members.

## Tests

```sh
cd server/feedback-worker && npm test        # node's built-in test runner, no installs
npx wrangler@4 dev --local                   # run it locally with a local D1
```
