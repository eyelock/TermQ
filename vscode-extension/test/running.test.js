const test = require('node:test');
const assert = require('node:assert/strict');
const { sessionNameArgument, parseProcessTable, parseArguments, locate, runningFor, heldBy } = require('../out/running');

const card = { id: 'a', title: 'a', columnId: 'c', workingDirectory: '/tmp', initCommand: 'ynh run local/dev --session-name termq-1' };
const session = { address: 'ynh:1', harness: 'local--dev', mode: 'interactive', status: 'live', cwd: '/tmp', wrapper_pid: 30 };
const table = parseProcessTable(`
   10     1 /Applications/TermQ.app/Contents/MacOS/TermQ
   20    10 /bin/zsh
   30    20 /opt/homebrew/bin/ynh
   40     1 /Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper.app/Contents/MacOS/Code Helper
   50    40 /bin/zsh
   60    50 ynh
`);
const args = parseArguments(`   30 ynh run local/dev --session-name termq-1 --resume
   60 ynh run local/dev --session-name=termq-2
`);

test('reads a session name, but not one inside the prompt', () => {
  assert.equal(sessionNameArgument('ynh run x --session-name a'), 'a');
  assert.equal(sessionNameArgument('ynh run x --session-name=a'), 'a');
  assert.equal(sessionNameArgument("ynh run x -- '--session-name a'"), undefined);
});

test('finds the name, the app and the parents of a session', () => {
  const [termq, code] = locate([session, { ...session, wrapper_pid: 60 }], table, args);
  assert.deepEqual([termq.name, termq.app, termq.pids], ['termq-1', 'TermQ', [30, 20, 10]]);
  assert.deepEqual([code.name, code.app], ['termq-2', 'Visual Studio Code']);
});

test('prefers the name ynh reports, and copes with no process list', () => {
  assert.equal(locate([{ ...session, session_name: 'n' }], table, args)[0].name, 'n');
  const [bare] = locate([session], new Map(), new Map());
  assert.deepEqual([bare.name, bare.app, bare.pids], [undefined, undefined, [30]]);
});

test('knows a card by its session name, wherever it is running', () => {
  const found = runningFor(card, locate([{ ...session, cwd: '/' }], table, args), [card]);
  assert.equal(found.own, true);
  assert.equal(heldBy(found, 'TermQ'), true);
  assert.equal(heldBy(found, 'TermQDebug'), false);
});

test('never offers TermQ for a session that is not known to be the card\'s there', () => {
  for (const located of [
    locate([{ ...session, wrapper_pid: 60 }], table, args),
    locate([session], new Map(), new Map()),
  ]) {
    const found = runningFor(card, located, [card]);
    assert.equal(found.own, false);
    assert.equal(heldBy(found, 'TermQ'), false);
  }
  const elsewhere = runningFor({ ...card, initCommand: 'ynh run local/dev --session-name termq-2' }, locate([{ ...session, wrapper_pid: 60 }], table, args), []);
  assert.equal(elsewhere.own, true);
  assert.equal(heldBy(elsewhere, 'TermQ'), false);
});

test('ignores delegates and cards that do not run a harness', () => {
  assert.equal(runningFor(card, locate([{ ...session, mode: 'delegate' }], table, args), []), undefined);
  assert.equal(runningFor({ ...card, initCommand: 'zsh' }, locate([session], table, args), []), undefined);
});

test('reads a name past an apostrophe, quoted or not, and doubts two', () => {
  assert.equal(sessionNameArgument("ynh run x --instructions don't stop --session-name termq-1"), 'termq-1');
  assert.equal(sessionNameArgument("ynh run x --instructions 'don'\\''t stop' --session-name termq-1"), 'termq-1');
  assert.equal(sessionNameArgument('ynh run x --session-name a -- --session-name b'), undefined);
});

test('does not call a session a card\'s own when a duplicate shares its name', () => {
  const found = runningFor(card, locate([session], table, args), [card, { ...card, id: 'b' }]);
  assert.equal(found.own, false);
  assert.equal(heldBy(found, 'TermQ'), false);
});
