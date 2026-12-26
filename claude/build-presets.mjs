// Builds Claude Code's own copy of each skill whose level is hard or light, with the model and effort filled in.
// Run by install.sh. Writes only to claude/generated/ (not committed). Usage: node build-presets.mjs <kit folder>
import fs from 'node:fs';
import path from 'node:path';

const MODELS = ['opus', 'sonnet', 'haiku', 'fable'];
const LEVELS = ['light', 'normal', 'hard'];
const EFFORTS = ['low', 'medium', 'high', 'xhigh', 'max'];

const kit = process.argv[2];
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
  if (level === 'normal' || !LEVELS.includes(level)) fail(`${where}: only 'light' and 'hard' can have a model.`);
  if (!MODELS.includes(model)) fail(`${where}: unknown model '${model}'. Use one of: ${MODELS.join(', ')}.`);
  if (!EFFORTS.includes(effort)) fail(`${where}: unknown effort '${effort}'. Use one of: ${EFFORTS.join(', ')}.`);
  presetOf.set(level, { model, effort });
});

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
  if (!preset) continue; // normal: runs in the conversation on the session's model
  if (fs.readdirSync(folder).some((f) => f !== 'SKILL.md' && f !== '.DS_Store')) fail(`${where}: a skill with more files than SKILL.md must be 'normal'.`);
  // context: fork is what makes the model hold when Claude starts the skill itself.
  const keys = `model: ${preset.model}\neffort: ${preset.effort}\ncontext: fork\nbackground: false`;
  const note = `<!-- Built by install.sh. Edit skills/${skill}/SKILL.md instead. -->`;
  presets.push({ skill, level, preset, text: `---\n${frontmatter}\n${keys}\n---\n${note}\n${body}` });
}

// Everything is valid: replace the old copies.
fs.rmSync(out, { recursive: true, force: true });
for (const { skill, level, preset, text } of presets) {
  fs.mkdirSync(path.join(out, skill), { recursive: true });
  fs.writeFileSync(path.join(out, skill, 'SKILL.md'), text);
  console.log(`  ${skill}: ${level} (${preset.model}, ${preset.effort} effort)`);
}
