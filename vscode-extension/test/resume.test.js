// Cases shared with Tests/TermQTests/ResumeFlagInjectorTests.swift.
const test = require('node:test');
const assert = require('node:assert/strict');
const { injectResume, removePrompt, resumeCommand, isYnhRun } = require('../out/resume');

test('injects --resume where the app does', () => {
  for (const [input, expected] of [
    ['ynh run local/dev -v claude --session-name termq-abc', 'ynh run local/dev -v claude --session-name termq-abc --resume'],
    ["ynh run local/dev -v claude -- 'fix the build'", "ynh run local/dev -v claude --resume -- 'fix the build'"],
    ['ynh run local/dev -- "run make -- verbose"', 'ynh run local/dev --resume -- "run make -- verbose"'],
    ['ynh run local/dev --instructions "run make -- verbose" -- \'go\'', 'ynh run local/dev --instructions "run make -- verbose" --resume -- \'go\''],
    ["ynh run local/dev\t--\t'fix it'", "ynh run local/dev --resume --\t'fix it'"],
    ['ynh run local/dev -- "explain how --resume works"', 'ynh run local/dev --resume -- "explain how --resume works"'],
    ['/Users/me/.ynh/bin/ynh run local/dev', '/Users/me/.ynh/bin/ynh run local/dev --resume'],
  ]) {
    assert.equal(injectResume(input), expected);
  }
});

test('leaves other commands alone', () => {
  for (const command of [
    'claude', './wrapper.sh run local/dev', 'ynh vendors', '', '   ',
    'ynh run local/dev --resume=6187c041', "ynh run local/dev --resume -- 'carry on'",
  ]) {
    assert.equal(injectResume(command), command);
  }
  assert.equal(isYnhRun('myynh run x'), false);
  assert.equal(isYnhRun('ynh install x'), false);
});

test('drops only the real prompt', () => {
  assert.equal(removePrompt("ynh run x -- 'fix the build'"), 'ynh run x');
  assert.equal(removePrompt("ynh run x --instructions 'use -- carefully'"), "ynh run x --instructions 'use -- carefully'");
  assert.equal(removePrompt('ynh run x --instructions \'a -- b\' -- "do it -- now"'), "ynh run x --instructions 'a -- b'");
});

test('reopening continues the session only when the vendor supports it', () => {
  const command = "ynh run local/dev -v claude -- 'start'";
  assert.equal(resumeCommand(command, true), 'ynh run local/dev -v claude --resume');
  assert.equal(resumeCommand(command, false), command);
});
