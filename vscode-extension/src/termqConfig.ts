import { execFileSync } from 'child_process';
import type { Card } from './types';

/** Bundle identifiers from `AppProfile` in Sources/TermQShared/AppProfile.swift. */
const PROFILE_BUNDLE_IDS: Record<string, string> = {
  production: 'net.eyelock.termq.app',
  debug: 'net.eyelock.termq.app.debug',
};

export interface GlobalEnvironment {
  /** Variables whose values are readable. */
  values: Record<string, string>;
  /**
   * Names of variables TermQ keeps as secrets. Their values are encrypted with
   * a Keychain-held key and stored outside the plist, so nothing here can read
   * them — they are reported so the shortfall is visible rather than silent.
   */
  secretKeys: string[];
}

interface StoredVariable {
  key?: string;
  value?: string;
  isSecret?: boolean;
}

function readDefaults(bundleId: string): Record<string, unknown> {
  try {
    // `defaults export … -` emits an XML plist regardless of the value types
    // involved, which `defaults read` does not.
    const xml = execFileSync('defaults', ['export', bundleId, '-'], {
      encoding: 'utf8',
      timeout: 3000,
    });
    return parsePlistTopLevel(xml);
  } catch {
    return {};
  }
}

/**
 * Pull the handful of top-level keys we care about out of a plist.
 *
 * Deliberately not a general plist parser: only `<key>` entries whose value is
 * a `<string>`, `<data>`, `<true/>` or `<false/>` at the top level are
 * recognised, which covers everything read here.
 *
 * `<data>` matters — TermQ stores GlobalEnvironmentVariables as JSON inside an
 * NSData blob, not as a string, so a string-only parser silently finds nothing.
 */
export function parsePlistTopLevel(xml: string): Record<string, unknown> {
  const result: Record<string, unknown> = {};
  const pattern =
    /<key>([^<]+)<\/key>\s*(?:<string>([\s\S]*?)<\/string>|<data>([\s\S]*?)<\/data>|<(true|false)\/>)/g;
  let match: RegExpExecArray | null;
  while ((match = pattern.exec(xml)) !== null) {
    const [, key, stringValue, dataValue, boolValue] = match;
    if (stringValue !== undefined) {
      result[key] = decodeXmlEntities(stringValue);
    } else if (dataValue !== undefined) {
      result[key] = Buffer.from(dataValue.replace(/\s+/g, ''), 'base64').toString('utf8');
    } else {
      result[key] = boolValue === 'true';
    }
  }
  return result;
}

function decodeXmlEntities(value: string): string {
  return value
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'")
    .replace(/&amp;/g, '&');
}

/**
 * TermQ's global environment variables, as the app would apply them.
 *
 * Non-secret values live in UserDefaults; secrets live encrypted elsewhere
 * (`GlobalEnvironmentManager`, `SecureStorage`).
 */
export function globalEnvironment(profile: string): GlobalEnvironment {
  const bundleId = PROFILE_BUNDLE_IDS[profile] ?? PROFILE_BUNDLE_IDS.production;
  const raw = readDefaults(bundleId)['GlobalEnvironmentVariables'];
  const values: Record<string, string> = {};
  const secretKeys: string[] = [];

  if (typeof raw !== 'string') {
    return { values, secretKeys };
  }

  let stored: StoredVariable[];
  try {
    stored = JSON.parse(raw) as StoredVariable[];
  } catch {
    return { values, secretKeys };
  }

  for (const variable of stored) {
    if (!variable.key) {
      continue;
    }
    if (variable.isSecret) {
      secretKeys.push(variable.key);
    } else {
      values[variable.key] = variable.value ?? '';
    }
  }
  return { values, secretKeys };
}

/**
 * The global autorun toggle. Defaults to false, matching
 * `SettingsStore.Defaults.enableTerminalAutorun`.
 */
export function autorunEnabled(profile: string): boolean {
  const bundleId = PROFILE_BUNDLE_IDS[profile] ?? PROFILE_BUNDLE_IDS.production;
  return readDefaults(bundleId)['enableTerminalAutorun'] === true;
}

/** The app's Wheelhouses feature flag. */
export function wheelhouseEnabled(profile: string): boolean {
  const bundleId = PROFILE_BUNDLE_IDS[profile] ?? PROFILE_BUNDLE_IDS.production;
  return readDefaults(bundleId)['feature.wheelhouseTab'] === true;
}

/** Mirrors `ShellEscaper.doubleQuote`. */
function doubleQuote(value: string): string {
  return value
    .replace(/\\/g, '\\\\')
    .replace(/"/g, '\\"')
    .replace(/\$/g, '\\$')
    .replace(/`/g, '\\`');
}

/**
 * Mirrors `InitCommandTokenizer` plus the autorun gate in
 * `TerminalSessionManager.runInitCommand`.
 *
 * Substitution happens only when the global toggle and the card's own
 * `allowAutorun` both permit it; otherwise the tokens are cleared, exactly as
 * the app does, so a disabled prompt is not smuggled in via VS Code.
 */
export function resolveInitCommand(card: Card, autorun: boolean): string {
  const template = card.initCommand ?? '';
  if (!template) {
    return '';
  }
  const allowed = autorun && card.allowAutorun === true;
  const prompt = allowed ? doubleQuote(card.llmPrompt ?? '') : '';
  const nextAction = allowed ? doubleQuote(card.llmNextAction ?? '') : '';
  return template
    .replace(/\{\{PROMPT\}\}/g, prompt)
    .replace(/\{\{LLM_PROMPT\}\}/g, prompt)
    .replace(/\{\{NEXT_ACTION\}\}/g, nextAction)
    .replace(/\{\{LLM_NEXT_ACTION\}\}/g, nextAction);
}

/** Per-card variables, layered over the globals as the app layers them. */
export function cardEnvironment(card: Card): Record<string, string> {
  const values: Record<string, string> = {};
  for (const variable of card.environmentVariables ?? []) {
    if (variable.key && !variable.isSecret) {
      values[variable.key] = variable.value ?? '';
    }
  }
  return values;
}

export function cardSecretKeys(card: Card): string[] {
  return (card.environmentVariables ?? [])
    .filter((variable) => variable.isSecret && variable.key)
    .map((variable) => variable.key as string);
}
