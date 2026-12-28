// Checks that the kit's text points only to things that exist, and stays short enough to be read.
// The valid names come from the kit itself, so a new skill, mode, command or pack needs no change here.
// False alarm? Write a <placeholder> instead of a made-up name, or add another tool's command to OTHER_TOOLS.
// Usage: node tests/kit-text.mjs [kit folder]     Prints <file>:<line>: <problem> and exits 1 when it finds any.
import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';

const kit = path.resolve(process.argv[2] ?? path.join(import.meta.dirname, '..'));
const MAX_LINES = { skill: 80, pack: 45 };
const MAX_RULES_BYTES = 7000; // AGENTS.md is loaded in every session of every project
const OTHER_TOOLS = ['security-review']; // commands with a hyphen that belong to an agent, not to the kit
const PROJECT_MODES = ['product', 'prototype', 'sandbox']; // the other thing the kit calls a mode
const BUILT = 'claude/generated'; // made by install.sh, never in git

// Names are compared with this list, not with the disk: a Mac would accept the wrong capitals.
const files = execFileSync('git', ['-C', kit, 'ls-files', '-z', '--cached', '--others', '--exclude-standard'], { encoding: 'utf8' })
  .split('\0').filter((f) => f && existsSync(path.join(kit, f)));
const known = new Set([BUILT]);
for (const f of files) for (let p = f; p !== '.'; p = path.posix.dirname(p)) known.add(p);
const read = (f) => readFileSync(path.join(kit, f), 'utf8');

const folderOf = new Map(files.map((f) => f.match(/^((?:skills|admin)\/([^/]+))\/SKILL\.md$/)).filter(Boolean).map((m) => [m[2], m[1]]));
const hasModes = (skill) => known.has(`${folderOf.get(skill)}/modes`);
const allModes = new Set(files.map((f) => f.match(/^(?:skills|admin)\/[^/]+\/modes\/([^/]+)\.md$/)?.[1]).filter(Boolean));
const packs = files.filter((f) => /^stacks\/[^/]+\.md$/.test(f) && f !== 'stacks/README.md');
const script = read('bin/kit');
const commands = new Set([...script.matchAll(/"\$cmd" = ([a-z]+)/g), ...script.matchAll(/^ {2}([a-z]+)\)$/gm)].map((m) => m[1]));

const problems = [];
const report = (file, line, text) => problems.push(`${file}:${line}: ${text}`);

