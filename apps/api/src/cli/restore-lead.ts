// Restores a deleted lead: npm run restore-lead -- <id>   (find the id with npm run deleted-leads)
import { restoreLead } from '../leads/deleted-leads.js';
import { fail, openDatabase } from './db.js';

const [leadId = ''] = process.argv.slice(2);
if (!/^[0-9a-f-]{36}$/i.test(leadId)) fail('Usage: npm run restore-lead -- <lead id>');

const db = openDatabase();
try {
  const lead = await restoreLead(db, leadId);
  console.log(`Restored: ${lead.name} (${lead.id})`);
} catch (err) {
  fail((err as Error).message);
} finally {
  await db.$disconnect();
}
