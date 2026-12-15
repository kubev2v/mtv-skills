#!/usr/bin/env bash
#
# Nightly tools version update:
#   1. Check the upstream repos of all tools in tools/versions.json for newer releases
#   2. If newer releases exist, bump them (versions.json + SHA256 hashes + SHA256SUMS)
#   3. Open a PR labeled "tools-update"
#   4. Close any previously opened, still-unmerged "tools-update" PRs WITHOUT merging
#      (their branches are deleted)
#
# Rules:
#   - No newer release            -> exit 0, no PR, existing PRs left alone
#   - Identical PR already exists -> exit 0, skip (an open OR closed-unmerged PR
#                                    whose body carries the same update signature)
#   - PR is created               -> all other open "tools-update" PRs are closed
#                                    without merging, branches deleted
#
# Intended to run from .github/workflows/tools-update.yml, but works locally
# if you have gh authenticated and permission to push. Override the run number
# via GITHUB_RUN_NUMBER (defaults to "manual").

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

info() { printf '[info]  %s\n' "$*"; }
ok()   { printf '[ok]    %s\n' "$*"; }
warn() { printf '[warn]  %s\n' "$*"; }
die()  { # die "Title" "helpful message"
  if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
    printf '::error title=%s::%s\n' "$1" "$2"
  fi
  printf '[error] %s: %s\n' "$1" "$2" >&2
  exit 1
}
note() { # note "Title" "message" — non-fatal annotation
  if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
    printf '::notice title=%s::%s\n' "$1" "$2"
  else
    printf '[note]  %s: %s\n' "$1" "$2"
  fi
}

command -v gh      >/dev/null 2>&1 || die "gh CLI not found" "The GitHub CLI ('gh') is required. It is preinstalled on GitHub-hosted runners; locally install it and run 'gh auth login'."
command -v git     >/dev/null 2>&1 || die "git not found" "git is required."
command -v python3 >/dev/null 2>&1 || die "python3 not found" "python3 is required (preinstalled on GitHub-hosted runners)."
[ -f tools/versions.json ] || die "Manifest not found" "tools/versions.json is missing — run from the repository root."

WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT
UPDATES_FILE="$WORKDIR/updates.txt"

# --- 1. check for newer releases ------------------------------------------------
info "Checking upstream releases for tools in tools/versions.json ..."
if ! ./tools/update-versions.sh --check > "$UPDATES_FILE"; then
  die "Tools version check failed" "Unable to determine the latest release of one or more tools (see the log above). Common causes: network outage to api.github.com, GitHub API rate limiting, or a renamed/deleted upstream repo in tools/versions.json. No branch or PR was created; existing PRs were left untouched."
fi
cat "$UPDATES_FILE"

if [ ! -s "$UPDATES_FILE" ]; then
  ok "All tools are at their latest releases — nothing to do."
  exit 0
fi

SIGNATURE="$(python3 -c "
lines = [l.split() for l in open('$UPDATES_FILE') if l.strip()]
print(','.join(f'{t}@{new}' for t, _cur, new in lines))
")"
info "Updates available: $SIGNATURE"

# --- 2. skip if an identical PR already exists ----------------------------------
if ! gh pr list --label tools-update --state all --limit 200 \
     --json number,state,mergedAt,url,body > "$WORKDIR/existing-prs.json"; then
  die "Could not list existing PRs" "'gh pr list --label tools-update' failed. Check that GH_TOKEN is valid and has pull-requests read access. No PR was created; existing PRs were left untouched."
fi
MATCH="$(python3 - "$SIGNATURE" "$WORKDIR/existing-prs.json" <<'EOF'
import json, sys
marker = f'<!-- tools-update-signature: {sys.argv[1]} -->'
for pr in json.load(open(sys.argv[2])):
    if pr.get('mergedAt'):
        continue  # a merged identical bump is fine; the manifest now holds those versions
    if marker in (pr.get('body') or ''):
        print(f"#{pr['number']} ({pr['state'].lower()}) {pr['url']}")
        break
EOF
)"
if [ -n "$MATCH" ]; then
  note "Identical tools-update PR already exists" "Skipping PR creation — $MATCH carries the exact same bump ($SIGNATURE). It will not be closed or replaced. To force a fresh PR, merge or delete that PR."
  exit 0
fi

# --- 3. bump the outdated tools ---------------------------------------------------
while read -r tool current new; do
  [ -n "$tool" ] || continue
  info "Bumping $tool $current -> $new"
  if ! ./tools/update-versions.sh "$tool" "$new"; then
    die "Failed to bump $tool" "Updating $tool from $current to $new failed (see the log above). Common causes: missing release asset for a platform/arch, or an interrupted download. No PR was created; the working tree may be dirty but nothing was pushed. Re-run or fix tools/update-versions.sh."
  fi
