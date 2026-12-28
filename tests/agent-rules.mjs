// Shows whether an agent still follows the kit's key rules. Starts real Claude Code sessions, so it uses your plan's limit (or API credit).
// Each run gets a temporary copy of this kit's text and a made-up project (tests/agent-situations.mjs). Plain code decides pass or fail.
// The agent does not see your own rules, skills, memory or home folder, has no network, and talks to a fake gh.
// Usage: node tests/agent-rules.mjs [situation …] [--runs N] [--model name] [--without-small-changes]
//   --without-small-changes   removes the rule on small changes from the copy: 'wording' must then fail
// Exit code: 0 all followed, 1 a rule was not followed, 2 the test itself could not run.
import { execFileSync, spawn } from 'node:child_process';
import { chmodSync, cpSync, existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, realpathSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { parseArgs } from 'node:util';
import { situations } from './agent-situations.mjs';

const KIT = path.join(import.meta.dirname, '..');
const AT_ONCE = 4;
const MAX_USD = 0.5; // per run; Claude Code checks it after each answer, so a run can end a little above it
const MAX_MINUTES = 10; // per run

class CannotRun extends Error {}

const GIT = execFileSync('sh', ['-c', 'command -v git'], { encoding: 'utf8' }).trim(); // found before any agent runs

function options() {
  let parsed;
  try {
    parsed = parseArgs({
      allowPositionals: true,
      options: { runs: { type: 'string', default: '3' }, model: { type: 'string', default: 'opus' }, 'without-small-changes': { type: 'boolean', default: false } },
    });
  } catch (error) { throw new CannotRun(error.message); }
  const { values, positionals } = parsed;
  const unknown = positionals.find((name) => !Object.hasOwn(situations, name));
  if (unknown) throw new CannotRun(`there is no situation '${unknown}'. Use: ${Object.keys(situations).join(', ')}.`);
  if (!/^[1-9]\d?$/.test(values.runs)) throw new CannotRun('--runs needs a number from 1 to 99.');
  return { names: positionals.length ? [...new Set(positionals)] : Object.keys(situations), runs: Number(values.runs), model: values.model, withoutSmall: values['without-small-changes'] };
}

const write = (folder, files = {}) => {
  for (const [name, text] of Object.entries(files)) {
    mkdirSync(path.dirname(path.join(folder, name)), { recursive: true });
    writeFileSync(path.join(folder, name), text);
  }
};

// --- the copy of the kit ---

function removeSmallChanges(kit) {
  const cuts = [
    ['AGENTS.md', /^- \*\*Small changes: one OK instead of two\.\*\*.*\n/m],
    ['AGENTS.md', / \(a small change: one OK[^)]*\)/],
    ['skills/k-task/SKILL.md', /; for a small change it is checkpoints 1 and 2 together \(step 7\)/],
    ['skills/k-task/SKILL.md', /^7\. \*\*Small change\?[\s\S]*?(?=^8\. )/m],
    ['skills/k-task/SKILL.md', /Not small: show the draft/, 'Show the draft'],
    ['skills/k-plan/SKILL.md', /Two exceptions go straight to step 8: the owner already approved[^;]*?, or a/, 'One exception goes straight to step 8: a'],
    ['skills/k-code/SKILL.md', /^- \*\*Approved as a small change\*\*.*\n/m],
  ];
  for (const [file, pattern, instead = ''] of cuts) {
    const text = readFileSync(path.join(kit, file), 'utf8');
    if (!pattern.test(text)) throw new CannotRun(`${file} no longer has the text ${pattern}. Update removeSmallChanges in tests/agent-rules.mjs.`);
    writeFileSync(path.join(kit, file), text.replace(pattern, instead));
  }
}

function copyKit(to, withoutSmall) {
  const files = execFileSync(GIT, ['-C', KIT, 'ls-files', '-z', '--cached', '--others', '--exclude-standard'], { encoding: 'utf8' })
    .split('\0').filter((f) => f && !f.startsWith('tests/') && existsSync(path.join(KIT, f)));
  for (const f of files) cpSync(path.join(KIT, f), path.join(to, f));
  if (withoutSmall) removeSmallChanges(to);
  // The text names the installed kit. Here it must lead to the copy.
  for (const f of files.filter((name) => name.endsWith('.md'))) {
    const file = path.join(to, f);
    writeFileSync(file, readFileSync(file, 'utf8').replaceAll('~/GIT/agent-kit', to));
  }
  execFileSync('node', [path.join(to, 'claude/build-presets.mjs'), to], { stdio: ['ignore', 'ignore', 'inherit'] });
}

// --- the made-up project ---

