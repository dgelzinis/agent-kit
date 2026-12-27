#!/bin/sh
# Tests `kit friction` and the periods of `kit stats` with a fake gh. Nothing is sent to GitHub.
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
fail() { echo "FAILED: $1" >&2; exit 1; }

# A kit of its own, linked like the installer does it, and a project to run it from.
mkdir -p "$TMP/kit/bin" "$TMP/bin" "$TMP/project"
cp "$ROOT/bin/kit" "$ROOT/bin/kit-stats.mjs" "$TMP/kit/bin/"
ln -s "$TMP/kit/bin/kit" "$TMP/bin/kit"
git init -q "$TMP/kit"
git -C "$TMP/kit" remote add origin https://github.com/someone/their-kit.git
cat > "$TMP/bin/gh" <<'SH'
#!/bin/sh
echo "$*" >> "$GH_LOG"
[ -z "${GH_FAILS:-}" ] || { echo "HTTP 403" >&2; exit 1; }
case "$1 $2" in
  "issue create") cat > "$GH_LOG.body"; echo "https://github.com/someone/their-kit/issues/7" ;;
  *) echo '[]' ;;
esac
SH
chmod +x "$TMP/bin/gh" "$TMP/kit/bin/kit"
export PATH="$TMP/bin:$PATH" GH_LOG="$TMP/gh.log"
cd "$TMP/project"

# --- kit friction ---
for url in https://github.com/someone/their-kit.git https://github.com/someone/their-kit https://github.com/someone/their-kit/ \
  git@github.com:someone/their-kit.git ssh://git@github.com/someone/their-kit.git https://user:made-up@github.com/someone/their-kit.git; do
  git -C "$TMP/kit" remote set-url origin "$url"
  : > "$GH_LOG"
  out=$(kit friction "k-plan: unclear step" 'It said `x` and "$y"') || fail "friction with $url"
  [ "$out" = "https://github.com/someone/their-kit/issues/7" ] || fail "friction prints the link: $out"
  [ "$(cat "$GH_LOG")" = "issue create -R someone/their-kit --label friction --title k-plan: unclear step --body-file -" ] || fail "wrong call for $url: $(cat "$GH_LOG")"
  [ "$(cat "$GH_LOG.body")" = 'It said `x` and "$y"' ] || fail "the text changed on the way"
done

refuses() { # refuses <text the message must contain> <kit arguments…>
  want=$1; shift
  if out=$(kit "$@" 2>&1); then fail "accepted: $*"; fi
  case "$out" in *"$want"*) ;; *) fail "message for '$*': $out" ;; esac
  case "$out" in *made-up*) fail "the message shows a token" ;; esac
}
: > "$GH_LOG"
refuses "usage: kit friction" friction
refuses "usage: kit friction" friction "only a title"
refuses "usage: kit friction" friction "title" ""
git -C "$TMP/kit" remote set-url origin https://user:made-up@gitlab.com/someone/their-kit.git
refuses "no github.com address" friction "title" "text"
git -C "$TMP/kit" remote remove origin
refuses "no github.com address" friction "title" "text"
[ ! -s "$GH_LOG" ] || fail "gh was called without a usable report"
git -C "$TMP/kit" remote add origin https://github.com/someone/their-kit.git
export GH_FAILS=1; refuses "GitHub did not accept" friction "title" "text"; unset GH_FAILS

# --- kit stats: the two periods sit side by side ---
day() { node -p "new Date(Date.now() - $1 * 864e5).toISOString().slice(0, 10)"; }
periods() { # periods <kit stats arguments…>: every period asked for, once each
  : > "$GH_LOG"; kit stats "$@" >/dev/null 2>&1
  [ "$(grep -cE '[0-9-]{10}\.\.[0-9-]{10}' "$GH_LOG")" = "$(wc -l < "$GH_LOG" | tr -d ' ')" ] || fail "a query without an end date"
  grep -oE '[0-9-]{10}\.\.[0-9-]{10}' "$GH_LOG" | sort -u
}
[ "$(periods --days 30)" = "$(day 30)..$(day 0)" ] || fail "current period"
[ "$(periods --days 30 --previous)" = "$(day 60)..$(day 31)" ] || fail "previous period"
[ "$(periods --previous)" = "$(day 60)..$(day 31)" ] || fail "previous period without --days"

# --- names of commands that no longer exist ---
if grep -rn "setup-""project" "$ROOT" --exclude-dir=.git --exclude-dir=generated; then fail "a file mentions a command that no longer exists"; fi

echo "kit reports test passed"
