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
