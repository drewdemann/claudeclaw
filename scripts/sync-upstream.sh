#!/bin/bash
# ClaudeClaw Upstream Sync
# Pulls new commits from the upstream (earlyaidopters) repo into your personal
# branch with preview + conflict prediction + rebuild + launchd restart.
#
# Usage: bash scripts/sync-upstream.sh

set -e
cd "$(dirname "$0")/.."

LAUNCHD_LABEL="com.claudeclaw.app"
PERSONAL_BRANCH="personal"
MAIN_BRANCH="main"
UPSTREAM_REMOTE="upstream"

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!!\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31mxxx\033[0m %s\n' "$*" >&2; exit 1; }
ok()   { printf '\033[1;32m✓\033[0m %s\n' "$*"; }

confirm() {
  read -r -p "$1 [y/N] " reply
  [[ "$reply" =~ ^[Yy]$ ]]
}

# --- Preflight checks -------------------------------------------------------

log "Preflight checks"

command -v git >/dev/null || fail "git not installed"
command -v npm >/dev/null || fail "npm not installed"

git remote get-url "$UPSTREAM_REMOTE" >/dev/null 2>&1 \
  || fail "No '$UPSTREAM_REMOTE' remote configured. Run: git remote add $UPSTREAM_REMOTE <url>"

CURRENT_BRANCH=$(git rev-parse --abbrev-ref HEAD)
if [[ "$CURRENT_BRANCH" != "$PERSONAL_BRANCH" ]]; then
  fail "Expected to be on '$PERSONAL_BRANCH' branch, but you're on '$CURRENT_BRANCH'. Run: git checkout $PERSONAL_BRANCH"
fi

# Dirty working tree check (skip-worktree files are invisible here, which is correct)
if ! git diff --quiet || ! git diff --cached --quiet; then
  git status --short
  fail "Working tree has uncommitted changes. Commit or stash them first."
fi

ok "On $PERSONAL_BRANCH, working tree clean"

# --- Fetch + preview --------------------------------------------------------

log "Fetching $UPSTREAM_REMOTE"
git fetch "$UPSTREAM_REMOTE" --quiet

INCOMING_COUNT=$(git rev-list --count "$MAIN_BRANCH..$UPSTREAM_REMOTE/$MAIN_BRANCH")

if [[ "$INCOMING_COUNT" -eq 0 ]]; then
  ok "Already up to date with $UPSTREAM_REMOTE/$MAIN_BRANCH. Nothing to sync."
  exit 0
fi

echo
log "$INCOMING_COUNT new commit(s) on $UPSTREAM_REMOTE/$MAIN_BRANCH:"
echo
git log --oneline --no-decorate "$MAIN_BRANCH..$UPSTREAM_REMOTE/$MAIN_BRANCH"
echo

# --- Conflict prediction ----------------------------------------------------

log "Predicting conflicts (merge-tree, no working-tree changes)"

CONFLICT_OUTPUT=$(git merge-tree --write-tree --name-only "$PERSONAL_BRANCH" "$UPSTREAM_REMOTE/$MAIN_BRANCH" 2>&1 || true)
# merge-tree prints the tree SHA on line 1, then any conflicting paths below.
CONFLICT_FILES=$(echo "$CONFLICT_OUTPUT" | tail -n +2 | grep -v '^$' || true)

if [[ -n "$CONFLICT_FILES" ]]; then
  warn "Conflicts predicted in the following files:"
  echo "$CONFLICT_FILES" | sed 's/^/    /'
  echo
  warn "You will need to resolve these during the rebase below."
else
  ok "No conflicts predicted"
fi

# --- CLAUDE.md drift check --------------------------------------------------

if git ls-files -v | grep -q '^S CLAUDE\.md$'; then
  UPSTREAM_CLAUDEMD_DIFF=$(git diff "$MAIN_BRANCH".."$UPSTREAM_REMOTE/$MAIN_BRANCH" -- CLAUDE.md)
  if [[ -n "$UPSTREAM_CLAUDEMD_DIFF" ]]; then
    warn "Upstream modified CLAUDE.md. Your local skip-worktree copy will NOT be updated automatically."
    warn "Review the upstream template diff later with:"
    echo "    git diff $MAIN_BRANCH..$UPSTREAM_REMOTE/$MAIN_BRANCH -- CLAUDE.md"
  fi
fi

echo
confirm "Proceed with rebase, rebuild, and restart?" || { log "Aborted, no changes made"; exit 0; }

# --- Fast-forward main ------------------------------------------------------

log "Fast-forwarding $MAIN_BRANCH"
git checkout "$MAIN_BRANCH" --quiet
git merge --ff-only "$UPSTREAM_REMOTE/$MAIN_BRANCH"
git push origin "$MAIN_BRANCH" --quiet || warn "Could not push $MAIN_BRANCH to origin (non-fatal)"
ok "$MAIN_BRANCH now at $(git rev-parse --short HEAD)"

# --- Rebase personal --------------------------------------------------------

log "Rebasing $PERSONAL_BRANCH onto $MAIN_BRANCH"
git checkout "$PERSONAL_BRANCH" --quiet

if ! git rebase "$MAIN_BRANCH"; then
  warn "Rebase hit conflicts. Resolve them, then run:"
  warn "    git add <files>"
  warn "    git rebase --continue"
  warn "Or abort with: git rebase --abort"
  warn "After finishing, re-run this script to complete rebuild + restart."
  exit 1
fi
ok "Rebase complete"

# --- Rebuild ----------------------------------------------------------------

log "Rebuilding (npm run build)"
npm run build
ok "Build succeeded"

# --- Restart launchd agent --------------------------------------------------

if launchctl list | grep -q "$LAUNCHD_LABEL"; then
  log "Restarting $LAUNCHD_LABEL"
  launchctl kickstart -k "gui/$(id -u)/$LAUNCHD_LABEL"
  sleep 3
  NEWPID=$(launchctl list | awk -v lbl="$LAUNCHD_LABEL" '$3==lbl {print $1}')
  if [[ -n "$NEWPID" && "$NEWPID" != "-" ]]; then
    ok "Bot restarted, PID $NEWPID"
  else
    warn "Bot does not appear to be running after restart. Check: tail -f /tmp/claudeclaw.err"
  fi
else
  warn "Launchd agent '$LAUNCHD_LABEL' not loaded, skipping restart. Start manually with npm start."
fi

# --- Push personal ----------------------------------------------------------

echo
if confirm "Push rebased $PERSONAL_BRANCH to origin (force-with-lease)?"; then
  git push --force-with-lease origin "$PERSONAL_BRANCH"
  ok "Pushed"
else
  warn "Skipped push. Your local $PERSONAL_BRANCH has diverged from origin."
  warn "Push manually with: git push --force-with-lease origin $PERSONAL_BRANCH"
fi

echo
ok "Sync complete"
