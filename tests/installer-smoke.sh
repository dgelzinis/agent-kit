#!/bin/sh
# Smoke-test install.sh in an isolated HOME. No real user configuration is touched.
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
export HOME="$TMP/home"
# Install from a temporary copy, so the real repository (its git hooks, its .claude/) is not touched either.
mkdir -p "$TMP/kit"
(cd "$ROOT" && git ls-files -z --cached --others --exclude-standard | xargs -0 tar cf -) | tar xf - -C "$TMP/kit"
ROOT=$(cd "$TMP/kit" && pwd)
mkdir -p "$HOME/.claude" "$HOME/.codex" "$HOME/.gemini"
printf 'existing claude config\n' > "$HOME/.claude/CLAUDE.md"
printf 'existing codex config\n' > "$HOME/.codex/AGENTS.md"
printf 'existing gemini config\n' > "$HOME/.gemini/GEMINI.md"
cat > "$HOME/.claude/settings.json" <<'JSON'
{
  "customSetting": true,
  "permissions": {
    "allow": ["Bash(git status:*)"],
    "deny": ["Read(./secrets/**)"]
  }
}
JSON

sh "$ROOT/install.sh"

# Global rules should link to the kit, and original files should be backed up.
test -L "$HOME/.claude/CLAUDE.md"
test -L "$HOME/.codex/AGENTS.md"
test -L "$HOME/.gemini/GEMINI.md"
test "$(readlink "$HOME/.claude/CLAUDE.md")" = "$ROOT/AGENTS.md"
test -n "$(find "$HOME/.agent-kit-backup" -name 'dot-claude__CLAUDE.md' -print -quit)"
test -n "$(find "$HOME/.agent-kit-backup" -name 'dot-codex__AGENTS.md' -print -quit)"
test -n "$(find "$HOME/.agent-kit-backup" -name 'dot-gemini__GEMINI.md' -print -quit)"
test -n "$(find "$HOME/.agent-kit-backup" -name 'dot-claude__settings.json' -print -quit)"

# Existing settings must survive the merge; secret deny rules must be added.
node - "$HOME/.claude/settings.json" <<'NODE'
const fs = require('fs');
const s = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
if (s.customSetting !== true) throw new Error('custom setting was lost');
if (!s.permissions.allow.includes('Bash(git status:*)')) throw new Error('existing allow rule was lost');
if (!s.permissions.deny.includes('Read(./secrets/**)')) throw new Error('existing deny rule was lost');
if (!s.permissions.deny.includes('Read(./.env)')) throw new Error('kit deny rules were not added');
NODE

# .env.example may be read, real .env files may not. In Claude Code an exception only undoes rules before it,
# so it comes right after the .env rules, and every other rule (the owner's too) comes later and still holds.
check_env_rules() { # check_env_rules <what was installed>
  node - "$HOME/.claude/settings.json" "$1" <<'NODE'
const [file, when] = process.argv.slice(2);
const deny = JSON.parse(require('fs').readFileSync(file, 'utf8')).permissions.deny;
const expected = [
  'Read(./.env)', 'Read(./.env.*)', 'Read(./**/.env)', 'Read(./**/.env.*)', 'Read(!.env.example)',
  'Read(./secrets/**)', 'Read(./private/**)', 'Read(./**/*.pem)', 'Read(./**/*.key)',
];
if (deny.join('\n') !== expected.join('\n')) throw new Error(`${when}: wrong deny rules:\n${deny.join('\n')}`);
NODE
}
check_env_rules "first install"

# Skills and helper should be available; repeated installation must be safe.
test -L "$HOME/.agents/skills/k-code"
test -L "$HOME/.claude/skills/k-code"
test -x "$HOME/.local/bin/kit"
"$HOME/.local/bin/kit" help | grep -q 'Daily flow'
sh "$ROOT/install.sh"
test -L "$HOME/.claude/CLAUDE.md"
test -L "$HOME/.agents/skills/k-code"
check_env_rules "second install"

# A computer that already has the rules from before the exception existed.
node - "$HOME/.claude/settings.json" <<'NODE'
const fs = require('fs');
const s = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
s.permissions.deny = ['Read(./secrets/**)', 'Read(./.env)', 'Read(./.env.*)', 'Read(./**/.env)', 'Read(./**/.env.*)',
  'Read(./private/**)', 'Read(./**/*.pem)', 'Read(./**/*.key)'];
fs.writeFileSync(process.argv[2], JSON.stringify(s));
NODE
sh "$ROOT/install.sh" >/dev/null
check_env_rules "update of an older install"

# An exception the owner wrote now comes after the .env rules, so it starts to count: the installer says so, once.
cp "$HOME/.claude/settings.json" "$TMP/settings.ok"
node - "$HOME/.claude/settings.json" <<'NODE'
const fs = require('fs');
const s = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
s.permissions.deny = ['Read(.env*)', 'Read(!.env.test)', 'Read(./.env)', 'Read(./.env.*)'];
fs.writeFileSync(process.argv[2], JSON.stringify(s));
NODE
sh "$ROOT/install.sh" | grep -q 'NOTE: your own exception Read(!.env.test)' || { echo "no note about the owner's exception" >&2; exit 1; }
if sh "$ROOT/install.sh" | grep -q 'NOTE: your own exception'; then echo "the note is repeated" >&2; exit 1; fi
cp "$TMP/settings.ok" "$HOME/.claude/settings.json"

# Skills are shared by Claude Code, Codex and Gemini: only name, description and metadata (the neutral level).
for file in "$ROOT"/skills/*/SKILL.md "$ROOT"/admin/*/SKILL.md; do
  if awk 'NR > 1 && /^---$/ { exit } { print }' "$file" | grep -E '^[A-Za-z_-]+:' | grep -vE '^(name|description|metadata):'; then
    echo "$file: only name, description and metadata are allowed in a shared skill" >&2
    exit 1
  fi
