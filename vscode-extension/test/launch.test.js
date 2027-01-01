const test = require('node:test');
const assert = require('node:assert/strict');
const { settingsFrom, commandFor, withoutResume, hasResume, parseChoices, parseHarnesses } = require('../out/launch');

const command = "ynh run local/dev -v claude --profile quick --instructions 'don'\\''t stop' --session-name termq-1 --resume -- 'hi there'";
const card = settingsFrom(command);

test('reads a card\'s settings, leaving out resume and the first prompt', () => {
  assert.deepEqual(card, {
    harness: 'local/dev', vendor: 'claude', profile: 'quick', sessionName: 'termq-1',
    resume: false, interactive: true, extra: ["--instructions 'don'\\''t stop'"],
  });
});

test('keeps the session name only while the card\'s choices are unchanged', () => {
  assert.equal(commandFor(card, card), "ynh run local/dev -v claude --profile quick --instructions 'don'\\''t stop' --interactive --session-name termq-1");
  const changed = commandFor({ ...card, focus: 'review' }, card);
  assert.equal(changed, "ynh run local/dev -v claude --focus review --instructions 'don'\\''t stop' --interactive");
});

test('quotes a prompt, and can take resume back out', () => {
  const settings = { ...card, extra: [], resume: true, interactive: false, prompt: "fix Bob's --resume" };
  const built = commandFor(settings, card);
  assert.ok(built.endsWith("--session-name termq-1 --resume -- 'fix Bob'\\''s --resume'"), built);
  assert.equal(hasResume(built), true);
  assert.equal(hasResume("ynh run x  -- '--resume'"), false);
  assert.ok(withoutResume(built).endsWith("--session-name termq-1 -- 'fix Bob'\\''s --resume'"));
});

test('starts empty for a card with no harness', () => {
  assert.equal(commandFor({ ...settingsFrom('zsh'), harness: 'local/x' }, settingsFrom('zsh')), 'ynh run local/x --interactive');
});

test('lists what ynh offers, dropping names unsafe to type', () => {
  const info = JSON.stringify({ harness: { manifest: { focuses: { a: { prompt: 'p' }, 'b; rm x': {} }, profiles: { q: {} } } } });
  assert.deepEqual(parseChoices(info), { focuses: [{ name: 'a', detail: 'p' }], profiles: [{ name: 'q', detail: undefined }] });
  assert.deepEqual(parseHarnesses(JSON.stringify({ harnesses: [{ id: 'local/a', default_vendor: 'claude' }, { id: '$(x)' }] })), [{ id: 'local/a', vendor: 'claude' }]);
  assert.deepEqual(parseChoices('nope'), { focuses: [], profiles: [] });
});
