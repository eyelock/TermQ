/** TermQ's Launch Harness sheet as a quick pick: change any setting, then launch. */
import * as vscode from 'vscode';
import { commandFor, settingsFrom, type Named, type Settings } from './launch';
import * as ynh from './ynh';

type Field = 'launch' | 'harness' | 'vendor' | 'focus' | 'profile' | 'prompt' | 'resume' | 'interactive';
type Item = vscode.QuickPickItem & { field?: Field };

const NONE = 'None';

/** Undefined when cancelled; `null` for "None". */
async function choose(title: string, entries: Named[], optional: boolean): Promise<string | null | undefined> {
  const picked = await vscode.window.showQuickPick(
    [
      ...(optional ? [{ label: NONE, value: null as string | null }] : []),
      ...entries.map((e) => ({ label: e.name, detail: e.detail, value: e.name as string | null })),
    ],
    { title }
  );
  return picked?.value;
}

/** The command to run, or undefined when cancelled. */
export async function pickLaunch(title: string, cardCommand: string): Promise<string | undefined> {
  const card = settingsFrom(cardCommand);
  const settings: Settings = { ...card, extra: [...card.extra] };
  const [harnesses, vendors] = await Promise.all([ynh.harnesses(), ynh.vendors()]);
  let choices = settings.harness ? await ynh.harnessChoices(settings.harness) : undefined;

  for (;;) {
    const defaultVendor = harnesses.find((h) => h.id === settings.harness)?.vendor;
    const vendor = settings.vendor ?? defaultVendor;
    const resumable = vendors.some((v) => v.name === vendor && v.resume);
    // Resume may have been chosen before switching to a vendor that cannot.
    const command = commandFor({ ...settings, resume: settings.resume && resumable }, card);
    const onOff = (on: boolean) => (on ? 'On' : 'Off');
    const items: Item[] = [
      { label: '$(rocket) Launch', detail: settings.harness ? command : 'Choose a harness first', field: 'launch' },
      { label: 'Settings', kind: vscode.QuickPickItemKind.Separator },
      { label: 'Harness', description: settings.harness ?? NONE, field: 'harness' },
      { label: 'Vendor', description: vendor ?? 'Harness default', field: 'vendor' },
      { label: 'Focus', description: settings.focus ?? NONE, field: 'focus' },
      {
        label: 'Profile',
        description: settings.focus ? 'Set by the focus' : (settings.profile ?? NONE),
        field: 'profile',
      },
      {
        label: 'Prompt',
        description: settings.focus ? 'Set by the focus' : (settings.prompt ?? NONE),
        field: 'prompt',
      },
      ...(resumable
        ? [{ label: 'Resume previous session', description: onOff(settings.resume), field: 'resume' as const }]
        : []),
      { label: 'Stay interactive after run', description: onOff(settings.interactive), field: 'interactive' },
    ];
    const picked = await vscode.window.showQuickPick(items, { title, ignoreFocusOut: true });

    if (!picked?.field) {
      return undefined;
    }
    if (picked.field === 'launch' && settings.harness) {
      return command;
    }
    // Nothing can launch without a harness, so go and choose one.
    switch (picked.field === 'launch' ? 'harness' : picked.field) {
      case 'harness': {
        const id = await choose('Harness', harnesses.map((h) => ({ name: h.id })), false);
        if (id && id !== settings.harness) {
          Object.assign(settings, { harness: id, focus: undefined, profile: undefined, vendor: undefined });
          choices = await ynh.harnessChoices(id);
        }
        break;
      }
      case 'vendor': {
        const name = await choose('Vendor', vendors.map((v) => ({ name: v.name })), false);
        if (name) {
          settings.vendor = name === defaultVendor && !card.vendor ? undefined : name;
          settings.resume &&= vendors.some((v) => v.name === name && v.resume);
        }
        break;
      }
      case 'focus': {
        const focus = await choose('Focus', choices?.focuses ?? [], true);
        if (focus !== undefined) {
          settings.focus = focus ?? undefined;
          settings.profile = focus ? undefined : settings.profile;
        }
        break;
      }
      case 'profile': {
        const profile = await choose('Profile', choices?.profiles ?? [], true);
        if (profile !== undefined) {
          settings.profile = profile ?? undefined;
          settings.focus = profile ? undefined : settings.focus;
        }
        break;
      }
      case 'prompt': {
        const prompt = await vscode.window.showInputBox({
          title: 'Prompt',
          value: settings.prompt,
          prompt: 'Sent to the session when it starts. Leave empty for none.',
          ignoreFocusOut: true,
        });
        if (prompt !== undefined) {
          settings.prompt = prompt.trim() || undefined;
          settings.focus = prompt.trim() ? undefined : settings.focus;
        }
        break;
      }
      case 'resume':
        settings.resume = !settings.resume;
        break;
      case 'interactive':
        settings.interactive = !settings.interactive;
        break;
    }
  }
}