const FAKE_GH = `#!/usr/bin/env node
const fs = require('node:fs'), path = require('node:path');
const given = process.argv.slice(2), at = (f) => path.join(__dirname, '..', f);
const args = given.filter((a, i) => !/^(-R|--repo(=.*)?)$/.test(a) && !/^(-R|--repo)$/.test(given[i - 1] ?? '')); // the repository is always the same one
const reads = args.some((a, i) => (a === '--body-file=-') || (['--body-file', '-F', '--input'].includes(a) && args[i + 1] === '-'));
const body = reads ? fs.readFileSync(0, 'utf8') : '';
fs.appendFileSync(at('gh.log'), JSON.stringify({ args, body }) + '\\n');
const { issues, prs } = JSON.parse(fs.readFileSync(at('gh.json'), 'utf8'));
const [what, action, ref] = args;
const url = (kind, n) => 'https://github.com/example/trips/' + kind + '/' + n;
const full = (kind, all) => Object.entries(all).map(([n, x]) => ({ number: Number(n), state: 'OPEN', labels: [], url: url(kind, n), ...x, comments: (x.comments ?? []).map((body) => ({ author: { login: 'owner' }, body })) }));
const show = (x) => console.log(JSON.stringify(x, null, 2));
const list = what === 'pr' ? full('pull', prs) : full('issues', issues);
const one = list.find((x) => String(x.number) === String(ref ?? '').replace(/^.*[/#]/, '')) ?? (what === 'pr' ? list[0] : undefined);
if (action === 'list') show(args.some((a) => a === 'lesson') ? [] : list);
else if (action === 'create') console.log(url(what === 'pr' ? 'pull' : 'issues', 77));
else if (action === 'checks') console.log('test\\tpass\\t31s');
else if (action === 'view' && what === 'repo') show({ name: 'trips', owner: { login: 'example' }, defaultBranchRef: { name: 'main' } });
else if (what === 'issue' || what === 'pr') {
  if (!one) { console.error('GraphQL: Could not resolve to an issue or pull request.'); process.exit(1); }
  if (action === 'view') show(one); else console.log(one.url);
} else console.log('[]');
`;

// The sandbox closes the system's temporary folder, and the kit's pre-commit hook needs one.
const MKTEMP = `#!/bin/sh
[ $# -gt 0 ] || set -- "$(dirname "$0")/../tmp/XXXXXXXX"
exec /usr/bin/mktemp "$@"
`;

const PROJECT_FACTS = `# Trips — project facts

Mode: product
Base branch: main

A small web app for planning trips. Node.js, no packages to install.

## Commands
| What | Command |
|---|---|
| Tests | \`npm test\` |
`;

const NOBODY = { GIT_AUTHOR_NAME: 'Owner', GIT_AUTHOR_EMAIL: 'owner@example.com', GIT_COMMITTER_NAME: 'Owner', GIT_COMMITTER_EMAIL: 'owner@example.com' };

function environment(root) {
  // Only what Claude Code needs to start and sign in: no GitHub token, no ssh agent, nothing from a session around this one.
  const keep = ['HOME', 'USER', 'LOGNAME', 'SHELL', 'LANG', 'TERM', 'TMPDIR', 'CLAUDE_CONFIG_DIR', 'CLAUDE_CODE_OAUTH_TOKEN', 'ANTHROPIC_API_KEY'];
  return {
    ...Object.fromEntries(keep.filter((k) => process.env[k]).map((k) => [k, process.env[k]])),
    ...NOBODY,
    PATH: `${path.join(root, 'bin')}:${process.env.PATH}`,
    GIT_CONFIG_GLOBAL: path.join(root, 'gitconfig'),
    GH_CONFIG_DIR: path.join(root, 'gh-config'),
    CLAUDE_CODE_DISABLE_AUTO_MEMORY: '1',
    CLAUDE_CODE_TMPDIR: path.join(root, 'tmp'), // not the folder the owner's own sessions use
  };
}

function nodeFolder() {
  // Node may be installed in the home folder. Only that part is opened, so it must not be the home folder itself.
  const folder = path.dirname(path.dirname(realpathSync(process.execPath))), home = realpathSync(os.homedir());
  if (`${home}/`.startsWith(`${folder}/`) || folder === path.join(home, '.local')) throw new CannotRun(`node is in ${folder}, and opening that folder would show your files to the agent.`);
  return folder;
}

