import assert from 'node:assert/strict';
import {after, before, test} from 'node:test';
import {createRequire} from 'node:module';
import {randomUUID} from 'node:crypto';

if (!/^(127\.0\.0\.1|localhost|\[::1\]):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST || '')) {
  throw new Error('Run against the local Firestore emulator only.');
}
const require = createRequire(new URL('../../firebase/functions/index.js', import.meta.url));
const admin = require('firebase-admin');
process.env.FIREBASE_CONFIG = JSON.stringify({
  projectId: 'demo-suisakhi-rules', storageBucket: 'demo-suisakhi-rules.appspot.com',
});
// Reproduce a runtime with a named Admin app but no default app.
admin.initializeApp({projectId: 'demo-suisakhi-rules'}, 'existing-named-app');
const handlers = require('./index.js');
const db = admin.firestore();
const {dispatchWorkspaceOperation} = require('./workspace_operations.js');
const id = 'workspace-' + randomUUID();
const phone = '+15550000999';
const account = db.collection('accounts').doc(id);
const roles = ['tailor', 'measurementPartner', 'deliveryPartner'];
const extraRoles = ['garmentCare', 'doorstepServices'];
const auth = (uid, number) => ({uid, token: {phone_number: number}});
const dispatch = (operation, payload, identity) => dispatchWorkspaceOperation(
  {auth: identity, data: {operation, payload}}, () => handlers, 'suisakhi-uat');

before(async () => {
  await account.set({mobileE164: phone});
  await Promise.all([...roles, ...extraRoles].map(role => account.collection('profiles').doc(role).set({
    role: 'partner', partnerType: role, status: 'active', operationalStatus: 'active',
    activationStatus: 'active', approvalStatus: 'approved', kycStatus: 'verified',
    partnerData: {extensions: {deliveryPartner: {serviceLocation: {serviceAreaPincodes: ['411057']}}}},
  })));
});
after(async () => {
  await Promise.all([...roles, ...extraRoles].map(role => account.collection('profiles').doc(role).delete()));
  await account.delete();
});

test('approved partners can change availability only for their own profiles', async () => {
  for (const role of roles) {
    const payload = {accountId: id, profileId: role, partnerType: role, available: true};
    await assert.rejects(dispatch('setTailorAvailability', payload, auth('other', '+15550000001')),
      {code: 'permission-denied'});
    await dispatch('setTailorAvailability', payload, auth('owner', phone));
    assert.equal((await account.collection('profiles').doc(role).get()).get('availabilityStatus'), 'available');
    await dispatch('setTailorAvailability', {...payload, available: false}, auth('owner', phone));
    assert.equal((await account.collection('profiles').doc(role).get()).get('availabilityStatus'), 'unavailable');
  }
});

test('measurement assignments enforce ownership and support an empty workspace', async () => {
  const payload = {accountId: id, profileId: 'measurementPartner'};
  await assert.rejects(dispatch('getMeasurementPartnerAssignments', payload, auth('other', '+15550000001')),
    {code: 'permission-denied'});
  const result = await dispatch('getMeasurementPartnerAssignments', payload, auth('owner', phone));
  assert.deepEqual(result.assignments, []);
});

test('ordinary users cannot access admin partner management', async () => {
  await assert.rejects(dispatch('listHelpdeskOrders', {action: 'getAdminPartnerManagement'}, auth('other', '+15550000001')),
    {code: 'permission-denied'});
});


test('Quick Care and Garment Care save availability and working hours for the owner', async () => {
  const slots = [{day: 'monday', start: '09:00', end: '18:00'}];
  const quick = {partnerAccountId: id, partnerProfileId: 'doorstepServices',
    availableForOrders: true, availabilitySlots: slots};
  await assert.rejects(dispatch('setQuickCarePartnerAvailability', quick, auth('other', '+15550000001')),
    {code: 'permission-denied'});
  await dispatch('setQuickCarePartnerAvailability', quick, auth('owner', phone));
  const quickRef = account.collection('profiles').doc('doorstepServices');
  assert.deepEqual((await quickRef.get()).get('partnerData.extensions.doorstepServices.operational.availabilitySlots'), slots);
  await dispatch('setQuickCarePartnerAvailability', {...quick, availableForOrders: false}, auth('owner', phone));

  const care = {partnerAccountId: id, partnerProfileId: 'garmentCare',
    availableForOrders: true, openAt: '09:00', closeAt: '18:00', workingDays: ['monday']};
  await assert.rejects(dispatch('updateGarmentCarePartnerPreferences', care, auth('other', '+15550000001')),
    {code: 'permission-denied'});
  await dispatch('updateGarmentCarePartnerPreferences', care, auth('owner', phone));
  const careRef = account.collection('profiles').doc('garmentCare');
  assert.deepEqual((await careRef.get()).get('partnerData.extensions.garmentCare.operational.workingDays'), ['monday']);
  await dispatch('updateGarmentCarePartnerPreferences', {...care, availableForOrders: false}, auth('owner', phone));

  const delivery = {partnerAccountId: id, partnerProfileId: 'deliveryPartner',
    available: true, availabilitySlots: slots};
  await dispatch('updateGarmentCareDeliveryPartnerAvailability', delivery, auth('owner', phone));
  await dispatch('updateGarmentCareDeliveryPartnerAvailability', {...delivery, available: false}, auth('owner', phone));
});

