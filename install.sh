#!/bin/sh
# agent-kit installer. Safe to run again after every change to the kit.
#  - Links the global rules into Claude Code, Codex and Gemini CLI.
#  - Links each skill in skills/ into ~/.agents/skills (Codex, Gemini, Copilot) and ~/.claude/skills (Claude Code),
#    one link per skill, so skills you installed yourself stay untouched.
#  - Builds Claude Code's copy of the low and high skills, with the model filled in, in claude/generated/.
#  - Links the kit-only admin skills in admin/ into this repo's own .claude/skills and .agents/skills,
#    so they show up only when you work inside the kit.
#  - Adds secret-file deny rules to ~/.claude/settings.json (merged, never overwritten).
#  - Installs the `kit` helper to ~/.local/bin.
#  - Adds two git hooks to this repo: a warning when this folder leaves main, and the pre-commit check (`kit hooks`).
# Anything it would replace is first copied to ~/.agent-kit-backup/<time>/.
set -e

# Fail before changing the machine if the installer dependency is missing.
command -v node >/dev/null 2>&1 || { echo "agent-kit: Node.js is required by install.sh. Install Node.js and run this script again."; exit 1; }

KIT=$(cd "$(dirname "$0")" && pwd)

# A separate copy (git worktree, from `kit work`) has a .git file instead of a folder.
# Installing from it would make its unfinished changes live in every project.
if [ -f "$KIT/.git" ]; then
  echo "agent-kit: $KIT is a separate copy for unfinished work. Nothing was installed."
  echo "  After the change is merged, run:  kit update"
  exit 1
fi
STAMP=$(date +%Y%m%d-%H%M%S)
BACKUP="$HOME/.agent-kit-backup/$STAMP"
backed_up=0

backup() { # backup <path> — copy a real file/dir (not our own link) before replacing it
  if [ -e "$1" ] && [ ! -L "$1" ]; then
    mkdir -p "$BACKUP"
    cp -R "$1" "$BACKUP/$(echo "$1" | sed "s|$HOME/||; s|^\.|dot-|; s|/|__|g")"
    echo "  backed up $1"
    backed_up=1
  fi
}

link() { # link <target> <link-path>
  mkdir -p "$(dirname "$2")"
  backup "$2"
  [ -d "$2" ] && [ ! -L "$2" ] && rm -rf "$2"
  ln -sfn "$1" "$2"
}

echo "agent-kit: $KIT"

echo "Levels for Claude Code"
node "$KIT/claude/build-presets.mjs" "$KIT"

echo "Global rules"
link "$KIT/AGENTS.md" "$HOME/.claude/CLAUDE.md"
link "$KIT/AGENTS.md" "$HOME/.codex/AGENTS.md"
link "$KIT/AGENTS.md" "$HOME/.gemini/GEMINI.md"

echo "Skills"
# Remove links left by skills that were renamed or deleted in the kit (only links that point into this kit).
for d in "$HOME/.agents/skills" "$HOME/.claude/skills" "$HOME/.claude/agents"; do
  [ -d "$d" ] || continue
  for l in "$d"/*; do
    [ -L "$l" ] || continue
    case "$(readlink "$l")" in
      "$KIT"/*) [ -e "$l" ] || { rm "$l"; echo "  removed old link $(basename "$l")"; } ;;
    esac
  done
done
for dir in "$KIT"/skills/*/; do
  name=$(basename "$dir")
  if [ ! -f "$dir/SKILL.md" ]; then rmdir "$dir" 2>/dev/null || true; continue; fi
  link "$KIT/skills/$name" "$HOME/.agents/skills/$name"
  # Claude Code gets its own copy of a low or high skill; other tools get the shared one.
  if [ -d "$KIT/claude/generated/$name" ]; then
    link "$KIT/claude/generated/$name" "$HOME/.claude/skills/$name"
  else
    link "$KIT/skills/$name" "$HOME/.claude/skills/$name"
  fi
  echo "  $name"
done

