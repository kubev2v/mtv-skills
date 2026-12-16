#!/usr/bin/env bash
#
# Hourly tools version update:
#   1. Check the upstream repos of all tools in tools/versions.json for newer releases
#   2. If newer releases exist, bump them (versions.json + SHA256 hashes + SHA256SUMS)
#   3. Open a PR labeled "tools-update"
#   4. Close any previously opened, still-unmerged "tools-update" PRs WITHOUT merging
#      (their branches are deleted)
# The commit is signed off (Signed-off-by trailer, DCO-style). This is a
# policy trailer, not a cryptographic signature.
#
# Rules:
#   - No newer release            -> exit 0, no PR, existing PRs left alone
#   - Identical OPEN PR exists    -> merge it automatically (squash, branch deleted);
#                                    only open PRs are considered. A closed-unmerged
#                                    identical PR does not block creating a fresh PR.
#                                    If the merge is rejected (e.g. required checks
#                                    pending/failing or conflicts), the script fails
#                                    and the PR is left open for the next run/manual fix.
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

# --- 0. reconcile leftover branches of already-merged tools-update PRs ------------
# A previous run may have merged a PR but failed to delete its head branch.
# Deleting the merged branch is safe (same repo, merged into main, PR branch),
# so reconcile merge state and branch state independently. Warn-only.
info "Checking for leftover branches of merged tools-update PRs ..."
if gh pr list --label tools-update --state merged --limit 20 \
     --json number,headRefName,baseRefName,isCrossRepository \
     > "$WORKDIR/merged-prs.json" 2>/dev/null; then
  if ! python3 - "$WORKDIR/merged-prs.json" > "$WORKDIR/merged-branches.txt" <<'PYEOF'
import json, sys
for pr in json.load(open(sys.argv[1])):
    # only same-repo branches merged into main; never fork branches
    if pr.get('isCrossRepository'):
        continue
    if pr.get('baseRefName') != 'main':
        continue
    branch = pr.get('headRefName') or ''
    if not branch or '..' in branch or branch.startswith('/'):
        continue
    print(f"{branch} {pr['number']}")
PYEOF
  then
    warn "Could not parse merged tools-update PRs — skipping branch reconciliation."
  fi
  while read -r br prnum; do
    [ -n "$br" ] || continue
    if gh api "repos/{owner}/{repo}/git/refs/heads/$br" >/dev/null 2>&1; then
      if gh api -X DELETE "repos/{owner}/{repo}/git/refs/heads/$br" >/dev/null 2>&1; then
        ok "Deleted leftover branch $br (merged PR #$prnum)"
      else
        warn "Could not delete leftover branch $br (merged PR #$prnum) — delete it manually: git push origin --delete $br"
      fi
    fi
  done < "$WORKDIR/merged-branches.txt"
else
  warn "Could not list merged tools-update PRs — skipping branch reconciliation."
fi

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

# --- 2. merge if an identical OPEN PR already exists ----------------------------
# Only open PRs count: a closed-unmerged identical PR must not block creation
# of a fresh PR (the bump is still available), and merged PRs are impossible
# here anyway (the manifest would already hold those versions).
if ! gh pr list --label tools-update --state open --limit 200 \
     --json number,url,body,baseRefName,isCrossRepository,headRefOid,headRefName,files \
     > "$WORKDIR/existing-prs.json"; then
  die "Could not list existing PRs" "'gh pr list --label tools-update' failed. Check that GH_TOKEN is valid and has pull-requests read access. No PR was created; existing PRs were left untouched."
fi
# Provenance gate: a candidate may only be auto-merged if it is a same-repo PR
# targeting main that touches nothing but the files this automation bumps.
MATCH="$(python3 - "$SIGNATURE" "$WORKDIR/existing-prs.json" <<'EOF'
import json, sys
marker = f'<!-- tools-update-signature: {sys.argv[1]} -->'
ALLOWED = {'tools/versions.json', 'SHA256SUMS'}
matches = []
for pr in json.load(open(sys.argv[2])):
    if marker not in (pr.get('body') or ''):
        continue
    paths = [f.get('path') for f in (pr.get('files') or [])]
    reasons = []
    if pr.get('baseRefName') != 'main':
        reasons.append(f"base={pr.get('baseRefName')}")
    if pr.get('isCrossRepository'):
        reasons.append('fork/cross-repo head')
    if not paths or any(p not in ALLOWED for p in paths):
        reasons.append('files=' + ','.join(paths or ['<none>']))
    if reasons:
        print(f"REJECT #{pr['number']} ({'; '.join(reasons)})", file=sys.stderr)
        continue
    matches.append(pr)
if not matches:
    sys.exit(0)
print(f"PRIMARY #{matches[0]['number']} {matches[0]['url']} {matches[0]['headRefOid']} {matches[0]['headRefName']}")
for pr in matches[1:]:
    print(f"DUP #{pr['number']}")
