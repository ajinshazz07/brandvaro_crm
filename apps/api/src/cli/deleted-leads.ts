// Lists recently deleted leads: npm run deleted-leads [-- --client <part of name>]
import { listDeletedLeads } from '../leads/deleted-leads.js';
import { openDatabase } from './db.js';

const args = process.argv.slice(2);
const at = args.indexOf('--client');
const client = at >= 0 ? args[at + 1] : undefined;

const db = openDatabase();
try {
  const leads = await listDeletedLeads(db, { client });
  if (leads.length === 0) console.log('No deleted leads.');
  else {
    console.table(
      leads.map((l) => ({
        id: l.id,
        name: l.name,
        phone: l.phone,
        client: l.client,
        'deleted by': l.deletedBy,
        'deleted at': l.deletedAt.toISOString(),
      })),
    );
    console.log('Restore one with: npm run restore-lead -- <id>');
  }
} finally {
  await db.$disconnect();
}