echo "Kit-only admin skills (visible only when working inside $KIT)"
for dir in "$KIT"/admin/*/; do
  [ -d "$dir" ] || continue
  name=$(basename "$dir")
  for d in "$KIT/.claude/skills" "$KIT/.agents/skills"; do
    mkdir -p "$d"
    ln -sfn "../../admin/$name" "$d/$name"
  done
  echo "  $name"
done

w=$(ls "$KIT"/skills/k-*/SKILL.md 2>/dev/null | wc -l | tr -d ' ')
a=$(ls "$KIT"/skills/ka-*/SKILL.md "$KIT"/admin/*/SKILL.md 2>/dev/null | wc -l | tr -d ' ')
echo "  $w of 15 work skills, $a of 5 admin skills"
[ "$w" -gt 15 ] && echo "  WARNING: more than 15 work skills. Replace or merge one."
[ "$a" -gt 5 ] && echo "  WARNING: more than 5 admin skills. Replace or merge one."

echo "Claude Code subagents"
for f in "$KIT"/claude/agents/*.md; do
  link "$f" "$HOME/.claude/agents/$(basename "$f")"
  echo "  $(basename "$f" .md)"
done

echo "Claude Code permissions (~/.claude/settings.json): block secrets, allow reading the kit"
backup "$HOME/.claude/settings.json"
node - "$HOME/.claude/settings.json" "$KIT" "$HOME" <<'EOF'
const fs = require('fs');
const file = process.argv[2];
const kit = process.argv[3], home = process.argv[4];
const kitRead = kit.startsWith(home + '/') ? `Read(~/${kit.slice(home.length + 1)}/**)` : `Read(/${kit}/**)`;
let s = {};
if (fs.existsSync(file)) {
  try { s = JSON.parse(fs.readFileSync(file, 'utf8')); }
  catch { console.error('  could not parse settings.json; left unchanged'); process.exit(0); }
}
// Order matters: an exception (!) undoes only the rules before it. So the .env rules and their exception come first,
// and every other rule, the owner's own included, comes after and still holds.
const envRules = [
  'Read(./.env)', 'Read(./.env.*)', 'Read(./**/.env)', 'Read(./**/.env.*)',
  'Read(!.env.example)',
];
const deny = ['Read(./private/**)', 'Read(./**/*.pem)', 'Read(./**/*.key)'];
s.permissions = s.permissions || {};
const before = new Set(s.permissions.deny || []);
s.permissions.deny = [...new Set([...envRules, ...before, ...deny])];
if (s.permissions.deny.join() !== [...before].join()) {
  for (const rule of before) {
    if (rule.startsWith('Read(!') && !envRules.includes(rule)) console.log(`  NOTE: your own exception ${rule} now also applies to the kit's .env rules. Remove it if that file must stay blocked.`);
  }
}
const allow = new Set(s.permissions.allow || []);
if (!allow.has(kitRead)) s.permissions.allow = [...allow, kitRead];
fs.mkdirSync(require('path').dirname(file), { recursive: true });
fs.writeFileSync(file, JSON.stringify(s, null, 2) + '\n');
console.log(`  ${s.permissions.deny.length - before.size} secret-file rules added`);
EOF

echo "kit helper"
chmod +x "$KIT/bin/kit"
link "$KIT/bin/kit" "$HOME/.local/bin/kit"
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) echo "  add to your ~/.zshrc:  export PATH=\"\$HOME/.local/bin:\$PATH\"" ;;
esac

echo "Git hooks (this repo only)"
free_hook() { # free_hook <name> <first words of our own hook's second line> — may we write this hook?
  hook="$KIT/.git/hooks/$1"
  if [ -L "$hook" ] || { [ -e "$hook" ] && ! grep -q "^# $2" "$hook"; }; then
    echo "  $1 skipped: $hook already exists and is not from agent-kit."
    return 1
  fi
  rm -f "$hook.before"
  [ ! -e "$hook" ] || cp "$hook" "$hook.before"
}
keep_edits() { # the owner may have added lines to our hook: keep that version in the backup
  [ -e "$hook.before" ] || return 0
  cmp -s "$hook" "$hook.before" || backup "$hook.before"
  rm -f "$hook.before"
}
if [ ! -d "$KIT/.git" ]; then
  echo "  skipped: not the main clone"
elif [ -n "$(git -C "$KIT" config core.hooksPath || true)" ]; then
  echo "  skipped: git uses a custom hooks folder (core.hooksPath). 'kit check' still warns about the branch."
else
  mkdir -p "$KIT/.git/hooks"
  # A copy, not a link: an older branch may not have the file.
  if free_hook post-checkout "agent-kit post-checkout hook\."; then
    cp "$KIT/hooks/post-checkout" "$hook"
    chmod +x "$hook"
    keep_edits
    echo "  post-checkout: warns when this folder leaves main"
  fi
  if free_hook pre-commit "agent-kit pre-commit (installed by"; then
    (cd "$KIT" && sh "$KIT/bin/kit" hooks >/dev/null)
    keep_edits
    echo "  pre-commit: no commits on main, secret scan"
  fi
fi

command -v gh >/dev/null 2>&1 || echo "Note: install the GitHub CLI (brew install gh) and run: gh auth login"

echo ""
if [ "$backed_up" = 1 ]; then
  echo "Your previous files are in $BACKUP"
  echo "If an old CLAUDE.md / AGENTS.md / GEMINI.md had rules you want to keep, move them into $KIT/AGENTS.md."
fi
echo "Done. Start a new agent session to pick up the changes."
