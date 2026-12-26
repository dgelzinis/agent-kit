// Builds Claude Code's own copy of each skill whose level is high or low, with the model and effort filled in.
// Run by install.sh. Writes only to claude/generated/ (not committed). Usage: node build-presets.mjs <kit folder>
// With --check it writes nothing and exits 1 when the copies are missing or out of date (used by kit check).
import fs from 'node:fs';
import path from 'node:path';

const MODELS = ['opus', 'sonnet', 'haiku', 'fable'];
const LEVELS = ['low', 'medium', 'high'];
const EFFORTS = ['low', 'medium', 'high', 'xhigh', 'max'];

const kit = process.argv[2];
const checkOnly = process.argv[3] === '--check';
const out = path.join(kit, 'claude', 'generated');

function fail(message) {
  console.error(`agent-kit: ${message}\nNothing was installed.`);
  process.exit(1);
}

const presetOf = new Map();
fs.readFileSync(path.join(kit, 'claude/models.conf'), 'utf8').split('\n').forEach((line, i) => {
  const cells = line.replace(/#.*/, '').trim().split(/\s+/);
  if (cells[0] === '') return;
  const [level, model, effort] = cells;
  const where = `claude/models.conf line ${i + 1}`;
  if (cells.length !== 3) fail(`${where}: expected a level, a model and an effort.`);
  if (level === 'medium' || !LEVELS.includes(level)) fail(`${where}: only 'low' and 'high' can have a model.`);
  if (!MODELS.includes(model)) fail(`${where}: unknown model '${model}'. Use one of: ${MODELS.join(', ')}.`);
  if (!EFFORTS.includes(effort)) fail(`${where}: unknown effort '${effort}'. Use one of: ${EFFORTS.join(', ')}.`);
  if (presetOf.has(level)) fail(`${where}: '${level}' is listed twice.`);
  presetOf.set(level, { model, effort });
});
for (const level of LEVELS) {
  if (level !== 'medium' && !presetOf.has(level)) fail(`claude/models.conf has no line for '${level}'.`);
}

const presets = [];
for (const skill of fs.readdirSync(path.join(kit, 'skills')).sort()) {
  const folder = path.join(kit, 'skills', skill);
  const file = path.join(folder, 'SKILL.md');
  if (!fs.existsSync(file)) continue;
  const where = `skills/${skill}/SKILL.md`;
  const [, frontmatter, body] = fs.readFileSync(file, 'utf8').match(/^---\n([\s\S]*?)\n---\n([\s\S]*)$/) ?? fail(`${where} has no frontmatter.`);
  const level = frontmatter.match(/^metadata:\n  level: *(.*?) *$/m)?.[1];
  if (!LEVELS.includes(level)) fail(`${where}: level is '${level ?? 'missing'}'. Use one of: ${LEVELS.join(', ')}.`);
  const preset = presetOf.get(level);
  if (!preset) continue; // medium: runs in the conversation on the session's model
  if (fs.readdirSync(folder).some((f) => f !== 'SKILL.md' && f !== '.DS_Store')) fail(`${where}: a skill with more files than SKILL.md must be 'medium'.`);
  // context: fork is what makes the model hold when Claude starts the skill itself.
  const keys = `model: ${preset.model}\neffort: ${preset.effort}\ncontext: fork\nbackground: false`;
  const note = `<!-- Built by install.sh. Edit skills/${skill}/SKILL.md instead. -->`;
  presets.push({ skill, level, preset, text: `---\n${frontmatter}\n${keys}\n---\n${note}\n${body}` });
}

// Skills in admin/ are linked only inside the kit and never get a copy, so another level would do nothing.
for (const skill of fs.readdirSync(path.join(kit, 'admin'))) {
  const file = path.join(kit, 'admin', skill, 'SKILL.md');
  if (fs.existsSync(file) && !/^  level: medium$/m.test(fs.readFileSync(file, 'utf8'))) fail(`admin/${skill}/SKILL.md: an admin skill must be 'medium'.`);
}

if (checkOnly) {
  const built = fs.existsSync(out) ? fs.readdirSync(out).filter((f) => f !== '.gitignore').sort() : [];
  const same = built.join() === presets.map((p) => p.skill).join()
    && presets.every(({ skill, text }) => {
      const file = path.join(out, skill, 'SKILL.md');
      return fs.existsSync(file) && fs.readFileSync(file, 'utf8') === text;
    });
  process.exit(same ? 0 : 1);
}

// Everything is valid: build the new copies beside the old ones, then swap.
const next = `${out}.new`;
fs.rmSync(next, { recursive: true, force: true });
fs.mkdirSync(next, { recursive: true });
fs.writeFileSync(path.join(next, '.gitignore'), '*\n'); // ignores itself, so git stays clean on any branch
for (const { skill, text } of presets) {
  fs.mkdirSync(path.join(next, skill));
  fs.writeFileSync(path.join(next, skill, 'SKILL.md'), text);
}
fs.rmSync(out, { recursive: true, force: true });
fs.renameSync(next, out);
for (const { skill, level, preset } of presets) console.log(`  ${skill}: ${level} (${preset.model}, ${preset.effort} effort)`);
