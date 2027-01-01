import { spawn, type ChildProcessWithoutNullStreams } from 'child_process';

const REQUEST_TIMEOUT_MS = 60_000;
/** For tools that push, rebase or check out, where giving up early does harm. */
const SLOW_TIMEOUT_MS = 600_000;
/** How long past its timeout an operation may run before the server is killed. */
const ABANDON_LIMIT_MS = 1_800_000;

interface JsonRpcResponse {
  id?: number;
  result?: unknown;
  error?: { code: number; message: string };
}

export class McpError extends Error {}

/**
 * Minimal MCP client over the server's stdio transport.
 *
 * The transport is newline-delimited JSON-RPC — one message per line, verified
 * against the shipped `termqmcp` binary. Note that the server produces nothing
 * if stdin closes before it has replied, so the process is kept open for the
 * lifetime of the call and killed explicitly afterwards.
 *
 * Worktree and stack operations exist only as MCP tools; `termqcli` has no
 * subcommands for them, which is why this client is needed rather than shelling
 * out to the CLI.
 */
export class McpClient {
  private process: ChildProcessWithoutNullStreams | undefined;
  private buffer = '';
  private nextId = 1;
  private readonly pending = new Map<number, (response: JsonRpcResponse) => void>();
  /** The handshake, performed once per process — re-initializing is rejected. */
  private ready: Promise<void> | undefined;
  /** Requests we stopped waiting for while the server was still working. */
  private readonly abandoned = new Set<number>();
  private disposed = false;

  constructor(
    private readonly serverPath: string,
    private readonly timeoutMs = REQUEST_TIMEOUT_MS,
    private readonly slowTimeoutMs = SLOW_TIMEOUT_MS,
    private readonly abandonLimitMs = ABANDON_LIMIT_MS
  ) {}

  private start(): ChildProcessWithoutNullStreams {
    if (this.process) {
      return this.process;
    }
    const child = spawn(this.serverPath, [], { stdio: ['pipe', 'pipe', 'pipe'] });
    child.stdout.setEncoding('utf8');
    child.stdout.on('data', (chunk: string) => this.consume(chunk));
    child.on('exit', () => this.fail(child, 'The TermQ MCP server exited.'));
    // Both of these are emitted asynchronously and, unhandled, would be
    // uncaught exceptions in the extension host: 'error' on the child when
    // spawn itself fails (a serverPath that does not exist), and 'error' on
    // stdin when a write hits a process that has already gone (EPIPE).
    child.on('error', (error) => this.fail(child, `Could not start the TermQ MCP server: ${error.message}`));
    child.stdin.on('error', (error) => this.fail(child, `Lost the TermQ MCP server: ${error.message}`));
    this.process = child;
    return child;
  }

  /**
   * Forget `child` and answer every in-flight request with `message`.
   *
   * Scoped to the child that raised the event: a failed child is killed but
   * may still emit `exit` afterwards, and by then a fresh process could be
   * serving new requests that must not be answered on the old one's behalf.
   */
  private fail(child: ChildProcessWithoutNullStreams, message: string): void {
    if (this.process !== child) {
      return;
    }
    this.process = undefined;
    this.ready = undefined;
    child.kill();
    for (const resolve of this.pending.values()) {
      resolve({ error: { code: -1, message } });
    }
    this.pending.clear();
    this.abandoned.clear();
  }

  private consume(chunk: string): void {
    this.buffer += chunk;
    let newline = this.buffer.indexOf('\n');
    while (newline !== -1) {
      const line = this.buffer.slice(0, newline).trim();
      this.buffer = this.buffer.slice(newline + 1);
      if (line) {
        this.dispatch(line);
      }
      newline = this.buffer.indexOf('\n');
    }
  }

  private dispatch(line: string): void {
    let message: JsonRpcResponse;
    try {
      message = JSON.parse(line) as JsonRpcResponse;
    } catch {
      return; // Not a JSON-RPC line; ignore rather than derail the session.
    }
    if (typeof message.id !== 'number') {
      return; // Server-initiated notification, nothing awaits it.
    }
    if (this.abandoned.delete(message.id)) {
      this.killIfIdle();
      return;
    }
    const resolve = this.pending.get(message.id);
    if (resolve) {
      this.pending.delete(message.id);
      resolve(message);
    }
  }

  private request(method: string, params?: unknown, timeoutMs = this.timeoutMs): Promise<unknown> {
    const child = this.start();
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        // Only calls given their own limit outlive us: a hung handshake or read
        // should still be killed with the client.
        if (timeoutMs !== this.timeoutMs) {
          this.abandoned.add(id);
          // A server stuck for good, say on a credential prompt, must not pile up.
          setTimeout(() => {
            if (this.abandoned.has(id)) {
              child.kill();
            }
          }, this.abandonLimitMs).unref();
        }
        reject(
          new McpError(
            `No answer after ${timeoutMs / 1000}s. The operation may still be running — check before trying again.`
          )
        );
      }, timeoutMs);

      this.pending.set(id, (response) => {
        clearTimeout(timer);
        if (response.error) {
          reject(new McpError(response.error.message));
        } else {
          resolve(response.result);
        }
      });

      child.stdin.write(`${JSON.stringify({ jsonrpc: '2.0', id, method, params })}\n`);
    });
  }

  private notify(method: string, params?: unknown): void {
    this.start().stdin.write(`${JSON.stringify({ jsonrpc: '2.0', method, params })}\n`);
  }

  /**
   * Initialize once per server process. The server answers a second
   * `initialize` with "Server is already initialized", so this is memoised
   * rather than run per call.
   */
  private handshake(): Promise<void> {
    if (!this.ready) {
      this.ready = (async () => {
        await this.request('initialize', {
          protocolVersion: '2024-11-05',
          capabilities: {},
          clientInfo: { name: 'termq-vscode', version: '0.1.0' },
        });
        this.notify('notifications/initialized');
      })().catch((error) => {
        this.ready = undefined;
        throw error;
      });
    }
    return this.ready;
  }

  /** Call a tool and return its parsed JSON payload. */
  async callTool(name: string, args: Record<string, unknown>, timeoutMs?: number): Promise<unknown> {
    await this.handshake();
    const result = (await this.request('tools/call', { name, arguments: args }, timeoutMs)) as {
      content?: Array<{ text?: string }>;
      isError?: boolean;
    };
    const text = result?.content?.[0]?.text ?? '';
    if (result?.isError) {
      throw new McpError(text || `${name} failed.`);
    }
    return parseMaybeJson(text);
  }

  callSlowTool(name: string, args: Record<string, unknown>): Promise<unknown> {
    return this.callTool(name, args, this.slowTimeoutMs);
  }

  /** Read a resource and return its parsed JSON payload. */
  async readResource(uri: string): Promise<unknown> {
    await this.handshake();
    const result = (await this.request('resources/read', { uri })) as {
      contents?: Array<{ text?: string }>;
    };
    return parseMaybeJson(result?.contents?.[0]?.text ?? '');
  }

  /** Stops the server, unless it is still working on an abandoned request. */
  dispose(): void {
    this.disposed = true;
    this.killIfIdle();
  }

  private killIfIdle(): void {
    if (!this.disposed || this.abandoned.size > 0) {
      return;
    }
    this.process?.kill();
    this.process = undefined;
    this.ready = undefined;
  }
}

function parseMaybeJson(text: string): unknown {
  try {
    return JSON.parse(text);
  } catch {
    return text;
  }
}