function checkPath(file, line, written) {
  const target = written.replace(/[/.]+$/, '');
  const from = target.startsWith('modes/') ? file.match(/^(skills|admin)\/[^/]+\//)?.[0] ?? '' : '';
  if (!known.has(from + target)) report(file, line, `there is no ${from}${target}`);
}

function checkLine(file, n, text, inBlock) {
  // Skills: any k-name or ka-name, and any other /name-with-a-hyphen that is not part of a path.
  for (const [, name] of text.matchAll(/(?<![\w-])(ka?-[a-z]+(?:-[a-z]+)*)/g)) {
    if (!folderOf.has(name)) report(file, n, `there is no skill ${name}`);
  }
  for (const [, name] of text.matchAll(/(?<![^\s`("'])\/([a-z]+(?:-[a-z]+)+)(?![\w/.-])/g)) {
    if (!/^ka?-/.test(name) && !OTHER_TOOLS.includes(name)) report(file, n, `there is no command /${name}`);
  }
  // Modes named on their own: in a skill's table row, and as `name` mode.
  const row = text.match(/^\| `\/(ka?-[a-z-]+)` \|/)?.[1];
  if (row && hasModes(row)) {
    for (const [, word] of text.matchAll(/`([a-z]+)`/g)) {
      if (!known.has(`${folderOf.get(row)}/modes/${word}.md`)) report(file, n, `/${row} has no mode ${word}`);
    }
  }
  for (const [, word] of text.matchAll(/`([a-z]+)` mode\b/g)) {
    if (!allModes.has(word) && !PROJECT_MODES.includes(word)) report(file, n, `no skill has a mode ${word}`);
  }
  // Packs named on their own: in a sentence about problem packs, and after Stacks:
  const lists = [...text.matchAll(/problem packs[^.]*/gi)].flatMap(([s]) => [...s.matchAll(/`([a-z][a-z-]*)`/g)].map((m) => m[1]));
  for (const [, names] of text.matchAll(/\bStacks: ([a-z][a-z-]*(?:, [a-z][a-z-]*)*)/g)) lists.push(...names.split(', '));
  for (const name of lists) if (!known.has(`stacks/${name}.md`)) report(file, n, `there is no pack ${name}`);
  // Modes and kit commands: only at the start of `code` or of a line in a code block, so ordinary words do not count.
  const starts = [...text.matchAll(/`([^`]+)`/g)].map((m) => m[1]);
  if (inBlock) starts.push(text.trim());
  for (const code of starts) {
    const [, skill, mode] = code.match(/^[/$](ka?-[a-z-]+) ([a-z]+)\b/) ?? [];
    if (skill && hasModes(skill) && !known.has(`${folderOf.get(skill)}/modes/${mode}.md`)) report(file, n, `/${skill} has no mode ${mode}`);
    const command = code.match(/^kit ([a-z]+)\b/)?.[1];
    if (command && !commands.has(command)) report(file, n, `there is no command kit ${command}`);
    const run = code.match(/^(?:node|sh) ((?:tests|bin|hooks|claude)\/[\w./-]+)/)?.[1];
    if (run) checkPath(file, n, run);
  }
  // Files. Under docs/ only the kit's own (docs/NAME.md): deeper paths are examples from a project.
  for (const [, p] of text.matchAll(/~\/GIT\/agent-kit\/([\w./-]*[\w/])(?![\w<*$-])/g)) checkPath(file, n, p);
  for (const [, p] of text.matchAll(/`((?:skills|stacks|modes|templates|admin|bin|hooks|claude|tests)\/[\w./-]*|docs\/[\w-]+\.md)`/g)) checkPath(file, n, p);
  for (const [, name] of text.matchAll(/`([a-z][a-z-]*\.md)`/g)) checkPath(file, n, `stacks/${name}`);
  if (!file.endsWith('.md')) return;
  for (const [, link] of text.matchAll(/\]\((?![a-z]+:|#)([^)#\s]+)/g)) checkPath(file, n, path.posix.join(path.posix.dirname(file), link));
}

for (const file of files) {
  if (file.startsWith('tests/') || file === 'LICENSE') continue; // tests hold wrong names on purpose
  let inBlock = false;
  read(file).split('\n').forEach((text, i) => {
    if (/^\s*```/.test(text)) { inBlock = !inBlock; return; }
    checkLine(file, i + 1, text, inBlock);
  });
}

const rules = read('AGENTS.md');
for (const skill of folderOf.keys()) if (!rules.includes(`| \`/${skill}\` |`)) report('AGENTS.md', 1, `the skill tables do not list /${skill}`);
const index = read('stacks/README.md').split('\n').filter((l) => l.startsWith('|')).join('\n');
for (const pack of packs) {
  if (!index.includes(`\`${path.basename(pack)}\``)) report('stacks/README.md', 1, `the table does not list ${path.basename(pack)}`);
}

const checkLength = (file, max) => {
  const lines = read(file).trimEnd().split('\n').length;
  if (lines > max) report(file, max + 1, `too long: ${lines} lines, at most ${max}`);
};
for (const folder of folderOf.values()) checkLength(`${folder}/SKILL.md`, MAX_LINES.skill);
for (const pack of packs) checkLength(pack, MAX_LINES.pack);
const rulesBytes = Buffer.byteLength(rules);
if (rulesBytes > MAX_RULES_BYTES) report('AGENTS.md', rules.trimEnd().split('\n').length, `too long: ${rulesBytes} bytes, at most ${MAX_RULES_BYTES}`);

if (problems.length) {
  console.error(problems.join('\n'));
  console.error(`\nkit text check: ${problems.length} to fix`);
  process.exit(1);
}
console.log(`kit text check passed (${folderOf.size} skills, ${packs.length} packs, ${commands.size} commands)`);
