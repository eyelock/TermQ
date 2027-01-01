const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { McpClient } = require('../out/mcpClient');

/** A stand-in server: answers tool calls after `delay` ms, then records that it finished. */
function fakeServer(delay) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'termq-mcp-'));
  const marker = path.join(dir, 'finished');
  const file = path.join(dir, 'server.js');
  fs.writeFileSync(file, `#!${process.execPath}
let buffer = '';
const reply = (id, result) => process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id, result }) + '\\n');
process.stdin.on('data', (chunk) => {
  buffer += chunk;
  const lines = buffer.split('\\n');
  buffer = lines.pop();
  for (const line of lines.filter(Boolean)) {
    const message = JSON.parse(line);
    if (message.method === 'initialize') reply(message.id, {});
    if (message.method === 'tools/call') setTimeout(() => {
      require('fs').writeFileSync(${JSON.stringify(marker)}, 'done');
      reply(message.id, { content: [{ text: '{"ok":true}' }] });
    }, ${delay});
  }
});
`, { mode: 0o755 });
  return { file, marker, dir };
}

const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

test('returns a tool result', async () => {
  const server = fakeServer(0);
  const client = new McpClient(server.file);
  assert.deepEqual(await client.callSlowTool('x', {}), { ok: true });
  client.dispose();
});

test('a slow call that times out is left to finish after dispose', async () => {
  const server = fakeServer(600);
  const client = new McpClient(server.file, 5000, 300);
  await assert.rejects(client.callSlowTool('stack_submit', {}), /may still be running/);
  client.dispose();
  await wait(900);
  assert.equal(fs.existsSync(server.marker), true);
});

test('an ordinary call that times out is stopped with the client', async () => {
  const server = fakeServer(600);
  const client = new McpClient(server.file, 300, 5000);
  await assert.rejects(client.callTool('move', {}), /may still be running/);
  client.dispose();
  await wait(900);
  assert.equal(fs.existsSync(server.marker), false);
});

test('a server that never answers is killed after the hard limit', async () => {
  const server = fakeServer(900);
  const client = new McpClient(server.file, 5000, 200, 200);
  await assert.rejects(client.callSlowTool('stack_submit', {}), /may still be running/);
  client.dispose();
  await wait(1200);
  assert.equal(fs.existsSync(server.marker), false);
});