done

# Preset models: Claude Code gets its own copy with the keys and the full skill text; other tools get the original.
preset() { sed -n "2,/^---\$/s/^$2: //p" "$HOME/.claude/skills/$1/SKILL.md"; }
check_preset() { # check_preset <skill> <model> <effort>
  test "$(preset "$1" model) $(preset "$1" effort) $(preset "$1" context) $(preset "$1" background)" = "$2 $3 fork false"
  test "$(preset "$1" description)" = "$(sed -n 's/^description: //p' "$ROOT/skills/$1/SKILL.md" | head -1)"
  test "$(sed '1,/^# /d' "$HOME/.claude/skills/$1/SKILL.md")" = "$(sed '1,/^# /d' "$ROOT/skills/$1/SKILL.md")"
  test "$(readlink "$HOME/.agents/skills/$1")" = "$ROOT/skills/$1"
}
check_preset k-security opus high
check_preset k-review opus high
check_preset k-next sonnet medium
# A high skill that is not separate stays in the conversation: effort only, and its other files come along.
test "$(preset k-design effort)" = high
test -z "$(preset k-design model)$(preset k-design context)"
test "$(sed '1,/^# /d' "$HOME/.claude/skills/k-design/SKILL.md")" = "$(sed '1,/^# /d' "$ROOT/skills/k-design/SKILL.md")"
for skill in k-plan k-lead; do
  test "$(preset $skill effort)" = high
  test -z "$(preset $skill model)$(preset $skill context)"
done
cmp "$HOME/.claude/skills/k-design/modes/check.md" "$ROOT/skills/k-design/modes/check.md"
test "$(readlink "$HOME/.claude/skills/k-task")" = "$ROOT/skills/k-task"
for key in model effort; do
  test "$(sed -n "s/^$key: //p" "$ROOT/claude/agents/reviewer.md")" = "$(preset k-review $key)"
done

# Every skill has a level.
for file in "$ROOT"/skills/*/SKILL.md "$ROOT"/admin/*/SKILL.md; do
  grep -qxE '  level: (low|medium|mid|std|standard|high)' "$file" || { echo "$file: no level" >&2; exit 1; }
done

# A mistake in a level or a model stops the installer before it changes anything.
cp -R "$ROOT/skills" "$TMP/skills.ok"; cp "$ROOT/claude/models.conf" "$TMP/models.ok"
set_level() { sed "s/^  level: .*/  level: $2/" "$TMP/skills.ok/$1/SKILL.md" > "$ROOT/skills/$1/SKILL.md"; }
rejects() { # rejects <text the message must contain>
  if out=$(sh "$ROOT/install.sh" 2>&1); then echo "installer accepted: $1" >&2; exit 1; fi
  case "$out" in *"$1"*) ;; *) echo "$out" >&2; exit 1 ;; esac
  check_preset k-review opus high
  cp -R "$TMP/skills.ok/." "$ROOT/skills/"; cp "$TMP/models.ok" "$ROOT/claude/models.conf"
}
set_level k-task huge; rejects "level is 'huge'"
grep -v '^separate' "$TMP/models.ok" > "$ROOT/claude/models.conf"; rejects "'separate' line is missing"
echo "separate k-nope" >> "$ROOT/claude/models.conf"; rejects "'k-nope' is listed as separate"
echo "separate k-task" >> "$ROOT/claude/models.conf"; rejects "'k-task' is listed as separate"
grep -v '^  level:' "$TMP/skills.ok/k-task/SKILL.md" > "$ROOT/skills/k-task/SKILL.md"; rejects "level is 'missing'"
echo "high claude-opus-5-5 high" >> "$ROOT/claude/models.conf"; rejects "unknown model 'claude-opus-5-5'"
echo "high opus extreme" >> "$ROOT/claude/models.conf";         rejects "unknown effort 'extreme'"
echo "high opus high" >> "$ROOT/claude/models.conf";            rejects "listed twice"
grep -v '^high' "$TMP/models.ok" > "$ROOT/claude/models.conf";  rejects "no line for 'high'"
cp "$ROOT/admin/ka-retro/SKILL.md" "$TMP/retro.ok"
sed 's/^  level: .*/  level: high/' "$TMP/retro.ok" > "$ROOT/admin/ka-retro/SKILL.md"; rejects "an admin skill must be 'medium'"
cp "$TMP/retro.ok" "$ROOT/admin/ka-retro/SKILL.md"

# Medium has other names: accepted in skills and admin skills, and they all give the shared skill.
for name in mid std standard; do
  set_level k-task $name
  sed "s/^  level: .*/  level: $name/" "$TMP/retro.ok" > "$ROOT/admin/ka-retro/SKILL.md"
  sh "$ROOT/install.sh" >/dev/null
  test "$(readlink "$HOME/.claude/skills/k-task")" = "$ROOT/skills/k-task"
done
cp "$TMP/retro.ok" "$ROOT/admin/ka-retro/SKILL.md"
echo "std opus high" >> "$ROOT/claude/models.conf"; rejects "only 'low' and 'high' can have a model"

# Back to medium: Claude Code gets the shared skill again.
set_level k-next medium
sed "s/ k-next / /" "$TMP/models.ok" > "$ROOT/claude/models.conf"
sh "$ROOT/install.sh" >/dev/null
test "$(readlink "$HOME/.claude/skills/k-next")" = "$ROOT/skills/k-next"

echo "installer smoke test passed"
