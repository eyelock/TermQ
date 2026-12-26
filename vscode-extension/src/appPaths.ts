import { execFileSync } from 'child_process';
import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';

interface ProfileBinaries {
  bundleId: string;
  appNames: string[];
  mcp: string;
  cli: string;
}

/**
 * Binary names differ per build: the debug bundle suffixes them with `d`
 * (see the Makefile's CLI_DEBUG_BINARY / MCP_DEBUG_BINARY).
 */
const PROFILE_BINARIES: Record<string, ProfileBinaries> = {
  production: {
    bundleId: 'net.eyelock.termq.app',
    appNames: ['TermQ.app'],
    mcp: 'termqmcp',
    cli: 'termqcli',
  },
  debug: {
    bundleId: 'net.eyelock.termq.app.debug',
    appNames: ['TermQDebug.app'],
    mcp: 'termqmcpd',
    cli: 'termqclid',
  },
};

function binariesFor(profile: string): ProfileBinaries {
  return PROFILE_BINARIES[profile] ?? PROFILE_BINARIES.production;
}

/** Locate the app bundle: explicit override, then usual places, then Spotlight. */
function findAppBundle(profile: string, override: string): string | undefined {
  const trimmed = override.trim();
  if (trimmed) {
    return fs.existsSync(trimmed) ? trimmed : undefined;
  }

  const { appNames, bundleId } = binariesFor(profile);
  for (const name of appNames) {
    for (const parent of ['/Applications', path.join(os.homedir(), 'Applications')]) {
      const candidate = path.join(parent, name);
      if (fs.existsSync(candidate)) {
        return candidate;
      }
    }
  }

  // Installed somewhere unusual — ask Spotlight rather than giving up.
  try {
    const found = execFileSync('mdfind', [`kMDItemCFBundleIdentifier == '${bundleId}'`], {
      encoding: 'utf8',
      timeout: 3000,
    })
      .split('\n')
      .map((line) => line.trim())
      .filter(Boolean);
    return found.find((candidate) => fs.existsSync(candidate));
  } catch {
    return undefined;
  }
}

/** Absolute path to the bundled MCP server binary, when it can be found. */
export function mcpServerPath(profile: string, appOverride: string): string | undefined {
  const bundle = findAppBundle(profile, appOverride);
  if (!bundle) {
    return undefined;
  }
  const candidate = path.join(bundle, 'Contents', 'Resources', binariesFor(profile).mcp);
  return fs.existsSync(candidate) ? candidate : undefined;
}

export function cliPath(profile: string, appOverride: string): string | undefined {
  const bundle = findAppBundle(profile, appOverride);
  if (!bundle) {
    return undefined;
  }
  const candidate = path.join(bundle, 'Contents', 'Resources', binariesFor(profile).cli);
  return fs.existsSync(candidate) ? candidate : undefined;
}
