/**
 * The settings of a `ynh run` command, as TermQ's Launch Harness sheet offers
 * them, and the command built back from them. No editor imports.
 */
import { isYnhRun, VALUE_FLAGS } from './resume';

export interface Settings {
  harness?: string;
  vendor?: string;
  focus?: string;
  profile?: string;
  prompt?: string;
  resume: boolean;
  interactive: boolean;
  sessionName?: string;
  /** Flags not offered for choosing, kept as written. */
  extra: string[];
}

/** Split on spaces outside quotes, keeping each word exactly as written. */
export function rawWords(command: string): string[] {
  const words: string[] = [];
  let current = '';
  let quote: string | undefined;
  for (let i = 0; i < command.length; i += 1) {
    const char = command[i];
    if (char === '\\' && quote !== "'") {
      current += char + (command[i + 1] ?? '');
      i += 1;
      continue;
    }
    if (quote) {
      quote = char === quote ? undefined : quote;
    } else if (char === '"' || char === "'") {
      quote = char;
    } else if (char === ' ' || char === '\t') {
      if (current) {
        words.push(current);
      }
      current = '';
      continue;
    }
    current += char;
  }
  if (current) {
    words.push(current);
  }
  return words;
}

export function shellQuote(value: string): string {
  return `'${value.replace(/'/g, `'\\''`)}'`;
}

/**
 * What a card's command sets up. The card's first prompt and resume are left
 * out: a launch starts fresh unless asked otherwise.
 */
export function settingsFrom(command: string): Settings {
  const settings: Settings = { resume: false, interactive: true, extra: [] };
  if (!isYnhRun(command)) {
    return settings;
  }
  const words = rawWords(command.trim()).slice(2);
  for (let i = 0; i < words.length && words[i] !== '--'; i += 1) {
    if (!words[i].startsWith('-')) {
      settings.harness ??= words[i];
      continue;
    }
    const equals = words[i].indexOf('=');
    const flag = equals < 0 ? words[i] : words[i].slice(0, equals);
    let value = equals < 0 ? undefined : words[i].slice(equals + 1);
    if (value === undefined && VALUE_FLAGS.has(flag)) {
      value = words[(i += 1)];
    }
    if (flag === '-v' || flag === '--vendor') {
      settings.vendor = value;
    } else if (flag === '--focus') {
      settings.focus = value;
    } else if (flag === '--profile') {
      settings.profile = value;
    } else if (flag === '--session-name') {
      settings.sessionName = value;
    } else if (flag !== '--resume' && flag !== '--interactive') {
      settings.extra.push(value === undefined ? flag : `${flag} ${value}`);
    }
  }
  return settings;
}

/**
 * `card` is what the card's own command sets up. Its session name is kept only
 * when harness, vendor, focus and profile are unchanged, so that trying
 * something else does not become the conversation the card resumes.
 */
export function commandFor(settings: Settings, card: Settings): string {
  const words = ['ynh', 'run'];
  if (settings.harness) {
    words.push(settings.harness);
  }
  if (settings.vendor) {
    words.push('-v', settings.vendor);
  }
  // A focus carries its own profile.
  if (settings.focus) {
    words.push('--focus', settings.focus);
  } else if (settings.profile) {
    words.push('--profile', settings.profile);
  }
  words.push(...settings.extra);
  if (settings.interactive) {
    words.push('--interactive');
  }
  const unchanged = (['harness', 'vendor', 'focus', 'profile'] as const).every(
    (key) => settings[key] === card[key]
  );
  if (unchanged && card.sessionName) {
    words.push('--session-name', card.sessionName);
  }
  if (settings.resume) {
    words.push('--resume');
  }
  if (settings.prompt && !settings.focus) {
    words.push('--', shellQuote(settings.prompt));
  }
  return words.join(' ');
}

export function hasResume(command: string): boolean {
  return withoutResume(command) !== rawWords(command).join(' ');
}

export function withoutResume(command: string): string {
  const words = rawWords(command);
  const end = words.indexOf('--');
  return words.filter((word, i) => word !== '--resume' || (end >= 0 && i > end)).join(' ');
}

export interface Named {
  name: string;
  detail?: string;
}

/** Names are typed into a shell and come from whoever wrote them: plain ones only. */
export function isPlainName(name: unknown): name is string {
  return typeof name === 'string' && /^[A-Za-z0-9][\w./:@-]*$/.test(name);
}

export interface HarnessChoices {
  focuses: Named[];
  profiles: Named[];
}

/** The focuses and profiles in `ynh info --format json`. */
export function parseChoices(json: string): HarnessChoices {
  const entries = (value: unknown): Named[] =>
    Object.entries((value ?? {}) as Record<string, { prompt?: unknown } | null>)
      .filter(([name]) => isPlainName(name))
      .map(([name, body]) => ({
        name,
        detail: typeof body?.prompt === 'string' ? body.prompt : undefined,
      }));
  try {
    const manifest = JSON.parse(json)?.harness?.manifest;
    return { focuses: entries(manifest?.focuses), profiles: entries(manifest?.profiles) };
  } catch {
    return { focuses: [], profiles: [] };
  }
}

export interface Harness {
  id: string;
  vendor?: string;
}

/** The harnesses in `ynh ls --format json`. */
export function parseHarnesses(json: string): Harness[] {
  try {
    const rows = JSON.parse(json)?.harnesses as Array<{ id?: unknown; default_vendor?: string }>;
    return rows.flatMap((row) =>
      isPlainName(row.id) ? [{ id: row.id, vendor: row.default_vendor }] : []
    );
  } catch {
    return [];
  }
}
