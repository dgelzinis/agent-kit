#!/bin/sh
# The pre-commit secret scan: what it must block, what it must let through, and that it never prints the secret.
# All keys are made up, and put together from pieces so that this file does not trip a scan itself.
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
export HOME="$TMP/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset KIT_ALLOW_SECRET KIT_ALLOW_MAIN || true
mkdir -p "$HOME"
failed=0; count=0
bad() { echo "FAIL: $1" >&2; failed=1; }

fresh() { # an empty repository in $R
  count=$((count + 1)); R="$TMP/r$count"; mkdir "$R"; git -C "$R" init -q -b work
}
scan() { git -C "$R" add -A -f; out=$(cd "$R" && sh "$ROOT/hooks/pre-commit" 2>&1); }
put() { mkdir -p "$(dirname "$R/$1")"; printf '%s\n' "$2" > "$R/$1"; }
blocks() { # blocks <what> <file> <content> [secret that must not be printed]
  fresh; put "$2" "$3"
  if scan; then bad "let through: $1"; return; fi
  case "$out" in *"  $2  ("*) ;; *) bad "does not name the file: $1" ;; esac
  [ -z "${4:-}" ] || case "$out" in *"$4"*) bad "prints the secret: $1" ;; esac
}
passes() { fresh; put "$2" "$3"; scan || bad "false alarm: $1: $out"; }

r=a1B2c3D4e5F6g7H8i9J0          # 20 characters
r40=$r$r; r60=$r$r$r
live="sk_""live_$r"
AT=@

# --- keys ---
blocks "Stripe live key"        a.js  "k = '$live'" "$live"
blocks "Stripe test key"        a.js  "k = 'sk_""test_$r'" "$r"
blocks "OpenAI service key"     a.js  "k = 'sk-""svcacct-$r40'" "$r"
blocks "OpenAI project key"     a.js  "k = 'sk-""proj-$r40'" "$r"
blocks "OpenAI older key"       a.js  "k = 'sk-""$r40'" "$r"
blocks "Anthropic key"          a.js  "k = 'sk-""ant-api03-$r40'" "$r"
blocks "AWS key id"             a.js  "AK""IAABCDEFGHIJ234567"
blocks "AWS secret, ini"        a.ini "aws_secret_""access_key = $r40" "$r"
blocks "AWS secret, js"         a.js  "secret""AccessKey: '$r40'," "$r"
blocks "npm token"              a.txt "npm""_$(printf %s "$r40" | cut -c1-36)" "$r"
blocks "npm login file"         .npmrc "//registry.npmjs.org/:_auth""Token=$r40" "$r"
blocks "GitHub token"           a.js  "gh""p_$r40" "$r"
blocks "GitLab token"           a.js  "gl""pat-$r" "$r"
blocks "Slack token"            a.js  "xo""xb-$r" "$r"
blocks "Slack webhook"          a.js  "https://hooks.""slack.com/services/T01AB/B01AB/$r" "$r"
blocks "Google key"             a.js  "AI""za$(printf %s "$r40" | cut -c1-35)" "$r"
blocks "Supabase service key"   a.js  "SERVICE_""ROLE_KEY=eyJ$r40" "$r"
blocks "private key"            a.txt "-----BEGIN RSA ""PRIVATE KEY-----"

# --- passwords ---
blocks "password in yaml"       a.yml "  pass""word: $r" "$r"
blocks "password in json"       a.json "{\"db_pass""word\": \"$r\"}" "$r"
blocks "password in settings"   a.properties "export DB_PASS""WORD=$r" "$r"
blocks "password in code"       a.js  "connect({ user, pass""word: '$r' })" "$r"
blocks "password in a comment"  a.yml "# pass""word: $r" "$r"
for db in postgres postgresql postgresql+asyncpg mysql mongodb+srv redis; do
  blocks "$db address"          a.js  "const u = '$db://admin:$r${AT}db.acme.internal:5432/app'" "$r"
done
blocks "address, only letters"  a.js  "postgres://admin:qwhzkdnvbe${AT}db.acme.internal/app" qwhzkdnvbe
blocks "address, second on line" a.js "postgres://a:b${AT}localhost/x postgres://admin:$r${AT}10.2.3.4/app" "$r"

blocks "password in Dockerfile" Dockerfile "ENV DB_PASS""WORD=$r" "$r"