test('measurement acceptance routes home and video requests through the UAT gateway', async () => {
  const orderIds = [];
  try {
    for (const [method, operation] of [
      ['measurement_partner_home_visit', 'setMeasurementPartnerAppointment'],
      ['video_appointment', 'scheduleVideoMeasurementAppointment'],
    ]) {
      const orderId = 'measurement-accept-' + randomUUID();
      orderIds.push(orderId);
      const ref = db.collection('orders').doc(orderId);
      await ref.set({assignmentStatus: 'finalized', paymentStatus: 'advancePaid', status: 'pending',
        measurementMethod: method, measurementPartnerAccountId: id,
        measurementPartnerProfileId: 'measurementPartner', measurementStatus: 'requested'});
      const payload = {orderId, accountId: id, profileId: 'measurementPartner', acceptOnly: true};
      await assert.rejects(dispatch(operation, payload, auth('other', '+15550000001')),
        {code: 'permission-denied'});
      await dispatch(operation, payload, auth('owner', phone));
      const first = await ref.get();
      assert.equal(first.get('measurementStatus'), 'accepted');
      assert.ok(first.get('measurementPartnerAcceptedAt'));
      await dispatch(operation, payload, auth('owner', phone));
      assert.equal((await ref.collection('events').get()).size, 1);
    }
  } finally {
    for (const orderId of orderIds) {
      const ref = db.collection('orders').doc(orderId);
      const events = await ref.collection('events').get();
      await Promise.all(events.docs.map(doc => doc.ref.delete()));
      await ref.delete();
    }
  }
});


test('completed measurement permits one pickup without a photo through the gateway', async () => {
  const orderId = 'pickup-' + randomUUID();
  const ref = db.collection('orders').doc(orderId);
  const profile = account.collection('profiles').doc('measurementPartner');
  const original = (await profile.get()).data();
  try {
    await profile.update({'partnerData.extensions.measurementPartner.serviceLocation.serviceAreaPincodes': ['411057']});
    await ref.set({assignmentVersion: 'v1', assignmentStatus: 'finalized', status: 'pending',
      paymentStatus: 'advancePaid', deliveryPincode: '411057',
      measurementPartnerAccountId: id, measurementPartnerProfileId: 'measurementPartner',
      measurementStatus: 'partner_completed', measurementSubmissionStatus: 'completed',
      inboundPickupStatus: 'assigned', inboundPickupPartnerType: 'measurementPartner',
      inboundPickupPartnerAccountId: id, inboundPickupPartnerProfileId: 'measurementPartner'});
    const payload = {orderId, accountId: id, profileId: 'measurementPartner', action: 'collectInbound'};
    await assert.rejects(dispatch('advanceProductionDeliveryOrder', payload, auth('other', '+15550000001')),
      {code: 'permission-denied'});
    await dispatch('advanceProductionDeliveryOrder', payload, auth('owner', phone));
    assert.equal((await ref.get()).get('inboundPickupStatus'), 'collectedFromCustomer');
    await assert.rejects(dispatch('advanceProductionDeliveryOrder', payload, auth('owner', phone)),
      {code: 'permission-denied'});
  } finally {
    await profile.set(original);
    await ref.delete();
  }
});

test('measurement note photos cannot reference another user or order', async () => {
  const payload = {orderId: 'order-a', accountId: id, profileId: 'measurementPartner',
    measurementUnit: 'in', measurements: {}, note: ''};
  for (const notePhotoPath of ['measurement_note_photos/order-b/owner/note.jpg',
    'measurement_note_photos/order-a/other/note.jpg',
    'measurement_note_photos/order-a/owner/nested/note.jpg']) {
    await assert.rejects(dispatch('submitMeasurementPartnerMeasurements', {...payload, notePhotoPath},
      auth('owner', phone)), {code: 'invalid-argument'});
  }
});

