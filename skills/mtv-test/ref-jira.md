# Fetching Jira Ticket Details

Use the `jira` CLI ([jira-cli](https://github.com/ankitpokhrel/jira-cli)) to fetch
MTV Jira tickets (e.g. `MTV-4911`). This is read-only.

## Check availability

```bash
jira version
jira me
```

If not installed: `go install github.com/ankitpokhrel/jira-cli/cmd/jira@latest`,
then `jira init` to configure the server (use the same server the ticket lives on,
e.g. `redhat.atlassian.net`). If authentication fails, the user needs to generate a
new API token and re-run `jira init` — do not ask for the token, tell the user.

The ticket link for display: `https://<server>/browse/<ISSUE-KEY>` where `<server>`
is the `server:` value in `~/.config/.jira/.config.yml` (or from `jira serverinfo`).

## How to fetch

```bash
# Human-readable view: summary, description, status, comments
jira issue view MTV-<number> --plain

# Include recent comments (repro steps and acceptance criteria often live there)
jira issue view MTV-<number> --comments 10 --plain

# Machine-readable JSON, for extracting fields programmatically
jira issue view MTV-<number> --raw
```

## What to extract

- **Summary** — one-line description of the bug or feature
- **Description** — full problem statement and expected behavior
- **Acceptance criteria** — what "fixed" or "working" looks like
- **Component** — which part of MTV is affected (controller, UI, provider, plan, migration)
- **Provider types mentioned** — vSphere, oVirt, OpenStack, OVA, EC2, HyperV, Azure, Nutanix

Annotate extracted facts with the ticket link so the user can verify:
`MTV-<number> — https://<server>/browse/MTV-<number>`

## Fallback

If the `jira` CLI is unavailable or unauthenticated, ask the user to paste the
ticket details (summary, description, acceptance criteria) directly into the chat.
