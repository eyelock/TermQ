const test = require('node:test');
const assert = require('node:assert/strict');
const { isOpenHere, parseStatus } = require('../out/folders');

test('a card is open here when its folder is an open one or inside it', () => {
  assert.equal(isOpenHere('/a/b', ['/a/b']), true);
  assert.equal(isOpenHere('/a/b/c', ['/a/b']), true);
  assert.equal(isOpenHere('/a/bc', ['/a/b']), false);
  assert.equal(isOpenHere('/a', ['/a/b']), false);
  assert.equal(isOpenHere(undefined, ['/a']), false);
});

test('reads changed, new, deleted and renamed files', () => {
  assert.deepEqual(parseStatus(' M a\0?? b c\0 D d\0R  new\0old\0'), [
    { path: 'a', from: 'a' },
    { path: 'b c', from: undefined },
    { path: 'd', from: 'd' },
    { path: 'new', from: 'old' },
  ]);
});