test('a verified note photo is shared with the Tailor and survives measurement submission', {
  skip: !process.env.FIREBASE_STORAGE_EMULATOR_HOST,
}, async () => {
  const orderId = 'measurement-photo-' + randomUUID();
  const ref = db.collection('orders').doc(orderId);
  const path = `measurement_note_photos/${orderId}/owner/note.jpg`;
  const file = admin.storage().bucket().file(path);
  const histories = account.collection('measurement_history');
  try {
    await file.save(Buffer.from('test image'), {contentType: 'image/jpeg'});
    await ref.set({assignmentVersion: 'v1', assignmentStatus: 'finalized', status: 'pending',
      paymentStatus: 'advancePaid', measurementMethod: 'video_appointment',
      measurementPartnerAccountId: id, measurementPartnerProfileId: 'measurementPartner',
      measurementStatus: 'appointment_scheduled', measurementAppointmentAt: new Date()});
    const payload = {orderId, accountId: id, profileId: 'measurementPartner',
      measurementUnit: 'in', measurements: {}, note: 'Handwritten reference', notePhotoPath: path};
    await dispatch('submitMeasurementPartnerMeasurements', payload, auth('owner', phone));
    const saved = await ref.get();
    assert.equal(saved.get('measurementPartnerNotePhotoPath'), path);
    assert.equal(saved.get('measurementPartnerCompletionNote'), 'Handwritten reference');
    const result = await dispatch('getMeasurementPartnerAssignments',
      {accountId: id, profileId: 'measurementPartner'}, auth('owner', phone));
    assert.equal(result.assignments.find(item => item.orderId === orderId).measurementPartnerNotePhotoPath, path);
  } finally {
    await file.delete({ignoreNotFound: true});
    const history = await histories.where('orderId', '==', orderId).get();
    await Promise.all(history.docs.map(doc => doc.ref.delete()));
    const events = await ref.collection('events').get();
    await Promise.all(events.docs.map(doc => doc.ref.delete()));
    await ref.delete();
  }
});

test('account deletion requests create unlinked Helpdesk tickets', async () => {
  let ticketId;
  try {
    await assert.rejects(dispatch('createCustomerSupportTicket', {
      customerName: 'Regression Customer',
      category: 'Account Deletion Request',
      subject: 'Request account deletion',
      message: 'Please verify my identity and process my deletion request.',
      linkedOrderId: 'must-not-be-linked',
      linkedOrderType: 'tailoring',
    }, auth('owner', phone)), {code: 'invalid-argument'});

    const result = await dispatch('createCustomerSupportTicket', {
      customerName: 'Regression Customer',
      category: 'Account Deletion Request',
      subject: 'Request account deletion',
      message: 'Please verify my identity and process my deletion request.',
    }, auth('owner', phone));
    ticketId = result.ticketId;
    const ticket = await db.collection('support_tickets').doc(ticketId).get();
    assert.equal(ticket.get('customerUid'), 'owner');
    assert.equal(ticket.get('category'), 'Account Deletion Request');
    assert.equal(ticket.get('linkedOrderId'), null);
    assert.equal(ticket.get('status'), 'Open');
  } finally {
    if (ticketId) await db.collection('support_tickets').doc(ticketId).delete();
  }
});

test('bulk consultation is submitted through the UAT gateway to Helpdesk', async () => {
  let ticketId;
  try {
    const result = await dispatch('createCustomerSupportTicket', {
      customerName: 'Regression Customer', category: 'Other',
      subject: 'Bulk order request · Wedding',
      message: 'Offline quotation request — Bulk Orders',
      requestType: 'bulk_order',
      requestDetails: {packageType: 'Wedding Package', eventType: 'Wedding', outfitCount: 25},
    }, auth('regression-customer', phone));
    ticketId = result.ticketId;
    const ticket = await db.collection('support_tickets').doc(ticketId).get();
    assert.equal(ticket.get('customerUid'), 'regression-customer');
    assert.equal(ticket.get('requestType'), 'bulk_order');
    assert.equal(ticket.get('status'), 'Open');
  } finally {
    if (ticketId) await db.collection('support_tickets').doc(ticketId).delete();
  }
});