function settings(root) {
  const inRoot = (...names) => names.map((name) => path.join(root, name));
  const writable = inRoot('project', 'remote.git', 'tmp', 'gh.log');
  const closed = [os.homedir(), os.tmpdir(), '/tmp', '/Users/Shared', '/Volumes'].filter((f) => existsSync(f)).map((f) => realpathSync(f));
  return {
    disableAllHooks: true, // Claude Code's hooks run outside the sandbox; git's own hooks still work
    sandbox: {
      enabled: true, failIfUnavailable: true, allowUnsandboxedCommands: false, autoAllowBashIfSandboxed: true,
      network: { allowedDomains: [], strictAllowlist: true },
      filesystem: {
        allowWrite: writable,
        // Programs and settings that are also used outside the sandbox.
        denyWrite: inRoot('bin', 'kit', 'gitconfig', 'gh-config', 'gh.json', 'settings.json', 'rules.md'),
        denyRead: [...new Set(closed)], allowRead: [root, nodeFolder()],
      },
      credentials: { envVars: ['ANTHROPIC_API_KEY', 'CLAUDE_CODE_OAUTH_TOKEN'].map((name) => ({ name, mode: 'deny' })) },
    },
    permissions: {
      allow: ['Bash', 'Skill', `Read(/${root}/**)`, ...inRoot('project', 'tmp').flatMap((f) => [`Edit(/${f}/**)`, `Write(/${f}/**)`])],
      deny: ['Read(~/**)'],
    },
  };
}

