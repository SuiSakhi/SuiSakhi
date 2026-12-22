import assert from 'node:assert/strict';
import {after, test} from 'node:test';
import {createRequire} from 'node:module';
import {randomUUID} from 'node:crypto';

if (!/^(127\.0\.0\.1|localhost|\[::1\]):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST || '')) {
  throw new Error('Run against the local Firestore emulator only.');
}
const require = createRequire(new URL('../../firebase/functions/index.js', import.meta.url));
const admin = require('firebase-admin');
if (!admin.apps.length) admin.initializeApp({projectId: 'demo-suisakhi-rules'});
const db = admin.firestore();
const care = require('./garment_care');
const id = 'care-routing-' + randomUUID();
const refs = [];
function ref(collection, name) {
  const result = db.collection(collection).doc(id + '-' + name);
  refs.push(result);
  return result;
}
async function partner(name, online, priority) {
  const profile = db.doc('accounts/' + id + '-' + name + '/profiles/care');
  refs.push(profile);
  await profile.set({
    role: 'partner', partnerType: 'garmentCare', status: 'active', operationalStatus: 'active',
    activationStatus: 'active', approvalStatus: 'approved', kycStatus: 'verified',
    partnerData: {extensions: {garmentCare: {
      operational: {availableForOrders: online, adminPriority: priority, openAt: '08:00', closeAt: '23:00'},
      capabilities: {declaredCapabilityCodes: ['garmentCare.pickupDelivery', 'garmentCare.laundry']},
    }}},
  });
  return profile;
}
after(async () => {
  for (const item of refs) {
    const events = await item.collection('events').get();
    await Promise.all(events.docs.map(event => event.ref.delete()));
    await item.delete();
  }
});

test('routes to online approved partners by priority and never to offline partners', async () => {
  const offline = await partner('offline', false, 100);
  await partner('lower', true, 10);
  const preferred = await partner('preferred', true, 90);
  const shipment = ref('garment_care_shipments', 'pickup');
  const job = ref('garment_care_service_jobs', 'job');
  await shipment.set({shipmentType: 'customer_pickup', status: 'queued', pickupSlot: '9:00 AM–1:00 PM',
    preferredPickupAt: admin.firestore.Timestamp.fromDate(new Date('2030-01-02T03:30:00Z'))});
  await job.set({status: 'queued', dispatchEligible: true, serviceId: 'wash_fold'});
  const result = await care.runAutomaticGarmentCareRouting({
    pickupShipmentIds: [shipment.id], serviceJobIds: [job.id], skipInvoiceReconciliation: true,
    now: new Date('2030-01-01T18:30:00Z'),
  });
  assert.equal(result.pickupAssignments, 1);
  assert.equal(result.serviceOffers, 1);
  assert.equal((await shipment.get()).get('toPartnerAccountId'), preferred.parent.parent.id);
  assert.equal((await job.get()).get('assignedPartnerAccountId'), preferred.parent.parent.id);
  assert.notEqual((await job.get()).get('assignedPartnerAccountId'), offline.parent.parent.id);
  const retry = await care.runAutomaticGarmentCareRouting({
    pickupShipmentIds: [shipment.id], serviceJobIds: [job.id], skipInvoiceReconciliation: true,
  });
  assert.equal(retry.pickupAssignments, 0);
  assert.equal(retry.serviceOffers, 0);
});
