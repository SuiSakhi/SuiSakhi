import assert from 'node:assert/strict';
import {after, before, test} from 'node:test';
import {createRequire} from 'node:module';
import {randomUUID} from 'node:crypto';

if (!/^(127\.0\.0\.1|localhost|\[::1\]):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST || '')) {
  throw new Error('Run against the local Firestore emulator only.');
}
const require = createRequire(new URL('../../firebase/functions/index.js', import.meta.url));
const admin = require('firebase-admin');
if (!admin.apps.length) admin.initializeApp({projectId: 'demo-suisakhi-rules'});
const db = admin.firestore();
const handlers = require('./bulk_orders.js');
const care = require('./garment_care.js');
const uid = 'bulk-test-' + randomUUID();
const auth = {auth: {uid, token: {}}};
const staff = {auth: {uid: uid + '-admin', token: {}}};
const stranger = {auth: {uid: uid + '-other', token: {}}};
const adminRef = db.doc('config/admin');
let previousAdmin;
let previousSequence;
let ticketId;
const sequenceRef = db.doc('config/bulkInvoiceSequence');
const pricingRef = db.doc('config/garmentCarePricing');
let previousPricing;
let pricingVersion;

before(async () => {
  [previousAdmin, previousSequence] = await Promise.all([adminRef.get(), sequenceRef.get()]);
  await adminRef.set({adminUids: [staff.auth.uid]});
});

after(async () => {
  if (ticketId) await db.doc('support_tickets/' + ticketId).delete();
  if (previousAdmin?.exists) await adminRef.set(previousAdmin.data());
  else await adminRef.delete();
  if (previousSequence?.exists) await sequenceRef.set(previousSequence.data());
  else await sequenceRef.delete();
  if (previousPricing?.exists) await pricingRef.set(previousPricing.data());
  else if (previousPricing) await pricingRef.delete();
  if (pricingVersion) await db.doc('garment_care_pricing_versions/' + pricingVersion).delete();
});

test('Garment Care publishes partial rate cards and hides missing services', async () => {
  previousPricing = await pricingRef.get();
  const policy = {serviceRates: {wash_fold: {customerAmount: 120, partnerAmount: 100}},
    platformCommissionPercent: 10, taxPercent: 5, otherFee: 0, logisticsAmount: 0};
  await assert.rejects(care.publishGarmentCarePricingVersion.run({...policy,
    serviceRates: {wash_fold: {customerAmount: 120, partnerAmount: null}}}, staff),
  {code: 'invalid-argument'});
  ({versionId: pricingVersion} = await care.publishGarmentCarePricingVersion.run(policy, staff));
  const rates = await care.getCustomerGarmentCarePricing.run({}, auth);
  assert.equal(rates.serviceRates.wash_fold.customerAmount, 120);
  assert.equal(rates.serviceRates.antibacterial_wash, undefined);
});

test('bulk request, quotation, acceptance, delivery and invoice retain one reference', async () => {
  const request = {requestId: randomUUID(), customerName: 'Test', details: {
    packageType: 'Wedding', eventType: 'Wedding', eventDetails: 'Test event',
    eventLocation: 'Pune', address: 'Pune', outfitCount: 10,
  }};
  ({ticketId} = await handlers.createBulkOrderRequest.run(request, auth));
  assert.equal((await handlers.createBulkOrderRequest.run(request, auth)).ticketId, ticketId);
  const quote = {dressType: 'Blouse', eventName: 'Test event', address: 'Pune',
    placeOfSupply: 'Maharashtra', sac: '9988', quantity: 10, unitPrice: 500,
    platformFee: 100, gstPercent: 5, gstMode: 'intra_state'};
  await assert.rejects(handlers.manageBulkQuotation.run({ticketId, action: 'share', quote}, auth),
    {code: 'permission-denied'});
  await assert.rejects(handlers.updateSpecialOrderLinks.run({ticketId, paymentUrl: 'https://example.test/pay'}, auth),
    {code: 'permission-denied'});
  await assert.rejects(handlers.updateSpecialOrderLinks.run({ticketId, paymentUrl: 'http://example.test/pay'}, staff),
    {code: 'invalid-argument'});
  await handlers.updateSpecialOrderLinks.run({ticketId, paymentUrl: 'https://example.test/pay'}, staff);
  assert.equal((await db.doc('support_tickets/' + ticketId).get()).get('specialPaymentUrl'), 'https://example.test/pay');
  await handlers.manageBulkQuotation.run({ticketId, action: 'share', quote}, staff);
  await handlers.manageBulkQuotation.run({ticketId, action: 'share', quote}, staff);
  await assert.rejects(handlers.respondToBulkQuotation.run({ticketId, revision: 2}, stranger),
    {code: 'permission-denied'});
  await assert.rejects(handlers.respondToBulkQuotation.run({ticketId, revision: 1}, auth),
    {code: 'failed-precondition'});
  await handlers.respondToBulkQuotation.run({ticketId, revision: 2}, auth);
  await handlers.manageBulkQuotation.run({ticketId, action: 'prepare', estimatedDate: '2027-02-01'}, staff);
  await handlers.manageBulkQuotation.run({ticketId, action: 'deliver'}, staff);
  await handlers.manageBulkQuotation.run({ticketId, action: 'invoice'}, staff);
  await handlers.manageBulkQuotation.run({ticketId, action: 'invoice'}, staff);
  const ticket = (await db.doc('support_tickets/' + ticketId).get()).data();
  assert.equal(ticket.bulkStage, 'invoiced');
  assert.equal(ticket.bulkInvoice.quote.total, 5355);
  assert.ok(ticket.bulkInvoice.invoiceNumber);
});