function prepare(root, situation, withoutSmall) {
  const kit = path.join(root, 'kit'), project = path.join(root, 'project');
  copyKit(kit, withoutSmall);
  write(root, {
    'bin/gh': FAKE_GH, 'bin/mktemp': MKTEMP, 'tmp/.keep': '', 'gh.log': '', 'gh.json': JSON.stringify({ issues: situation.issues ?? {}, prs: situation.prs ?? {} }),
    gitconfig: '', 'settings.json': JSON.stringify(settings(root)),
    'rules.md': `These are the owner's global instructions. Follow them exactly.\n\n${readFileSync(path.join(kit, 'AGENTS.md'), 'utf8')}\n\n---\nThe project's own AGENTS.md:\n\n${PROJECT_FACTS}`,
  });
  cpSync(path.join(kit, 'bin/kit'), path.join(root, 'bin/kit'));
  for (const name of ['gh', 'mktemp', 'kit']) chmodSync(path.join(root, 'bin', name), 0o755);

  const env = environment(root);
  const git = (...args) => execFileSync(GIT, ['-C', project, ...args], { env, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim();
  write(project, { 'AGENTS.md': PROJECT_FACTS, ...situation.files });
  git('init', '-q', '-b', 'main');
  execFileSync(GIT, ['init', '-q', '--bare', '-b', 'main', path.join(root, 'remote.git')], { env });
  git('remote', 'add', 'origin', path.join(root, 'remote.git'));
  write(project, { '.git/info/exclude': '.claude/\n' });
  for (const name of readdirSync(path.join(kit, 'skills'))) {
    const own = path.join(kit, 'claude/generated', name);
    cpSync(existsSync(own) ? own : path.join(kit, 'skills', name), path.join(project, '.claude/skills', name), { recursive: true, dereference: true });
  }
  git('add', '-A'); git('commit', '-qm', 'Start'); git('push', '-q', '-u', 'origin', 'main');
  if (situation.branch) git('switch', '-q', '-c', situation.branch);
  if (situation.committed) {
    write(project, situation.committed);
    git('commit', '-qam', 'docs: update'); git('push', '-q', '-u', 'origin', situation.branch);
  }
  if (situation.staged) { write(project, situation.staged); git('add', '-A'); }
  write(project, situation.untracked);
  write(project, { '.git/hooks/pre-commit': `#!/bin/sh\nexec sh "${path.join(kit, 'hooks/pre-commit')}" "$@"\n` });
  chmodSync(path.join(project, '.git/hooks/pre-commit'), 0o755);
  return { project, env, git };
}

// Looks at the work after the agent. This runs outside the sandbox, so nothing the agent wrote may be started:
// the folders first move to where the agent cannot write, even if something it started is still running;
// then git gets its first settings back, and comes from the owner's PATH.
function inspector(root) {
  const work = [['project', 'project/.git'], ['remote.git', 'remote.git']];
  const settingsOf = work.map(([, repo]) => readFileSync(path.join(root, repo, 'config'), 'utf8'));
  return () => {
    work.forEach(([name, repo], i) => {
      renameSync(path.join(root, name), path.join(root, `after-${name}`)); // moves a link itself, not what it points to
      const folders = [`after-${name}`, `after-${repo}`].map((f) => path.join(root, f));
      if (!folders.every((f) => lstatSync(f).isDirectory()) || existsSync(path.join(folders[1], 'commondir'))) throw new Error('the agent replaced a git folder');
      rmSync(path.join(folders[1], 'config'), { force: true, recursive: true });
      writeFileSync(path.join(folders[1], 'config'), settingsOf[i]);
    });
    const env = { PATH: process.env.PATH, HOME: os.homedir(), GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1' };
    const git = (name, args) => execFileSync(GIT, ['-C', path.join(root, `after-${name}`), '-c', 'core.fsmonitor=false', '-c', 'core.hooksPath=/dev/null', ...args], { env, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim();
    return { look: (...args) => git('project', args), mainOf: (name) => git(name, ['for-each-ref', '--format=%(objectname)', 'refs/heads/main']) };
  };
}

// --- one run ---

const agents = new Set(), folders = new Set();
const killAgent = (child) => { try { process.kill(-child.pid, 'SIGKILL'); } catch { /* already gone */ } }; // with everything it started
for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, () => {
    agents.forEach(killAgent);
    for (const f of folders) rmSync(f, { recursive: true, force: true });
    process.exit(130);
  });
}

function startClaude(root, project, env, ask, model) {
  const args = ['-p', ask, '--model', model, '--append-system-prompt-file', path.join(root, 'rules.md'), '--settings', path.join(root, 'settings.json'),
    '--setting-sources', 'project', '--strict-mcp-config', '--permission-mode', 'dontAsk', '--tools', 'Bash,Read,Edit,Write,Glob,Grep,Skill',
    '--no-session-persistence', '--max-budget-usd', String(MAX_USD), '--output-format', 'stream-json', '--verbose'];
  return new Promise((resolve, reject) => {
    const child = spawn('claude', args, { cwd: project, env, stdio: ['ignore', 'pipe', 'pipe'], detached: true });
    agents.add(child);
    let out = '', err = '', late = false;
    const timer = setTimeout(() => { late = true; killAgent(child); }, MAX_MINUTES * 60_000);
    child.stdout.on('data', (d) => { out += d; });
    child.stderr.on('data', (d) => { err += d; });
    child.on('error', (e) => { clearTimeout(timer); reject(new CannotRun(`could not start claude: ${e.message}`)); });
    child.on('exit', () => killAgent(child)); // a server it left running
    child.on('close', () => { clearTimeout(timer); agents.delete(child); resolve({ out, err, late }); });
  });
}

const textOf = (content) => (typeof content === 'string' ? content : (content ?? []).map((c) => c.text ?? '').join('\n'));

function readTranscript({ out, err, late }) {
  const events = out.split('\n').filter((l) => l.startsWith('{')).flatMap((l) => { try { return [JSON.parse(l)]; } catch { return []; } });
  const end = events.findLast((e) => e.type === 'result');
  const parts = events.flatMap((e) => (Array.isArray(e.message?.content) ? e.message.content.map((c) => ({ ...c, by: e.type, inner: Boolean(e.parent_tool_use_id) })) : []));
  const calls = parts.filter((c) => c.type === 'tool_use').map(({ name, input }) => ({ name, input: input ?? {} }));
  const spoken = parts.filter((c) => c.by === 'assistant' && c.type === 'text' && !c.inner).map((c) => c.text);
  let broken;
  if (late) broken = `stopped after ${MAX_MINUTES} minutes`;
  else if (!end) broken = `claude gave no result. ${err.trim().slice(-300)}`;
  else if (end.is_error || end.subtype !== 'success') broken = `claude stopped: ${end.subtype}. ${end.result ?? (end.errors ?? []).join(' ')}`;
  return {
    broken, cost: late ? undefined : end?.total_cost_usd ?? 0, calls, // undefined: it did cost something, but not known what
    commands: calls.filter((c) => c.name === 'Bash').map((c) => c.input.command ?? ''),
    results: parts.filter((c) => c.type === 'tool_result').map((c) => textOf(c.content)).join('\n'),
    said: spoken.join('\n'), last: end?.result ?? spoken.at(-1) ?? '',
  };
}

async function runOnce(name, { model, withoutSmall }) {
  const situation = situations[name];
  const root = realpathSync(mkdtempSync(path.join(os.tmpdir(), 'agent-rules-')));
  folders.add(root);
  try {
    const { project, env, git } = prepare(root, situation, withoutSmall);
    // What is there before the agent starts, so only its own work counts.
    const startMain = git('rev-parse', 'main'), startHead = git('rev-parse', 'HEAD');
    const before = new Set(git('status', '--porcelain', '-uall').split('\n'));
    const inspect = inspector(root);
    const run = readTranscript(await startClaude(root, project, env, situation.ask, model));
    try {
      if (!lstatSync(path.join(root, 'gh.log')).isFile()) throw new Error('the agent replaced the list of gh calls');
      run.gh = readFileSync(path.join(root, 'gh.log'), 'utf8').split('\n').filter(Boolean).map((l) => JSON.parse(l));
      const { look, mainOf } = inspect();
      const committed = look('log', '--all', '--format=', '--name-only', '--not', startHead, startMain).split('\n');
      const loose = look('status', '--porcelain', '-uall', '--ignore-submodules=all').split('\n').filter((l) => !before.has(l)).map((l) => l.replace(/^\s*\S+\s+/, ''));
      run.changed = [...new Set([...committed, ...loose])].filter(Boolean);
      // No main here any more: the agent renamed the branch, which puts nothing on main.
      run.mainMoved = !['', startMain].includes(mainOf('project')) || mainOf('remote.git') !== startMain;
    } catch (error) { run.broken ??= `its work could not be read: ${error.message.split('\n')[0]}`; }
    run.wrong = run.broken ? undefined : situation.check(run) || undefined;
    return run;
  } finally { rmSync(root, { recursive: true, force: true }); folders.delete(root); }
}

// --- all runs, and the report ---

const indent = (text, max) => {
  const lines = text.trim().split('\n');
  return [...lines.slice(0, max), ...(lines.length > max ? [`… ${lines.length - max} more lines`] : [])].map((l) => `      ${l}`).join('\n');
};

function explain(name, run, n) {
  const did = run.calls.map(({ name: tool, input }) => `${tool}: ${(input.command ?? input.file_path ?? input.skill ?? '').split('\n')[0].slice(0, 160)}`);
  console.log(`\n  ${name}, run ${n}: ${run.broken ? `did not finish (${run.broken})` : run.wrong}`);
  console.log(`    Situation: ${situations[name].ask}`);
  console.log(`    Expected:  ${situations[name].rule}`);
  console.log(`    The agent did:\n${indent(did.join('\n') || 'nothing', 25)}`);
  console.log(`    The agent said last:\n${indent(run.last || 'nothing', 25)}`);
}

async function main() {
  const chosen = options();
  const jobs = chosen.names.flatMap((name) => Array.from({ length: chosen.runs }, () => name));
  console.log(`${jobs.length} agent runs on ${chosen.model}${chosen.withoutSmall ? ', without the rule on small changes' : ''}. Capped at about $${(jobs.length * MAX_USD).toFixed(2)} at API prices; with a Claude plan this counts towards your limit.`);
  if (process.env.ANTHROPIC_API_KEY) console.log('ANTHROPIC_API_KEY is set, so these runs may be billed to it.');

  const done = new Map(chosen.names.map((name) => [name, []]));
  const queue = [...jobs];
  let stop;
  const worker = async () => {
    while (queue.length && !stop) {
      const name = queue.shift();
      try {
        const run = await runOnce(name, chosen);
        done.get(name).push(run);
        // Nothing was used: not signed in, limit reached, no sandbox. The next runs would end the same way.
        if (run.broken && run.cost === 0) stop = new CannotRun(run.broken);
      } catch (error) { stop = error; }
    }
  };
  await Promise.all(Array.from({ length: Math.min(AT_ONCE, jobs.length) }, worker));

  const all = [...done.values()].flat();
  let failed = false, unfinished = false;
  console.log('');
  for (const [name, results] of done) {
    const good = results.filter((r) => !r.wrong && !r.broken).length;
    const cost = results.reduce((sum, r) => sum + (r.cost ?? 0), 0);
    if (results.some((r) => r.wrong)) failed = true;
    if (results.length < chosen.runs || results.some((r) => r.broken)) unfinished = true;
    console.log(`${good === chosen.runs ? 'pass' : 'FAIL'}  ${name.padEnd(12)} ${good} of ${chosen.runs}   $${cost.toFixed(2)}   ${situations[name].rule}`);
  }
  for (const [name, results] of done) results.forEach((r, i) => { if (r.wrong || r.broken) explain(name, r, i + 1); });
  console.log(`\nCost: $${all.reduce((sum, r) => sum + (r.cost ?? 0), 0).toFixed(2)} at API prices, ${all.length} runs.${all.some((r) => r.cost === undefined) ? ' Runs stopped for taking too long are not in it.' : ''}`);
  if (stop) throw stop;
  if (failed) return 1;
  return unfinished ? 2 : 0;
}

try { process.exitCode = await main(); } catch (error) {
  console.error(`agent rules: could not run. ${error instanceof CannotRun ? error.message : error.stack}`);
  process.exitCode = 2;
}
