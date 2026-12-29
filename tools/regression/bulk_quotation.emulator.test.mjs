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
const helpdesk = require('./helpdesk.js');
const uid = 'bulk-test-' + randomUUID();
const auth = {auth: {uid, token: {}}};
const staff = {auth: {uid: uid + '-admin', token: {}}};
const stranger = {auth: {uid: uid + '-other', token: {}}};
const adminRef = db.doc('config/admin');
let previousAdmin;
let previousSequence;
let ticketId;
let rentalId;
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
  if (rentalId) await db.doc('support_tickets/' + rentalId).delete();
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


test('rental requests support the same quote and invoice workflow with admin payment requests', async () => {
  ({ticketId: rentalId} = await helpdesk.createCustomerSupportTicket.run({
    category: 'Other', subject: 'Dress rental', message: 'Request a dress for an event.',
    customerName: 'Test', requestType: 'dress_rental',
    requestDetails: {eventType: 'Wedding', outfitCount: 2, address: 'Pune'},
  }, auth));
  const quote = {dressType: 'Rental dress', eventName: 'Wedding', address: 'Pune',
    placeOfSupply: 'Maharashtra', sac: '9988', quantity: 2, unitPrice: 500,
    platformFee: 100, gstPercent: 5, gstMode: 'intra_state'};
  await assert.rejects(handlers.manageBulkQuotation.run({ticketId: rentalId, action: 'request_payment'}, staff),
    {code: 'failed-precondition'});
  await handlers.manageBulkQuotation.run({ticketId: rentalId, action: 'share', quote}, staff);
  await assert.rejects(handlers.respondToBulkQuotation.run({ticketId: rentalId, revision: 1}, stranger),
    {code: 'permission-denied'});
  await handlers.respondToBulkQuotation.run({ticketId: rentalId, revision: 1}, auth);
  await handlers.manageBulkQuotation.run({ticketId: rentalId, action: 'prepare', estimatedDate: '2027-02-01'}, staff);
  await handlers.manageBulkQuotation.run({ticketId: rentalId, action: 'deliver'}, staff);
  await handlers.manageBulkQuotation.run({ticketId: rentalId, action: 'invoice'}, staff);
  await assert.rejects(handlers.manageBulkQuotation.run({ticketId: rentalId, action: 'request_payment',
    paymentUrl: 'https://example.test/pay'}, auth), {code: 'permission-denied'});
  await assert.rejects(handlers.manageBulkQuotation.run({ticketId: rentalId, action: 'request_payment',
    paymentUrl: 'http://example.test/pay'}, staff), {code: 'invalid-argument'});
  await handlers.manageBulkQuotation.run({ticketId: rentalId, action: 'request_payment',
    paymentUrl: 'https://example.test/pay'}, staff);
  const ticket = (await db.doc('support_tickets/' + rentalId).get()).data();
  assert.match(ticket.bulkInvoice.invoiceNumber, /^SS-RENTAL-/);
  assert.equal(ticket.specialPaymentUrl, 'https://example.test/pay');
  assert.ok(ticket.specialPaymentRequestedAt);
});

test('Helpdesk can share a private photo quotation and only the customer or staff can view it', async () => {
  if (!process.env.FIREBASE_STORAGE_EMULATOR_HOST) {
    throw new Error('Run the Storage emulator for quotation photo tests.');
  }
  const supportRef = db.doc('config/support');
  const previousSupport = await supportRef.get();
  const support = {auth: {uid: uid + '-support', token: {}}};
  let id;
  let photoPath;
  const image = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/aWQAAAAASUVORK5CYII=';
  try {
    await supportRef.set({supportUids: [support.auth.uid]});
    ({ticketId: id} = await handlers.createBulkOrderRequest.run({
      requestId: randomUUID(), customerName: 'Test', details: {
        packageType: 'Wedding', eventType: 'Wedding', eventDetails: 'Test event',
        eventLocation: 'Pune', address: 'Pune', outfitCount: 2,
      },
    }, auth));
    await assert.rejects(handlers.uploadSpecialQuotationPhoto.run({ticketId: id, photoBase64: image}, stranger),
      {code: 'permission-denied'});
    ({photoPath} = await handlers.uploadSpecialQuotationPhoto.run({ticketId: id, photoBase64: image}, support));
    await handlers.manageBulkQuotation.run({ticketId: id, action: 'share',
      quote: {notes: 'See attached quotation', photoPath}}, support);
    await assert.rejects(handlers.getSpecialQuotationPhoto.run({ticketId: id}, stranger),
      {code: 'permission-denied'});
    assert.equal((await handlers.getSpecialQuotationPhoto.run({ticketId: id}, auth)).photoBase64, image);
    await handlers.respondToBulkQuotation.run({ticketId: id, revision: 1}, auth);
    await handlers.manageBulkQuotation.run({ticketId: id, action: 'prepare', estimatedDate: '2027-02-01'}, staff);
    await handlers.manageBulkQuotation.run({ticketId: id, action: 'deliver'}, staff);
    await assert.rejects(handlers.manageBulkQuotation.run({ticketId: id, action: 'invoice'}, staff),
      {code: 'invalid-argument'});
    await handlers.manageBulkQuotation.run({ticketId: id, action: 'invoice', invoiceQuote: {
      dressType: 'Blouse', eventName: 'Wedding', address: 'Pune', placeOfSupply: 'Maharashtra',
      sac: '9988', quantity: 2, unitPrice: 500, platformFee: 0, gstPercent: 5, gstMode: 'intra_state',
    }}, staff);
    assert.equal((await db.doc('support_tickets/' + id).get()).get('bulkInvoice.quote.total'), 1050);
  } finally {
    if (photoPath) {
      const {getDefaultStorageBucket} = require('./storage_bucket.js');
      await getDefaultStorageBucket().file(photoPath).delete({ignoreNotFound: true});
    }
    if (id) await db.doc('support_tickets/' + id).delete();
    if (previousSupport.exists) await supportRef.set(previousSupport.data());
    else await supportRef.delete();
  }
});
