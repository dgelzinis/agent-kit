#!/bin/sh
# Tests tests/kit-text.mjs: breaks a copy of the kit in one way at a time, and expects the right file, line and message.
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
KIT="$TMP/kit"; mkdir "$KIT"
(cd "$ROOT" && git ls-files -z --cached --others --exclude-standard | xargs -0 tar cf -) | tar xf - -C "$KIT"
git init -q "$KIT"; git -C "$KIT" add -A
fail() { echo "FAILED: $1" >&2; exit 1; }
check() { node "$ROOT/tests/kit-text.mjs" "$KIT" 2>&1; }
restore() { git -C "$KIT" checkout -q -- . && git -C "$KIT" clean -fdq; }

reports() { # reports <text the output must contain>, then puts the copy back
  if out=$(check); then fail "accepted: $1"; fi
  case "$out" in *"$1"*) ;; *) fail "expected '$1', got: $out" ;; esac
  case "$out" in *"kit text check: 1 to fix"*) ;; *) fail "expected one problem for '$1', got: $out" ;; esac
  restore
}
wrong() { # wrong <file> <line to add> <message>
  printf '\n%s\n' "$2" >> "$KIT/$1"
  reports "$1:$(wc -l < "$KIT/$1" | tr -d ' '): $3"
}
fine() { # fine <line to add>
  printf '\n%s\n' "$1" >> "$KIT/skills/k-task/SKILL.md"
  out=$(check) || fail "false alarm on '$1': $out"
  restore
}

check >/dev/null || fail "the kit itself: $(check || true)"

# Names that do not exist
wrong skills/k-plan/SKILL.md 'Then run /k-nope.' "there is no skill k-nope"
wrong templates/project/github/dependabot.yml '# /setup-project: one entry per folder' "there is no command /setup-project"
wrong docs/GUIDE.md 'Use `/k-code polish` here.' "/k-code has no mode polish"
wrong docs/GUIDE.md 'Run `kit upgrade` first.' "there is no command kit upgrade"
wrong docs/GUIDE.md 'Read `stacks/rust.md`.' "there is no stacks/rust.md"
wrong docs/GUIDE.md 'Read ~/GIT/agent-kit/stacks/Code.md first.' "there is no stacks/Code.md"
wrong skills/k-code/SKILL.md 'See `modes/polish.md`.' "there is no skills/k-code/modes/polish.md"
wrong skills/k-security/SKILL.md 'Also read `rust.md`.' "there is no stacks/rust.md"
wrong README.md 'See [the guide](docs/MANUAL.md#start).' "there is no docs/MANUAL.md"
wrong docs/GUIDE.md 'Bugs go in `repair` mode.' "no skill has a mode repair"
wrong docs/GUIDE.md '| `/k-code` | `build` a feature, `repair` a bug |' "/k-code has no mode repair"
wrong stacks/README.md 'Problem packs (`code`, `ui`) are chosen by the change.' "there is no pack ui"
wrong docs/GUIDE.md 'The project lists `Stacks: react-vite, rust`.' "there is no pack rust"
wrong CONTRIBUTING.md 'Run `node tests/old-name.mjs`.' "there is no tests/old-name.mjs"
# …also in a code block
printf '\n```\nkit upgrade\n```\n' >> "$KIT/docs/GUIDE.md"; reports "there is no command kit upgrade"
printf '\n```\n/k-design polish the page\n```\n' >> "$KIT/docs/GUIDE.md"; reports "/k-design has no mode polish"

# A real rename and a real deletion are found where the old name is still used
rm "$KIT/skills/k-design/modes/system.md"
out=$(check) && fail "accepted a deleted mode"
case "$out" in *"skills/k-design/SKILL.md:"*"there is no skills/k-design/modes/system.md"*) restore ;; *) fail "deleted mode: $out" ;; esac

# The same in AGENTS.md, which every project loads: names on their own, without a path
mv "$KIT/skills/k-code/modes/fix.md" "$KIT/skills/k-code/modes/repair.md"; mv "$KIT/stacks/ux.md" "$KIT/stacks/ui.md"
out=$(check) && fail "accepted a renamed mode and pack"
for want in "no skill has a mode fix" "/k-code has no mode fix" "there is no pack ux"; do
  printf '%s\n' "$out" | grep -q "^AGENTS.md:[0-9]*: $want\$" || fail "after a rename, expected AGENTS.md: $want, got: $out"
done
restore

# Missing from a table
sed '/^| `\/k-handoff` |/d' "$ROOT/AGENTS.md" > "$KIT/AGENTS.md"; reports "the skill tables do not list /k-handoff"
printf '# Pack\n' > "$KIT/stacks/rust.md"; reports "the table does not list rust.md"

# Too long
lines() { awk -v n="$1" 'BEGIN { while (n-- > 0) print "- a line" }'; }
lines 80 >> "$KIT/skills/k-plan/SKILL.md"; reports "skills/k-plan/SKILL.md:81: too long"
lines 45 > "$KIT/stacks/code.md"; check >/dev/null || fail "45 lines is allowed in a pack"
lines 46 > "$KIT/stacks/code.md"; reports "stacks/code.md:46: too long: 46 lines, at most 45"

awk -v n="$((7000 - $(wc -c < "$KIT/AGENTS.md")))" 'BEGIN { while (n-- > 0) printf "x" }' >> "$KIT/AGENTS.md"
check >/dev/null || fail "7000 bytes is allowed in AGENTS.md: $(check || true)"
printf x >> "$KIT/AGENTS.md"; reports "too long: 7001 bytes, at most 7000"

# No false alarms: ordinary words, placeholders, a project's own files and modes, other tools
fine 'In `product` mode, read the packs. Problem packs depend on the change. Add a pack in `main`.'
fine 'Use `/k-plan` or `/k-code`, then kit things and /k-design with options.'
fine 'Edit `skills/<name>/SKILL.md`, ~/GIT/agent-kit/skills/<name>/SKILL.md or `stacks/<tech>.md`.'
fine 'The voice is in `docs/brand/voice.md`; history in `docs/history/`; links in ~/.claude/skills/ and .agents/skills/.'
fine 'Plain `/security-review` is built in. Open /loan-list/new or https://example.com/some-page.'

echo "kit text test passed"
