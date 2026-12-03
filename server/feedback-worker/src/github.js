// Files reports as issues in the private feedback repo (FEEDBACK_REPO). The token (GITHUB_TOKEN) is a Worker secret
// that can only read and write issues and contents of that one repo. It never reaches the app.

/** Stops "@name" in report text from notifying a GitHub user, and "#12" from linking to issues. */
export function neutralize(s) {
  return s.replace(/@(?=[A-Za-z0-9-])/g, "@​").replace(/#(?=\d)/g, "#​");
}

/** A code fence longer than any run of backticks inside `s`, so the text can't break out of it. */
export function fenceFor(s) {
  const longest = Math.max(0, ...[...s.matchAll(/`+/g)].map((m) => m[0].length));
  return "`".repeat(Math.max(3, longest + 1));
}

/** Quotes untrusted text as plain text: inside a fence, nothing in it is rendered as Markdown or HTML. */
function quoted(s, lang = "text") {
  const fence = fenceFor(s);
  return `${fence}${lang}\n${s}\n${fence}`;
}

export function issueTitle(report) {
  return `${report.kind === "bug" ? "Bug" : "Idea"}: ${neutralize(report.title)}`;
}

export function issueBody(report, { id, screenshotURL }) {
  const device = [`Notchy ${report.app}`, `macOS ${report.macos}`, report.model, report.chip].filter(Boolean).join(" · ");
  const parts = [
    `**${report.kind === "bug" ? "Bug report" : "Feature idea"}** from a Developer mode member`,
    `${device}  \nMember \`${report.member.slice(0, 8)}\` (anonymous) · report \`${id}\``,
    "### Details",
    report.details ? quoted(neutralize(report.details)) : "_No details._",
  ];
  if (screenshotURL) parts.push("### Screenshot", `![Notch screenshot](${screenshotURL})`);
  if (report.log) {
    const lines = report.log.split("\n").length;
    parts.push(`<details><summary>Notchy log (${lines} lines)</summary>\n\n${quoted(neutralize(report.log))}\n\n</details>`);
  }
  return parts.join("\n\n");
}

async function gh(env, path, init) {
  const res = await fetch(`https://api.github.com/repos/${env.FEEDBACK_REPO}${path}`, {
    ...init,
    headers: {
      Authorization: `Bearer ${env.GITHUB_TOKEN}`,
      Accept: "application/vnd.github+json",
      "X-GitHub-Api-Version": "2022-11-28",
      "User-Agent": "notchy-feedback-worker",
      "Content-Type": "application/json",
    },
  });
  if (!res.ok) throw new Error(`GitHub ${path.split("/")[1]} ${res.status}`);
  return res.json();
}

/** Commits the screenshot to the feedback repo and returns a link that renders for people with access. */
export async function uploadScreenshot(env, id, shot) {
  const month = new Date().toISOString().slice(0, 7);
  const path = `screenshots/${month}/${id}.${shot.type === "jpeg" ? "jpg" : shot.type}`;
  await gh(env, `/contents/${path}`, {
    method: "PUT",
    body: JSON.stringify({ message: `Screenshot for report ${id}`, content: shot.base64 }),
  });
  return `https://github.com/${env.FEEDBACK_REPO}/raw/HEAD/${path}`;
}

export async function createIssue(env, report, id, screenshotURL) {
  const issue = await gh(env, "/issues", {
    method: "POST",
    body: JSON.stringify({
      title: issueTitle(report),
      body: issueBody(report, { id, screenshotURL }),
      labels: [report.kind === "bug" ? "bug" : "enhancement", "from-notchy"],
    }),
  });
  return { number: issue.number, url: issue.html_url };
}
