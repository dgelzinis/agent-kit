#!/bin/sh
# Unfinished kit changes must never reach other projects. Uses a temporary HOME and temporary repositories.
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
export HOME="$TMP/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
mkdir -p "$HOME/GIT" "$TMP/bin" "$TMP/seed"
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/gh"; chmod +x "$TMP/bin/gh"   # no GitHub calls
export PATH="$TMP/bin:$PATH"

fail() { echo "FAIL: $1" >&2; exit 1; }
says() { # says <text> <command...> — the command's output must contain the text
  _text=$1; shift
  _out=$("$@" 2>&1) || true
  case "$_out" in *"$_text"*) ;; *) echo "$_out" >&2; fail "expected '$_text' from: $*" ;; esac
}
refuses() { if "$@" >/dev/null 2>&1; then fail "should have failed: $*"; fi; }

# A pretend GitHub with the current files on main, and the kit installed from it.
(cd "$ROOT" && git ls-files -z --cached --others --exclude-standard | xargs -0 tar cf -) | tar xf - -C "$TMP/seed"
git -C "$TMP/seed" init -q -b main
git -C "$TMP/seed" add -A
git -C "$TMP/seed" commit -qm seed
git clone -q --bare "$TMP/seed" "$TMP/origin.git"
KIT="$HOME/GIT/agent-kit"
git clone -q "$TMP/origin.git" "$KIT"
sh "$KIT/install.sh" >/dev/null
kit="$HOME/.local/bin/kit"
live_rules="$HOME/.claude/CLAUDE.md"
live_skill="$HOME/.agents/skills/k-plan/SKILL.md"

# On main and up to date: no warning.
"$kit" check >/dev/null || fail "kit check warns although all is well"

# Work in a separate copy does not change what projects use, and causes no warning.
out=$(cd "$KIT" && "$kit" work 7 2>&1)
case "$out" in *WARNING*) fail "kit work must not warn" ;; esac
copy="$HOME/GIT/agent-kit-7"
echo "UNFINISHED" >> "$copy/AGENTS.md"
echo "UNFINISHED" >> "$copy/skills/k-plan/SKILL.md"
printf 'k = "sk_%s_%s"\n' live abcdefghij0123456789 > "$copy/leak.txt"
git -C "$copy" add leak.txt
refuses git -C "$copy" commit -qm "a made-up key in a separate copy"
git -C "$copy" rm -q --cached leak.txt; rm "$copy/leak.txt"
git -C "$copy" commit -qam "feat: unfinished"
if grep -q UNFINISHED "$live_rules" "$live_skill"; then fail "unfinished work is live"; fi
"$kit" check >/dev/null || fail "kit check warns about work in a separate copy"

# The installer refuses to run from the separate copy and leaves the links alone.
refuses sh "$copy/install.sh"
test "$(readlink "$live_rules")" = "$KIT/AGENTS.md" || fail "links moved to the separate copy"

# Merged on GitHub: check says so, and one command makes it live.
git -C "$copy" push -q origin HEAD:main
says "behind main" "$kit" check
refuses "$kit" check
"$kit" update >/dev/null
grep -q UNFINISHED "$live_rules" || fail "kit update did not make the merged rules live"
grep -q UNFINISHED "$live_skill" || fail "kit update did not make the merged skill live"
"$kit" check >/dev/null || fail "kit check warns after an update"

# A plain git pull does not refresh Claude Code's built copies: check says so, update fixes it.
echo "NEWER" >> "$copy/skills/k-review/SKILL.md"
git -C "$copy" commit -qam "feat: newer review"
git -C "$copy" push -q origin HEAD:main
git -C "$KIT" pull -q --ff-only origin main
says "outdated copies" "$kit" check
refuses "$kit" check
"$kit" update >/dev/null
grep -q NEWER "$HOME/.claude/skills/k-review/SKILL.md" || fail "kit update did not refresh the built copy"
"$kit" check >/dev/null || fail "kit check warns after the copies were refreshed"

# A file removed from a skill leaves a dead link in the copy: check says so.
touch "$KIT/claude/generated/k-design/old-file"
says "outdated copies" "$kit" check
"$kit" update >/dev/null
test ! -e "$KIT/claude/generated/k-design/old-file" || fail "kit update kept a file the skill no longer has"

# Opening the folder in Finder is not a change.
touch "$KIT/claude/generated/.DS_Store" "$KIT/claude/generated/k-design/.DS_Store"
"$kit" check >/dev/null || fail "kit check warns about a Finder file"

# The built copies are gone: check says so, update brings them back.
rm -rf "$KIT/claude/generated"
says "missing" "$kit" check
"$kit" update >/dev/null
"$kit" check >/dev/null || fail "kit update did not bring the built copies back"

