/**
 * Writes an invented board, with a small git repository behind each card, for
 * taking screenshots without showing anyone's real work.
 *
 *   node scripts/demo-board.js [directory]      (default: dist/demo)
 */
const { execFileSync } = require('child_process');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

const root = path.resolve(process.argv[2] ?? path.join(__dirname, '..', 'dist', 'demo'));
const HARNESS = 'github.com/eyelock/assistants/termq-dev';

const columns = ['To Do', 'In Progress', 'Review', 'Done'].map((name, orderIndex) => ({
  id: crypto.randomUUID(),
  name,
  orderIndex,
}));

const cards = [
  ['To Do', 'recipes: meal planner', { description: 'Plan a week from saved recipes' }],
  ['To Do', 'recipes: import from photos', {}],
  ['In Progress', 'weather: hourly chart', { harness: true, isFavourite: true, description: 'Temperature and rain for the next 48 hours' }],
  ['In Progress', 'weather: offline cache', { harness: true, badge: 'v2', llmNextAction: 'Decide how long a forecast stays fresh' }],
  ['Review', 'shop: checkout errors', { harness: true, description: 'Clearer messages when a payment fails' }],
  ['Done', 'blog: dark mode', {}],
];

const git = (directory, ...args) =>
  execFileSync('git', ['-C', directory, '-c', 'user.name=Demo', '-c', 'user.email=demo@example.com', ...args], {
    stdio: 'ignore',
  });

fs.rmSync(path.join(root, 'repos'), { recursive: true, force: true });

const board = {
  columns,
  favouriteOrder: [],
  cards: cards.map(([column, title, options], orderIndex) => {
    const { harness, ...fields } = options;
    const id = crypto.randomUUID().toUpperCase();
    const directory = path.join(root, 'repos', title.replace(/[^a-z0-9]+/gi, '-'));
    fs.mkdirSync(directory, { recursive: true });
    fs.writeFileSync(path.join(directory, 'README.md'), `# ${title}\n\nA demo project.\n`);
    git(directory, 'init', '--quiet');
    git(directory, 'add', '.');
    git(directory, 'commit', '--quiet', '-m', 'Start');
    // Something for Show Changes to show.
    fs.appendFileSync(path.join(directory, 'README.md'), '\n## Next\n\n- Try it out\n');
    return {
      id,
      title,
      columnId: columns.find((c) => c.name === column).id,
      orderIndex,
      workingDirectory: directory,
      tags: [],
      ...(harness && { initCommand: `ynh run ${HARNESS} --session-name demo-${id.slice(0, 8).toLowerCase()}` }),
      ...fields,
    };
  }),
};

fs.writeFileSync(path.join(root, 'board.json'), JSON.stringify(board, null, 2));
console.log(`Demo board written to ${root}`);
console.log(`In VS Code settings:  "termq.dataDirectory": "${root}"`);
console.log('Clear the setting when you have finished.');
