# Fetching GitHub PR Details

Use the `gh` CLI (official GitHub CLI) to fetch PR information from GitHub. This is
read-only.

## Check availability

```bash
gh --version
gh auth status
```

If not installed: `brew install gh` (macOS), `sudo dnf install gh` (Fedora/RHEL),
other platforms: https://cli.github.com/. Then `gh auth login`.

## How to fetch

### 1. PR metadata

```bash
gh pr view <number> --repo kubev2v/forklift \
  --json title,body,files,reviews,labels,additions,deletions
```

If the PR is in a different repository (e.g. `kubev2v/forklift-console-plugin`),
adjust `--repo`.

### 2. The diff (optional, for understanding code changes)

```bash
gh pr diff <number> --repo kubev2v/forklift
```

Use this when you need to understand what exactly changed in the code to write
accurate test assertions.

### 3. Files changed with stats

```bash
gh pr view <number> --repo kubev2v/forklift --json files --jq '.files[].path'
```

## What to extract

- **PR title and description** — especially any "How to test" or "Testing" sections
- **Files changed** — which components were modified (controller, provider adapter, plan, UI, etc.)
- **Unit tests added** — what scenarios the unit tests cover (these reveal the edge cases)
- **Any "before/after" behavior** described in the PR body

## Questions the PR should answer

- What exact behavior changed? (informs the core test assertion)
- What are the edge cases or boundary conditions? (informs additional test scenarios)
- Are there "how to reproduce" steps in the PR? (informs the test steps)
- Which provider type(s) are involved?

## Fallback

If the `gh` CLI is unavailable or unauthenticated, ask the user to paste the PR
description and relevant code diffs directly into the chat.
