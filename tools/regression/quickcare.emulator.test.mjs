import assert from 'node:assert/strict';
import {after, before, test} from 'node:test';
import {createRequire} from 'node:module';
import {randomUUID} from 'node:crypto';

const functionsRequire = createRequire(new URL('../../firebase/functions/index.js', import.meta.url));
const admin = functionsRequire('firebase-admin');
if (!admin.apps.length) {
  admin.initializeApp({projectId: process.env.GCLOUD_PROJECT || 'demo-suisakhi-rules'});
}
const quickcare = functionsRequire('./quickcare.js');
const db = admin.firestore();
const testRunId = `reg-${randomUUID().replaceAll('-', '')}`;
const orderIds = new Set();
const ledgerIds = new Set();

function auth(uid) {
  return {auth: {uid, token: {phone_number: '+15550000999'}}};
}

function seedId(label) {
  const id = `${testRunId}-${label}`;
  orderIds.add(id);
  return id;
}

async function cleanup() {
  for (const id of orderIds) {
    const ref = db.collection('orders').doc(id);
    const events = await ref.collection('events').get();
    await Promise.all(events.docs.map((doc) => doc.ref.delete()));
    await ref.delete();
  }
  for (const id of ledgerIds) await db.collection('quickcare_partner_points').doc(id).delete();
  await db.doc('config/payouts').delete();
}

before(() => {
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    throw new Error('Quick Care integration tests require the Firestore emulator.');
  }
});
after(cleanup);

test('sandbox Quick Care payment records the due amount once and is idempotent', async () => {
  const id = seedId('sandbox-payment');
  const customerUid = `${testRunId}-customer`;
  const ledgerId = `${testRunId}-partner_${id}`;
  ledgerIds.add(ledgerId);
  await db.doc('config/payouts').set({sandboxMode: true});
  await db.collection('orders').doc(id).set({
    orderModuleType: 'quickFix',
    quickCareWorkflowStatus: 'paymentPending',
    customerId: customerUid,
    price: 1250,
    quickCareAssignedPartnerAccountId: `${testRunId}-partner`,
    quickCareAssignedPartnerProfileId: `${testRunId}-profile`,
  });

  const result = await quickcare.completeSandboxQuickCarePayment.run({
    orderId: id, paymentMethod: 'upi',
  }, auth(customerUid));
  assert.deepEqual(result, {status: 'fullyPaid', orderId: id, amountPaid: 1250});
  const saved = await db.collection('orders').doc(id).get();
  assert.equal(saved.get('quickCareWorkflowStatus'), 'completed');
  assert.equal(saved.get('quickCarePaymentStatus'), 'paid');
  assert.equal(saved.get('paymentStatus'), 'fullyPaid');
  assert.equal(saved.get('paymentProvider'), 'sandbox');
  assert.equal(saved.get('amountPaid'), 1250);
  assert.equal((await db.collection('quickcare_partner_points').doc(ledgerId).get()).exists, true);
  assert.equal((await saved.ref.collection('events').get()).size, 1);

  const repeated = await quickcare.completeSandboxQuickCarePayment.run({
    orderId: id, paymentMethod: 'upi',
  }, auth(customerUid));
  assert.deepEqual(repeated, result);
  assert.equal((await db.collection('orders').doc(id).collection('events').get()).size, 1);
});

test('sandbox payment rejects another customer and refuses live mode without changing the order', async () => {
  const id = seedId('sandbox-guard');
  await db.doc('config/payouts').set({sandboxMode: true});
  await db.collection('orders').doc(id).set({
    orderModuleType: 'quickFix',
    quickCareWorkflowStatus: 'paymentPending',
    customerId: `${testRunId}-owner`,
    price: 700,
  });

  await assert.rejects(
    () => quickcare.completeSandboxQuickCarePayment.run({orderId: id, paymentMethod: 'card'}, auth(`${testRunId}-other`)),
    (error) => error.code === 'permission-denied',
  );
  assert.equal((await db.collection('orders').doc(id).get()).get('paymentStatus'), undefined);

  await db.doc('config/payouts').set({sandboxMode: false});
  await assert.rejects(
    () => quickcare.completeSandboxQuickCarePayment.run({orderId: id, paymentMethod: 'card'}, auth(`${testRunId}-owner`)),
    (error) => error.code === 'failed-precondition',
  );
  assert.equal((await db.collection('orders').doc(id).collection('events').get()).size, 0);
});