# Built copies never count as uncommitted work, not even on a version that does not know them.
test ! -e "$KIT/claude/generated.new" || fail "a temporary folder was left behind"
if grep -q generated "$KIT/.gitignore"; then fail "the ignore rule must live in the built folder"; fi
test -z "$(git -C "$KIT" status --porcelain)" || fail "built copies show up in git status"

# Another branch in the live folder: git warns at once, check warns, update refuses.
says "not main" git -C "$KIT" switch -c experiment
says "on 'experiment'" "$kit" check
refuses "$kit" check
refuses "$kit" update
test "$(git -C "$KIT" symbolic-ref --short HEAD)" = experiment || fail "update switched the branch by itself"
out=$(git -C "$KIT" switch main 2>&1)
case "$out" in *WARNING*) fail "switching back to main must not warn" ;; esac

# Uncommitted edits in the live folder: check warns, update refuses and keeps them.
echo "EDIT" >> "$KIT/AGENTS.md"
says "uncommitted changes" "$kit" check
refuses "$kit" update
grep -q EDIT "$KIT/AGENTS.md" || fail "update lost an uncommitted edit"
git -C "$KIT" restore AGENTS.md

# Commits on main that were never pushed.
refuses git -C "$KIT" commit -q --allow-empty -m local     # the kit's own folder has the pre-commit hook too
KIT_ALLOW_MAIN=1 git -C "$KIT" commit -q --allow-empty -m local
says "not on GitHub" "$kit" check
says "not updated" "$kit" update
refuses "$kit" update
git -C "$KIT" reset -q --keep HEAD~1

# GitHub not reachable: says so, and does not claim the kit is up to date or broken.
git -C "$KIT" remote set-url origin "$TMP/missing.git"
says "could not check" "$kit" check
"$kit" check >/dev/null || fail "being offline is not a problem with the kit"

# Not reachable, but a newer version is already known: still warns.
git -C "$KIT" update-ref refs/remotes/origin/main "$(git -C "$KIT" commit-tree -p main -m newer 'main^{tree}')"
says "behind main" "$kit" check
refuses "$kit" check

# An ssh command the owner configured in git is used, and never stops to ask for a passphrase.
printf '#!/bin/sh\necho "$@" > "%s"\nexit 1\n' "$TMP/ssh-args" > "$TMP/my-ssh"; chmod +x "$TMP/my-ssh"
git -C "$KIT" config core.sshCommand "$TMP/my-ssh"
git -C "$KIT" remote set-url origin ssh://git@example.invalid/kit.git
"$kit" check >/dev/null 2>&1 || true
grep -q "BatchMode=yes" "$TMP/ssh-args" || fail "kit check ignored the configured ssh command"

# A clone that is not the installed kit may use any branch without a warning.
git clone -q "$TMP/origin.git" "$TMP/clone"
cp "$KIT/.git/hooks/post-checkout" "$TMP/clone/.git/hooks/post-checkout"
out=$(git -C "$TMP/clone" switch -c feature 2>&1)
case "$out" in *WARNING*) fail "a plain clone must not warn" ;; esac

# A hook of the owner's own is never replaced: not one that mentions agent-kit, not a linked one.
hook="$KIT/.git/hooks/post-checkout"
printf '#!/bin/sh\n# mine, also calls agent-kit\n' > "$hook"
sh "$KIT/install.sh" >/dev/null
grep -q mine "$hook" || fail "the owner's own hook was replaced"
cp "$KIT/hooks/post-checkout" "$TMP/linked-hook"
echo "# mine" >> "$TMP/linked-hook"
ln -sf "$TMP/linked-hook" "$hook"
sh "$KIT/install.sh" >/dev/null
test -L "$hook" || fail "the owner's linked hook was replaced"
grep -q mine "$TMP/linked-hook" || fail "the script behind the owner's linked hook was overwritten"

echo "my-own-lint || exit 1" >> "$KIT/.git/hooks/pre-commit"
sh "$KIT/install.sh" >/dev/null
grep -rq my-own-lint "$HOME/.agent-kit-backup" || fail "lines the owner added to the kit's hook were lost"
test ! -e "$KIT/.git/hooks/pre-commit.before" || fail "a temporary hook file was left behind"
printf '#!/bin/sh\n# mine, also calls agent-kit\n' > "$KIT/.git/hooks/pre-commit"
sh "$KIT/install.sh" >/dev/null
grep -q mine "$KIT/.git/hooks/pre-commit" || fail "the owner's own pre-commit hook was replaced"

echo "kit live test passed"