EOF
)"
if [ -n "$MATCH" ]; then
  PRIMARY="$(printf '%s\n' "$MATCH" | sed -n 's/^PRIMARY //p')"
  PRIMARY_SHA="$(printf '%s\n' "$PRIMARY" | awk '{print $3}')"
  PRIMARY_BRANCH="$(printf '%s\n' "$PRIMARY" | awk '{print $4}')"
  PRIMARY="$(printf '%s\n' "$PRIMARY" | awk '{print $1, $2}')"
  DUP_NUMBERS="$(printf '%s\n' "$MATCH" | sed -n 's/^DUP #//p')"
  while read -r n; do
    [ -n "$n" ] || continue
    info "Closing duplicate tools-update PR #$n (same bump as $PRIMARY) ..."
    if ! gh pr close "$n" --delete-branch \
         --comment "Duplicate of #$PRIMARY — same automated bump ($SIGNATURE). Closing without merging."; then
      warn "Failed to close duplicate PR #$n (or delete its branch). Close it manually: gh pr close $n --delete-branch"
    fi
  done <<< "$DUP_NUMBERS"
  PRIMARY_NUM="$(printf '%s\n' "$PRIMARY" | sed -n 's/^#\([0-9][0-9]*\).*/\1/p')"
  [ -n "$PRIMARY_NUM" ] || die "Could not parse PR number" "Failed to extract the PR number from '$PRIMARY'. Merge $PRIMARY manually."
  [ -n "$PRIMARY_SHA" ] || die "Could not parse PR head SHA" "Failed to determine the head commit of $PRIMARY. Merge it manually."
  # Merge pinned to the exact revision that passed the provenance check; GitHub
  # refuses the merge if the head moved since we read it. Branch deletion is
  # done separately afterwards — a cleanup failure does not undo the merge.
  info "Merging identical tools-update PR #$PRIMARY_NUM (squash, pinned to $PRIMARY_SHA) ..."
  if ! gh api -X PUT "repos/{owner}/{repo}/pulls/$PRIMARY_NUM/merge" \
       -f merge_method=squash -f sha="$PRIMARY_SHA" > "$WORKDIR/merge-resp.json" 2> "$WORKDIR/merge-err"; then
    STATE="$(gh pr view "$PRIMARY_NUM" --json state --jq .state 2>/dev/null || printf unknown)"
    if [ "$STATE" = "MERGED" ]; then
      note "Merge completed despite the error" "PR #$PRIMARY_NUM is MERGED but the merge API reported an error (see the log). Continuing to branch cleanup."
    else
      die "Failed to merge identical tools-update PR #$PRIMARY_NUM" "An open PR passed the provenance checks but could not be merged — common causes: the head branch was updated after the check (refusing to merge an unverified revision), required status checks pending or failing, merge conflicts with main, or branch protection. gh api said: $(cat "$WORKDIR/merge-err"). The PR was left open; fix the blocker (or merge/close it manually) and the next hourly run will proceed. Any duplicate same-signature PRs were closed as reported above."
    fi
  fi
  ok "Merged tools-update PR #$PRIMARY_NUM ($SIGNATURE)."
  if [ -z "$PRIMARY_BRANCH" ] || [ "$PRIMARY_BRANCH" = "main" ]; then
    warn "Not deleting branch '$PRIMARY_BRANCH' for merged PR #$PRIMARY_NUM — unexpected branch name."
  elif gh api -X DELETE "repos/{owner}/{repo}/git/refs/heads/$PRIMARY_BRANCH" >/dev/null 2>&1; then
    ok "Deleted branch $PRIMARY_BRANCH"
  else
    warn "PR #$PRIMARY_NUM is merged but branch $PRIMARY_BRANCH could not be deleted — delete it manually, or let the next run's cleanup pass handle it (gh pr list --label tools-update --state merged)."
  fi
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

git switch -c "$BRANCH"
git add tools/versions.json SHA256SUMS
# Sign off the commit (DCO-style trailer). The bot identity is passed per
# command so this never mutates the checkout's git config.
BOT_NAME="github-actions[bot]"
BOT_EMAIL="41898282+github-actions[bot]@users.noreply.github.com"
git -c user.name="$BOT_NAME" -c user.email="$BOT_EMAIL" commit -s -m "$TITLE"
if ! git log -1 --format=%B | grep -q '^Signed-off-by:'; then
  warn "'git commit -s' did not add a Signed-off-by trailer — adding it manually"
  git -c user.name="$BOT_NAME" -c user.email="$BOT_EMAIL" commit --amend -m "$TITLE" \
    -m "Signed-off-by: $BOT_NAME <$BOT_EMAIL>"
fi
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
body = f"""## Automated tools bump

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
     --description "Automated tool version bump PRs" \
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
