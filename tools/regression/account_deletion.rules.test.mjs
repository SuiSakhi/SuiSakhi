import {readFile} from 'node:fs/promises';
import {after, before, test} from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {randomUUID} from 'node:crypto';
import {serverTimestamp} from 'firebase/firestore';

const projectId = 'demo-suisakhi-rules';
let testEnv;

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId,
    firestore: {
      rules: await readFile(new URL('../../firebase/firestore.rules', import.meta.url), 'utf8'),
    },
  });
});

after(async () => {
  await testEnv?.cleanup();
});

test('account deletion Helpdesk tickets are owner-created and cannot link an order', async () => {
  const suffix = randomUUID();
  const ownerDb = testEnv.authenticatedContext('account-holder').firestore();
  const validRef = ownerDb.doc(`support_tickets/deletion-${suffix}`);
  const linkedRef = ownerDb.doc(`support_tickets/linked-deletion-${suffix}`);
  const spoofedRef = ownerDb.doc(`support_tickets/spoofed-deletion-${suffix}`);
  const record = {
    customerUid: 'account-holder',
    customerName: 'Synthetic Account Holder',
    category: 'Account Deletion Request',
    subject: 'Request account deletion',
    message: 'Please verify my identity and process my deletion request.',
    linkedOrderId: null,
    assignedTeam: 'customer_support',
    status: 'Open',
    source: 'customer_helpdesk',
    languageCode: 'en',
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  };
  try {
    await assertSucceeds(validRef.set(record));
    await assertFails(linkedRef.set({
      ...record,
      linkedOrderId: 'order-core-1',
      linkedOrderType: 'tailoring',
    }));
    await assertFails(spoofedRef.set({...record, customerUid: 'another-user'}));
  } finally {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();
      await Promise.all([validRef.path, linkedRef.path, spoofedRef.path].map(
        (path) => db.doc(path).delete(),
      ));
    });
  }
});
