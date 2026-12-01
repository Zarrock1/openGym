const { randomBytes } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const data = process.env.DATA_DIR || '/data';
const database = path.join(data, 'db.json');
const bootstrapAuthor = 'local-bootstrap';
const stagingPrefix = '.owner-bootstrap-';

function initialize() {
  const entries = fs.readdirSync(data);
  if (entries.includes('db.json')) return;
  if (entries.some(name => !name.startsWith(stagingPrefix))) {
    throw new Error('The data directory is not empty and db.json is missing. Check or restore the existing data before starting.');
  }

  const invite = {
    code: randomBytes(8).toString('hex').toUpperCase(),
    note: 'Owner bootstrap',
    createdBy: bootstrapAuthor,
    created: new Date().toISOString(),
  };
  const db = { users: [], creds: [], subs: [], invites: [invite] };
  const temporaryDirectory = fs.mkdtempSync(path.join(data, stagingPrefix));
  try {
    const temporaryFile = path.join(temporaryDirectory, 'db.json');
    fs.writeFileSync(temporaryFile, JSON.stringify(db) + '\n', { mode: 0o600 });
    // Publish the complete file without replacing a database created by another process.
    try {
      fs.linkSync(temporaryFile, database);
    } catch (error) {
      if (error.code !== 'EEXIST') throw error;
    }
  } finally {
    fs.rmSync(temporaryDirectory, { recursive: true, force: true });
  }
}

function printInvite() {
  const db = JSON.parse(fs.readFileSync(database, 'utf8'));
  const invite = db.invites?.find(item =>
    item.createdBy === bootstrapAuthor && !item.usedBy && !item.revoked);
  if (db.users?.length !== 0 || !invite) {
    throw new Error('There is no unused owner invite for this installation.');
  }
  console.log(invite.code);
}

try {
  switch (process.argv[2]) {
    case 'init': initialize(); break;
    case 'print': printInvite(); break;
    default: throw new Error('Expected init or print.');
  }
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