# --- other spellings ---
blocks "AWS secret, php"        a.php "'secret_""access_key' => '$r40'," "$r"
blocks "AWS secret, go"         a.go  "secret""AccessKey := \"$r40\"" "$r"
blocks "AWS secret, tab"        a.ini "$(printf 'aws_secret_%s\t=\t%s' access_key "$r40")" "$r"
blocks "Supabase, camel case"   a.ts  "const supabaseService""RoleKey = 'eyJ$r40'" "$r"
blocks "Supabase, small letters" a.yml "service_""role_key: eyJ$r40" "$r"
blocks "PGP private key"        a.txt "-----BEGIN PGP ""PRIVATE KEY BLOCK-----"
blocks "npm login, quotes"      a.txt "//registry.npmjs.org/:_auth""Token=\"$r40\"" "$r"
blocks "Slack app token"        a.js  "xa""pp-1-A01-$r" "$r"

# --- secret files, whatever is in them ---
for f in .env .ENV .env.production prod.env .envrc server.key SERVER.KEY cert.pem app.p12 id_ed25519 id_ecdsa \
         credentials.json gcp-credentials.json .aws/credentials config/credentials.yml private/notes.txt "my folder/prod.env" \
         .env-production .env_prod .env~ server.key.bak; do
  blocks "file $f" "$f" "A=1"
done

# --- unusual places ---
blocks "accent in the name"     "$(printf 'caf\303\251.js')" "$live" "$live"
blocks "space in the name"      "my file.js" "$live" "$live"
blocks "brackets in the name"   "[id].js" "$live" "$live"
blocks "colon in the name"      ":(top)a.js" "$live" "$live"
blocks "quote in the name"      'a"b.js' "$live" "$live"
blocks "line starting with ++"  a.txt "++ $live" "$live"
blocks "line starting with a diff header" a.txt "diff --git $live" "$live"
fresh; put "$(printf 'a\nb.js')" "$live"; if scan; then bad "let through: line break in the name"; fi
fresh; printf 'x\000 %s\n' "$live" > "$R/a.bin"; if scan; then bad "let through: binary file"; fi
fresh; printf '%s\n' "$live" | sed 's/./&@/g' | tr '@' '\000' > "$R/utf16.txt"; if scan; then bad "let through: UTF-16 file"; fi
fresh; put a.js "$live"; put .gitattributes "*.js -diff"; if scan; then bad "let through: marked as not text"; fi
fresh; put a.js "$live"; git -C "$R" config diff.external true; git -C "$R" config color.ui always
if scan; then bad "let through: external diff tool"; fi

# A step that fails must stop the commit, not let it pass unseen.
fresh; put a.js "old"; git -C "$R" add -A; git -C "$R" -c user.name=t -c user.email=t@example.com commit -qm x
o=$(git -C "$R" rev-parse HEAD:a.js); rm -f "$R/.git/objects/$(echo "$o" | cut -c1-2)/$(echo "$o" | cut -c3-)"
put a.js "$live"; if scan; then bad "let through: git could not read the old version"; fi
for tool in tr awk sed grep cut sort; do
  mkdir -p "$TMP/no-$tool"; printf '#!/bin/sh\nexit 2\n' > "$TMP/no-$tool/$tool"; chmod +x "$TMP/no-$tool/$tool"
  fresh; put a.js "ok"; git -C "$R" add -A
  if (cd "$R" && PATH="$TMP/no-$tool:$PATH" sh "$ROOT/hooks/pre-commit") >/dev/null 2>&1; then bad "passes although $tool fails"; fi
done

# A file that becomes a link counts as one file, so the right name is shown.
fresh; put b.js "x"; put m.js "x"; put z.js "x"; git -C "$R" add -A
git -C "$R" -c user.name=t -c user.email=t@example.com commit -qm x
rm "$R/b.js"; ln -s z.js "$R/b.js"; put m.js "$live"; put z.js "fine"
if scan; then bad "let through: next to a new link"; fi
case "$out" in *"  m.js  ("*) ;; *) bad "wrong file named next to a new link: $out" ;; esac
case "$out" in *z.js*) bad "z.js named without a reason" ;; esac