done < "$UPDATES_FILE"

if git diff --quiet; then
  die "Bump produced no changes" "update-versions.sh reported success but 'git diff' is empty — the manifest may already list these versions. Aborting to avoid an empty PR."
fi

# --- 4. branch, commit, push ------------------------------------------------------
BRANCH="chore/tools-update-$(date -u +%Y%m%d-%H%M%S)-${GITHUB_RUN_NUMBER:-manual}"
TITLE="$(python3 -c "
lines = [l.split() for l in open('$UPDATES_FILE') if l.strip()]
print('chore(tools): bump ' + ', '.join(f'{t} to {new}' for t, _cur, new in lines))
")"

git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git switch -c "$BRANCH"
git add tools/versions.json SHA256SUMS
git commit -m "$TITLE"
ok "Committed on $BRANCH: $TITLE"

if ! git push origin "$BRANCH"; then
  die "Failed to push branch" "Could not push '$BRANCH'. Check that GH_TOKEN has contents:write, no branch protection rule blocks it, and Actions is allowed to push to this repo. No PR was created; the commit exists only in this runner."
fi

# --- 5. open the PR -----------------------------------------------------------------
python3 - "$TITLE" "$SIGNATURE" "$UPDATES_FILE" "$WORKDIR/pr-body.md" <<'EOF'
import json, sys
title, signature, updates_file, out = sys.argv[1:5]
with open('tools/versions.json') as f:
    manifest = json.load(f)
rows = []
for line in open(updates_file):
    line = line.split()
    if not line:
        continue
    tool, old, new = line
    repo = manifest[tool]['repo']
    rows.append(f"| {tool} | {old} | {new} | [{new}](https://github.com/{repo}/releases/tag/{new}) |")
body = f"""## Automated nightly tools bump

{title}

| Tool | From | To | Release |
|---|---|---|---|
{chr(10).join(rows)}

- Updated `tools/versions.json` (versions, asset URLs, SHA256 hashes) and regenerated `SHA256SUMS` via `tools/update-versions.sh`.
- This PR supersedes any previously opened, still-unmerged `tools-update` PRs — they are closed without merging (branches deleted).

<!-- tools-update-signature: {signature} -->
"""
open(out, 'w').write(body)
EOF

if ! gh label create tools-update \
     --description "Automated nightly tool version bump PRs" \
     --color 0E8A16 --force; then
  die "Could not create/update the 'tools-update' label" "'gh label create tools-update --force' failed. Check GH_TOKEN permissions, or create the label manually (gh label create tools-update). The branch $BRANCH was pushed — delete it or re-run after fixing the label."
fi

if ! PR_URL="$(gh pr create --base main --head "$BRANCH" \
     --title "$TITLE" --body-file "$WORKDIR/pr-body.md" --label tools-update)"; then
  die "Could not open the pull request" "'gh pr create' failed. Common causes: PRs from this repo's Actions are disabled, or a permissions problem with the token. The branch $BRANCH was pushed — open a PR from it manually or delete the branch."
fi
NEW_PR="$(basename "$PR_URL")"
ok "Opened PR $PR_URL"

# --- 6. close superseded PRs WITHOUT merging ----------------------------------------
if ! gh pr list --label tools-update --state open --limit 200 \
     --json number -q '.[].number' > "$WORKDIR/open-prs.txt"; then
  die "Could not list open tools-update PRs" "PR #$NEW_PR was created but older superseded PRs were NOT closed — close them manually or re-run this step (gh pr list --label tools-update --state open)."
fi
FAILED=0
while read -r n; do
  [ -n "$n" ] || continue
  [ "$n" = "$NEW_PR" ] && continue
  info "Closing superseded PR #$n (without merging) ..."
  if ! gh pr close "$n" --delete-branch \
       --comment "Superseded by #${NEW_PR} — closing without merging. The branch has been deleted; the version bump lives on in #${NEW_PR}."; then
    warn "Failed to close superseded PR #$n (or delete its branch). PR #$NEW_PR was created successfully. Close it manually: gh pr close $n --delete-branch"
    FAILED=1
  fi
done < "$WORKDIR/open-prs.txt"

[ "$FAILED" -eq 0 ] || die "Some superseded PRs could not be closed" "See the warnings above. PR #$NEW_PR is open and current; the remaining PRs listed above should be closed manually (gh pr close <number> --delete-branch)."
ok "Done. New PR: #$NEW_PR"
