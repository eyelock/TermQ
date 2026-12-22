/**
 * Copy of `ResumeFlagInjector` (Sources/TermQ/ViewModels). The app adds
 * `--resume` when it sends a card's init command rather than storing it, so the
 * stored command alone would start a new session.
 */
const FLAG = '--resume';
const QUOTES = new Set(['"', "'"]);
const SPACES = new Set([' ', '\t']);

/** Whitespace-split tokens; quoted text stays inside its token, unquoted. */
export function tokens(command: string): string[] {
  const result: string[] = [];
  let current = '';
  let quote: string | undefined;
  for (const char of command) {
    if (quote) {
      if (char === quote) {
        quote = undefined;
      } else {
        current += char;
      }
    } else if (QUOTES.has(char)) {
      quote = char;
    } else if (SPACES.has(char)) {
      if (current) {
        result.push(current);
        current = '';
      }
    } else {
      current += char;
    }
  }
  if (current) {
    result.push(current);
  }
  return result;
}

export function isYnhRun(command: string): boolean {
  const [executable, verb] = tokens(command);
  return verb === 'run' && (executable === 'ynh' || executable.endsWith('/ynh'));
}

/** Index of the ` -- ` prompt separator, outside quotes, or -1. */
function separatorIndex(command: string): number {
  let quote: string | undefined;
  for (let i = 0; i < command.length; i += 1) {
    const char = command[i];
    if (quote) {
      if (char === quote) {
        quote = undefined;
      }
    } else if (QUOTES.has(char)) {
      quote = char;
    } else if (char === '-' && command[i + 1] === '-') {
      const end = i + 2;
      if ((i === 0 || SPACES.has(command[i - 1])) && (end === command.length || SPACES.has(command[end]))) {
        return i;
      }
      i += 1;
    }
  }
  return -1;
}

export function injectResume(command: string): string {
  const trimmed = command.trim();
  if (!isYnhRun(trimmed)) {
    return command;
  }
  if (tokens(trimmed).some((t) => t === FLAG || t.startsWith(`${FLAG}=`))) {
    return command;
  }
  const at = separatorIndex(trimmed);
  // Anything after the separator is prompt text, so the flag goes before it.
  return at < 0 ? `${trimmed} ${FLAG}` : `${trimmed.slice(0, at).trim()} ${FLAG} ${trimmed.slice(at)}`;
}

export function removePrompt(command: string): string {
  const trimmed = command.trim();
  const at = separatorIndex(trimmed);
  return isYnhRun(trimmed) && at >= 0 ? trimmed.slice(0, at).trim() : command;
}

/** `ynh run` flags whose value is a separate token. */
export const VALUE_FLAGS = new Set([
  '-v', '--vendor', '--profile', '--focus', '--instructions', '--session-name',
  '--harness-file', '--on-live', '--auto-approve', '--label', '--telemetry-relay-endpoint',
]);

/** The harness a `ynh run` command names, if it names one. */
export function harnessArgument(command: string): string | undefined {
  const rest = tokens(command).slice(2);
  for (let i = 0; i < rest.length && rest[i] !== '--'; i += 1) {
    if (!rest[i].startsWith('-')) {
      return rest[i];
    }
    if (VALUE_FLAGS.has(rest[i])) {
      i += 1;
    }
  }
  return undefined;
}

/**
 * The reopen default: continue the session and do not replay the first prompt.
 * `supported` must be false for a ynh that predates `--resume`, which would pass
 * a bare flag to the vendor CLI and open its session picker.
 */
export function resumeCommand(command: string, supported: boolean): string {
  return supported ? injectResume(removePrompt(command)) : command;
}