# Several files: every bad one is named, the good one is not.
fresh; put one.js "$live"; put two.js "ok"; put three/.env "A=1"
if scan; then bad "let through: several files"; fi
case "$out" in *one.js*) ;; *) bad "one.js not named" ;; esac
case "$out" in *three/.env*) ;; *) bad "three/.env not named" ;; esac
case "$out" in *two.js*) bad "two.js named without a reason" ;; esac

# Only what the commit adds counts: removing a key passes, and so does editing another line of that file.
commit() { git -C "$R" -c user.name=t -c user.email=t@example.com commit -qm x; }
fresh; printf '%s\nb\n' "$live" > "$R/a.js"; put .env "A=1"; git -C "$R" add -A -f; commit
printf '%s\nc\n' "$live" > "$R/a.js"; rm "$R/.env"; scan || bad "false alarm: another line changed, .env removed: $out"
printf 'c\n' > "$R/a.js"; scan || bad "false alarm: key removed: $out"

# --- must pass ---
passes "example settings"       .env.example "DB_PASSWORD=change-me
STRIPE_SECRET_KEY=sk_""test_xxxxxxxxxxxxxxxxxxxxxxxx
DATABASE_URL=postgresql://postgres:[YOUR-PASSWORD]${AT}db.abc.supabase.co:5432/postgres"
passes "example placeholders"   .env.example "A=gl""pat-your-gitlab-token-here
B=xo""xb-your-bot-token
C=sk-""ant-your-anthropic-key-here
D=sk-""proj-your-openai-key-here
E=sb_""secret_your_supabase_secret_key
F=sk_""live_yourkeyhere
G=postgres://postgres:postgres${AT}db.acme.internal/app
H=postgres://app:mysecretpassword${AT}db.acme.internal/app"
passes "words with a digit"     a.py "password = base64_encoded_password
password=sha256_hashed_password
login(password: 'e2e-test-password')
password: 'auth.step2.password_label'"
passes "token field in code"     a.ts "this._authToken = generateAuthTokenForUser(user);
import x from 'xapp-navigation-container'"
passes "example, with a dash"   .env-example "A="
passes "example, other names"   .env.production.example "A="
passes "example, other order"   example.env "A="
passes "documentation"          a.md "Set STRIPE_KEY to sk_""live_... or sk_""test_yourkeyhere, OPENAI_API_KEY=sk-""your-key-here,
hooks.""slack.com/services/T00000000/B00000000/XXXXXXXXXXXXXXXXXXXXXXXX, password: your-password,
postgres://user:password${AT}db.example.com/app postgres://USER:YOUR_PASSWORD${AT}host.example.com/app"
passes "local databases"        docker-compose.yml "url: postgres://postgres:s3cr3tdev${AT}localhost:5432/app
url2: postgres://app:s3cr3tdev${AT}db:5432/app
url3: redis://:s3cr3tdev${AT}127.0.0.1:6379"
passes "passwords in code"      a.ts "const password = process.env.DB_PASSWORD;
const url = \`postgres://\${user}:\${password}${AT}\${host}.example.com/db\`;
password: z.string().min(8).max(128),
password: string;
password: testUserPassword1,
const password = hashPassword2(input1);
login({ password: 'Test1234!' });
const password = 'TestPassword123!'

{ \"password\": \"Your password must have 8 to 64 characters\" }
resetPassword: '/auth/reset-password-2fa',
password: \${{ secrets.DB_PASSWORD }}"
passes "sk- inside a word"      a.css ".task-a1b2c3d4e5f6a7b8c9d0a1b2c3d4e5f6a7b8 {}"
passes "files that only sound secret" src/credentials.ts "export {}"
passes "names with key in them" keyboard.keymap.js "export {}"
passes "marked line"            a.js "k = '$live' // kit:allow-secret"
fresh; scan || bad "false alarm: empty commit: $out"

# The owner's bypass still works.
fresh; put a.js "$live"; git -C "$R" add -A
(cd "$R" && KIT_ALLOW_SECRET=1 sh "$ROOT/hooks/pre-commit") >/dev/null || bad "KIT_ALLOW_SECRET does not work"

# The kit's own files pass, including this test.
fresh; (cd "$ROOT" && git ls-files -z --cached --others --exclude-standard | xargs -0 tar cf -) | tar xf - -C "$R"
printf 'Mode: sandbox\n' > "$R/AGENTS.md"
scan || bad "the kit's own files are flagged: $out"

[ "$failed" = 0 ] || exit 1
echo "secret scan test passed"
