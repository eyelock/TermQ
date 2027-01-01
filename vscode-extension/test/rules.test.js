const test = require('node:test');
const assert = require('node:assert/strict');
const { generalCards, envVarName, termqEnvironment } = require('../out/cardRules');
const { resolveInitCommand, parsePlistTopLevel } = require('../out/termqConfig');
const { worktreeLabel } = require('../out/worktreeLabel');

const tags = (object) => Object.entries(object).map(([key, value]) => ({ id: key, key, value }));
const card = (id, t = {}, more = {}) => ({ id, title: id, columnId: 'c', tags: tags(t), ...more });

test('Wheelhouse seats and their Quick Terminals are hidden only while the feature is on', () => {
  const cards = [
    card('plain'),
    card('seat', { wheelhouse: '/w', seat: 'desk' }),
    card('quick', { wheelhouse: '/w', 'seat-terminal': 'desk' }),
    card('own-tag', { seat: 'window' }),
  ];
  assert.deepEqual(generalCards(cards, true).map((c) => c.id), ['plain', 'own-tag']);
  assert.equal(generalCards(cards, false).length, 4);
});

test('terminal variables match the app', () => {
  assert.equal(envVarName('seat-terminal'), 'SEAT_TERMINAL');
  assert.equal(envVarName('_1st.tag'), 'ST_TAG');
  assert.deepEqual(termqEnvironment(card('ID', { vendor: 'claude' }, { workspaceId: 'W' })), {
    TERMQ_TERMINAL_ID: 'ID',
    TERMQ_BACKEND: 'direct',
    TERMQ_WORKSPACE_ID: 'W',
    TERMQ_TERMINAL_TAG_VENDOR: 'claude',
  });
  assert.equal('TERMQ_WORKSPACE_ID' in termqEnvironment(card('ID')), false);
});

test('tokens are filled only when both autorun switches allow it', () => {
  const c = card('a', {}, { initCommand: 'run "{{PROMPT}}" "{{NEXT_ACTION}}"', llmPrompt: 'say "$x"', llmNextAction: 'go', allowAutorun: true });
  assert.equal(resolveInitCommand(c, true), 'run "say \\"\\$x\\"" "go"');
  assert.equal(resolveInitCommand(c, false), 'run "" ""');
  assert.equal(resolveInitCommand({ ...c, allowAutorun: false }, true), 'run "" ""');
});

test('reads the plist values the extension needs', () => {
  const data = Buffer.from('[{"key":"A"}]').toString('base64');
  const xml = `<dict><key>feature.wheelhouseTab</key>\n<true/>\n<key>name</key><string>a &amp; b</string><key>blob</key><data>\n${data}\n</data></dict>`;
  assert.deepEqual(parsePlistTopLevel(xml), { 'feature.wheelhouseTab': true, name: 'a & b', blob: '[{"key":"A"}]' });
});

test('detached worktrees get a name', () => {
  assert.equal(worktreeLabel({ branch: 'main', commitHash: 'abcdef012', path: '/r' }), 'main');
  assert.equal(worktreeLabel({ branch: null, commitHash: 'abcdef012', path: '/r/pr-7' }), 'detached @ abcdef0 (pr-7)');
});
