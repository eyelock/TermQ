const test = require('node:test');
const assert = require('node:assert/strict');
const { parseSessions, isHarnessRunning, harnessName } = require('../out/presence');

const card = { id: 'a', title: 'a', columnId: 'c', workingDirectory: '/tmp', initCommand: 'ynh run local/dev --session-name termq-1' };
const session = { address: 'ynh:1', harness: 'local--dev', mode: 'interactive', status: 'live', cwd: '/tmp' };

test('every spelling of a harness is the same harness', () => {
  for (const name of ['local--dev', 'local/dev', 'github.com/o/r/dev', 'dev']) {
    assert.equal(harnessName(name), 'dev');
  }
});

test('counts a running interactive session of the same harness and folder', () => {
  assert.equal(isHarnessRunning(card, [session]), true);
  assert.equal(isHarnessRunning(card, [{ ...session, status: 'orphaned', extra: 1 }]), true);
  for (const other of [
    { mode: 'delegate' }, { status: 'idle' }, { status: 'something-new' }, { source: 'endpoint' },
    { address: 'a2a:x' }, { harness: 'local--other' }, { cwd: '/' },
  ]) {
    assert.equal(isHarnessRunning(card, [{ ...session, ...other }]), false, JSON.stringify(other));
  }
  assert.equal(isHarnessRunning({ ...card, initCommand: 'zsh' }, [session]), false);
});

test('finds the harness after flags, and accepts any when none is named', () => {
  assert.equal(isHarnessRunning({ ...card, initCommand: 'ynh run -v claude local/dev' }, [session]), true);
  assert.equal(isHarnessRunning({ ...card, initCommand: "ynh run -v claude -- 'local/other'" }, [session]), true);
  assert.equal(isHarnessRunning({ ...card, initCommand: 'ynh run --focus x local/other' }, [session]), false);
});

test('reads both shapes of ynh ps output and rejects anything else', () => {
  assert.equal(parseSessions(JSON.stringify({ sessions: [session, {}] })).length, 1);
  assert.equal(parseSessions(JSON.stringify([session])).length, 1);
  assert.equal(parseSessions('not json'), undefined);
  assert.equal(parseSessions('{}'), undefined);
});
