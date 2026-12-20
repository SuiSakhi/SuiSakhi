import assert from 'node:assert/strict';
import {after, before, test} from 'node:test';
import {createRequire} from 'node:module';
import {createHash, randomUUID} from 'node:crypto';

const functionsRequire = createRequire(new URL('../../firebase/functions/index.js', import.meta.url));
const admin = functionsRequire('firebase-admin');
if (!admin.apps.length) {
  admin.initializeApp({projectId: process.env.GCLOUD_PROJECT || 'demo-suisakhi-rules'});
}
const tailoring = functionsRequire('./order_assignment.js');
const helpdesk = functionsRequire('./helpdesk.js');
const db = admin.firestore();
const testRunId = `reg-${randomUUID().replaceAll('-', '')}`;
const createdOrderIds = new Set();
const createdAccountIds = new Set();
const createdTicketIds = new Set();

function auth(uid, phone = '+15550000999') {
  return {auth: {uid, token: {phone_number: phone}}};
}

function orderId(suffix) {
  const id = `${testRunId}-${suffix}`;
  createdOrderIds.add(id);
  return id;
}

async function seedOrder(id, overrides = {}) {
  await db.collection('orders').doc(id).set({
    orderModuleType: 'coreTailoring',
    assignmentVersion: 'v1',
    assignmentStatus: 'finalized',
    customerId: 'customer-owner',
    status: 'pending',
    paymentStatus: 'advancePaid',
    price: 1200,
    amountPaid: 600,
    inboundPickupStatus: 'awaiting_assignment',
    ...overrides,
  });
}

async function readEvents(id) {
  return db.collection('orders').doc(id).collection('events').get();
}

async function cleanup() {
  for (const id of createdOrderIds) {
    const events = await db.collection('orders').doc(id).collection('events').get();
    await Promise.all(events.docs.map((doc) => doc.ref.delete()));
    await db.collection('orders').doc(id).collection('private').doc('delivery_pin').delete();
    await db.collection('orders').doc(id).delete();
    await db.collection('order_assignment_state').doc(id).delete();
    await db.collection('tailor_capacity_reservations').doc(id).delete();
  }
  for (const id of createdAccountIds) {
    const account = db.collection('accounts').doc(id);
    const profiles = await account.collection('profiles').get();
    await Promise.all(profiles.docs.map((doc) => doc.ref.delete()));
    await account.delete();
  }
  for (const ticketId of createdTicketIds) {
    const activity = await db.collection('support_ticket_activity')
        .where('ticketId', '==', ticketId).get();
    await Promise.all(activity.docs.map((doc) => doc.ref.delete()));
    await db.collection('support_tickets').doc(ticketId).delete();
  }
  await Promise.all([db.doc('config/admin').delete(), db.doc('config/support').delete()]);
}

before(() => {
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    throw new Error('Tailoring integration tests require the Firestore emulator.');
  }
});
after(cleanup);

test('customer cancellation writes the approved pre-pickup refund state once and rejects duplicate cancellation', async () => {
  const id = orderId('cancel-before-pickup');
  await seedOrder(id, {inboundPickupStatus: 'assigned'});

  const result = await tailoring.cancelCoreTailoringOrder.run({orderId: id}, auth('customer-owner'));
  assert.equal(result.status, 'cancelled');
  assert.equal(result.cancellationFeeAmount, 0);
  assert.equal(result.refundDue, 600);
  assert.equal(result.cancellationRefundStatus, 'pending_helpdesk_review');

  const saved = await db.collection('orders').doc(id).get();
  assert.equal(saved.get('status'), 'cancelled');
  assert.equal(saved.get('inboundPickupStatus'), 'cancelled');
  assert.equal(saved.get('materialReturnStatus'), 'not_required');
  assert.equal((await readEvents(id)).size, 1);

  await assert.rejects(
    () => tailoring.cancelCoreTailoringOrder.run({orderId: id}, auth('customer-owner')),
    (error) => error.code === 'failed-precondition',
  );
  assert.equal((await readEvents(id)).size, 1);
});

test('post-pickup cancellation records the fee, pending refund, and material-return task', async () => {
  const id = orderId('cancel-after-pickup');
  await seedOrder(id, {
    status: 'atTailor',
    inboundPickupStatus: 'receivedAtTailor',
    inboundPickupReceivedAt: admin.firestore.Timestamp.now(),
  });

  const result = await tailoring.cancelCoreTailoringOrder.run({orderId: id}, auth('customer-owner'));
  assert.equal(result.cancellationFeePercent, 10);
  assert.equal(result.cancellationFeeAmount, 120);
  assert.equal(result.refundDue, 480);
  assert.equal(result.materialReturnStatus, 'pending');

  const saved = await db.collection('orders').doc(id).get();
  assert.equal(saved.get('cancellationFeeReviewStatus'), 'pending_helpdesk_review');
  assert.equal(saved.get('cancellationRefundStatus'), 'pending_helpdesk_review');
  assert.equal(saved.get('materialReturnStatus'), 'pending');
  assert.equal((await readEvents(id)).docs[0].get('type'), 'customer_cancelled_order');
});

test('only configured operations staff can adjust a cancelled fee with a reason', async () => {
  const id = orderId('fee-review');
  await seedOrder(id, {
    status: 'cancelled',
    cancellationFeeAmount: 120,
    cancellationRefundDue: 480,
    cancellationRefundStatus: 'pending_helpdesk_review',
  });
  const adminUid = `${testRunId}-admin`;
  await db.doc('config/admin').set({adminUids: [adminUid]});

  await assert.rejects(
    () => tailoring.adjustOrderCancellationFee.run({
      orderId: id, adjustedFeeAmount: 50, reason: 'Customer service review',
    }, auth(`${testRunId}-outsider`)),
    (error) => error.code === 'permission-denied',
  );
  await assert.rejects(
    () => tailoring.adjustOrderCancellationFee.run({
      orderId: id, adjustedFeeAmount: 50, reason: 'bad',
    }, auth(adminUid)),
    (error) => error.code === 'invalid-argument',
  );

  const result = await tailoring.adjustOrderCancellationFee.run({
    orderId: id, adjustedFeeAmount: 50, reason: 'Customer service review',
  }, auth(adminUid));
  assert.equal(result.status, 'adjusted');
  assert.equal(result.refundDue, 550);
  const saved = await db.collection('orders').doc(id).get();
  assert.equal(saved.get('cancellationFeeAmount'), 50);
  assert.equal(saved.get('cancellationFeeReviewedByRole'), 'admin');
  assert.equal(saved.get('cancellationFeeAdjustmentReason'), 'Customer service review');
  assert.equal(saved.get('cancellationRefundStatus'), 'pending_helpdesk_review');
  const events = await readEvents(id);
  assert.equal(events.size, 1);
  assert.equal(events.docs[0].get('type'), 'cancellation_fee_reviewed');
  assert.equal(events.docs[0].get('details.reason'), 'Customer service review');
});

test('Measurement Partner workspace returns one active shared pickup even when assigned to its same-account Delivery profile, and excludes cancelled history', async () => {
  const accountId = `${testRunId}-partner`;
  const measurementProfileId = 'measurement-profile';
  const deliveryProfileId = 'delivery-profile';
  createdAccountIds.add(accountId);
  await db.collection('accounts').doc(accountId).set({mobileE164: '+15550000999'});
  await db.collection('accounts').doc(accountId).collection('profiles').doc(measurementProfileId).set({
    role: 'partner', partnerType: 'measurementPartner', status: 'active',
    operationalStatus: 'active', activationStatus: 'active',
    approvalStatus: 'approved', kycStatus: 'verified',
  });
  await db.collection('accounts').doc(accountId).collection('profiles').doc(deliveryProfileId).set({
    role: 'partner', partnerType: 'deliveryPartner', status: 'active',
    operationalStatus: 'active', activationStatus: 'active',
    approvalStatus: 'approved', kycStatus: 'verified',
    partnerData: {extensions: {deliveryPartner: {
      serviceLocation: {serviceAreaPincodes: ['411057']},
      capabilities: {declaredCapabilityCodes: ['deliveryPartner.customerPickup']},
    }}},
  });

  const activeId = orderId('shared-pickup');
  const cancelledId = orderId('cancelled-pickup');
  await seedOrder(activeId, {
    measurementPartnerAccountId: accountId,
    measurementPartnerProfileId: measurementProfileId,
    measurementStatus: 'appointment_scheduled',
    measurementSubmissionStatus: 'pending',
    deliveryPincode: '411057',
    inboundPickupStatus: 'assigned',
    inboundPickupPartnerType: 'deliveryPartner',
    inboundPickupPartnerAccountId: accountId,
    inboundPickupPartnerProfileId: deliveryProfileId,
  });
  await seedOrder(cancelledId, {
    status: 'cancelled',
    assignmentStatus: 'cancelled',
    inboundPickupStatus: 'cancelled',
    inboundPickupPartnerType: 'deliveryPartner',
    inboundPickupPartnerAccountId: accountId,
    inboundPickupPartnerProfileId: deliveryProfileId,
  });

  const result = await tailoring.getMeasurementPartnerAssignments.run(
    {accountId, profileId: measurementProfileId},
    auth(`${testRunId}-partner-uid`),
  );
  const activeAssignments = result.assignments.filter((item) => item.orderId === activeId);
  assert.equal(activeAssignments.length, 1);
  assert.equal(activeAssignments[0].inboundPickupTaskForPartnerAccount, true);
  assert.equal(activeAssignments[0].inboundPickupPartnerType, 'deliveryPartner');
  assert.equal(result.assignments.some((item) => item.orderId === cancelledId), false);

  await db.collection('orders').doc(activeId).update({measurementStatus: 'offered'});
  await assert.rejects(
    () => tailoring.advanceProductionDeliveryOrder.run({
      orderId: activeId, accountId, profileId: deliveryProfileId, action: 'collectInbound',
    }, auth(`${testRunId}-partner-uid`)),
    (error) => error.code === 'failed-precondition',
  );
  assert.equal((await readEvents(activeId)).size, 0);
  await db.collection('orders').doc(activeId).update({measurementStatus: 'appointment_scheduled'});

  // The Measurement screen passes the canonical assigned profile while the
  // authenticated phone owns both approved profiles; this records one handoff.
  await tailoring.advanceProductionDeliveryOrder.run({
    orderId: activeId, accountId, profileId: deliveryProfileId, action: 'collectInbound',
  }, auth(`${testRunId}-partner-uid`));
  const collected = await db.collection('orders').doc(activeId).get();
  assert.equal(collected.get('inboundPickupStatus'), 'collectedFromCustomer');
  assert.equal(collected.get('inboundPickupCollectedByAccountId'), accountId);
  assert.equal(collected.get('inboundPickupCollectedByProfileId'), deliveryProfileId);
  const handoffEvents = await readEvents(activeId);
  assert.equal(handoffEvents.size, 1);
  assert.equal(handoffEvents.docs[0].get('type'), 'inbound_pickup_collected_from_customer');
  await assert.rejects(
    () => tailoring.advanceProductionDeliveryOrder.run({
      orderId: activeId, accountId, profileId: deliveryProfileId, action: 'collectInbound',
    }, auth(`${testRunId}-partner-uid`)),
    (error) => error.code === 'permission-denied',
  );
  assert.equal((await readEvents(activeId)).size, 1);
});


test('assigned Delivery Partner accepts and completes with the customer PIN only once', async () => {
  const accountId = `${testRunId}-delivery`;
  const profileId = 'delivery-profile';
  const partnerUid = `${testRunId}-delivery-uid`;
  const id = orderId('outbound-delivery');
  createdAccountIds.add(accountId);
  const account = db.collection('accounts').doc(accountId);
  await account.set({mobileE164: '+15550000999'});
  await account.collection('profiles').doc(profileId).set({
    role: 'partner', partnerType: 'deliveryPartner', status: 'active',
    operationalStatus: 'active', activationStatus: 'active',
    approvalStatus: 'approved', kycStatus: 'verified',
    partnerData: {extensions: {deliveryPartner: {
      serviceLocation: {serviceAreaPincodes: ['411057']},
      capabilities: {declaredCapabilityCodes: ['deliveryPartner.customerDelivery']},
    }}},
  });
  await seedOrder(id, {
    status: 'readyForPickup', paymentStatus: 'fullyPaid', deliveryPincode: '411057',
    outboundHandoverStatus: 'assigned', outboundHandoverPartnerType: 'deliveryPartner',
    outboundHandoverPartnerAccountId: accountId, outboundHandoverPartnerProfileId: profileId,
    deliveryPinGeneratedAt: admin.firestore.Timestamp.now(),
  });
  const pinRef = db.collection('orders').doc(id).collection('private').doc('delivery_pin');
  await pinRef.set({
    customerId: 'customer-owner', assignedPartnerAccountId: accountId,
    assignedPartnerProfileId: profileId, pin: '1234',
    pinHash: createHash('sha256').update('1234').digest('hex'),
  });
  const args = {orderId: id, accountId, profileId};
  await assert.rejects(() => tailoring.getCustomerOrderDeliveryPin.run(
    {orderId: id}, auth('another-customer')), (error) => error.code === 'permission-denied');
  assert.equal((await tailoring.getCustomerOrderDeliveryPin.run(
    {orderId: id}, auth('customer-owner'))).pin, '1234');
  await assert.rejects(() => tailoring.advanceProductionDeliveryOrder.run(
    {...args, action: 'accept'}, auth('outsider', '+15550000000')),
    (error) => error.code === 'permission-denied');
  assert.equal((await tailoring.advanceProductionDeliveryOrder.run(
    {...args, action: 'accept'}, auth(partnerUid))).status, 'outForDelivery');
  await assert.rejects(() => tailoring.advanceProductionDeliveryOrder.run(
    {...args, action: 'delivered', deliveryPin: '0000'}, auth(partnerUid)),
    (error) => error.code === 'failed-precondition');
  assert.equal((await db.collection('orders').doc(id).get()).get('status'), 'outForDelivery');
  assert.equal((await tailoring.advanceProductionDeliveryOrder.run(
    {...args, action: 'delivered', deliveryPin: '1234'}, auth(partnerUid))).status, 'delivered');
  assert.equal((await pinRef.get()).exists, false);
  await assert.rejects(() => tailoring.getCustomerOrderDeliveryPin.run(
    {orderId: id}, auth('customer-owner')), (error) => error.code === 'failed-precondition');
  await assert.rejects(() => tailoring.advanceProductionDeliveryOrder.run(
    {...args, action: 'delivered', deliveryPin: '1234'}, auth(partnerUid)),
    (error) => error.code === 'permission-denied');
  assert.equal((await readEvents(id)).size, 2);
});


test('Rental and Event offline requests use the shared Helpdesk lifecycle without creating transactional orders', async () => {
  const rentalCustomerUid = `${testRunId}-rental-customer`;
  const eventCustomerUid = `${testRunId}-event-customer`;
  const rental = await helpdesk.createCustomerSupportTicket.run({
    category: 'Other',
    subject: 'Dress rental inquiry · Wedding',
    message: 'Need rental options for an upcoming wedding event.',
    customerName: 'Synthetic Rental Customer',
    requestType: 'dress_rental',
    requestDetails: {occasion: 'Wedding', eventDate: '2027-01-15', rentalDuration: '3 days'},
  }, auth(rentalCustomerUid, '+15550000881'));
  const event = await helpdesk.createCustomerSupportTicket.run({
    category: 'Other',
    subject: 'Event order inquiry · Family function',
    message: 'Need coordination for a small family event order.',
    customerName: 'Synthetic Event Customer',
    requestType: 'bulk_order',
    requestDetails: {eventType: 'Family function', outfitCount: 6, eventLocation: 'Pune'},
  }, auth(eventCustomerUid, '+15550000882'));
  createdTicketIds.add(rental.ticketId);
  createdTicketIds.add(event.ticketId);
  assert.notEqual(rental.ticketId, event.ticketId);
  assert.equal(rental.status, 'Open');
  assert.equal(event.status, 'Open');

  const rentalTicket = await db.collection('support_tickets').doc(rental.ticketId).get();
  const eventTicket = await db.collection('support_tickets').doc(event.ticketId).get();
  assert.equal(rentalTicket.get('customerUid'), rentalCustomerUid);
  assert.equal(rentalTicket.get('requestType'), 'dress_rental');
  assert.equal(rentalTicket.get('assignedTeam'), 'customer_support');
  assert.equal(eventTicket.get('customerUid'), eventCustomerUid);
  assert.equal(eventTicket.get('requestType'), 'bulk_order');
  assert.equal(eventTicket.get('assignedTeam'), 'customer_support');
  assert.equal((await db.collection('orders').where('customerId', '==', rentalCustomerUid).get()).size, 0);
  assert.equal((await db.collection('orders').where('customerId', '==', eventCustomerUid).get()).size, 0);

  const supportUid = `${testRunId}-helpdesk`;
  await db.doc('config/support').set({supportUids: [supportUid]});
  await helpdesk.updateHelpdeskTicket.run({
    ticketId: rental.ticketId,
    status: 'In Progress',
    assignedTeam: 'customer_support',
    response: 'Helpdesk is reviewing this offline request.',
  }, auth(supportUid));
  const customerUpdate = await helpdesk.updateCustomerServiceRequest.run({
    ticketId: rental.ticketId,
    action: 'comment',
    comment: 'Please share an update when available.',
  }, auth(rentalCustomerUid, '+15550000881'));
  assert.equal(customerUpdate.status, 'In Progress');
  await assert.rejects(
    () => helpdesk.updateCustomerServiceRequest.run({
      ticketId: rental.ticketId, action: 'comment', comment: 'Not my request',
    }, auth(eventCustomerUid, '+15550000882')),
    (error) => error.code === 'permission-denied',
  );
  await helpdesk.updateCustomerServiceRequest.run({
    ticketId: event.ticketId,
    action: 'completed',
  }, auth(eventCustomerUid, '+15550000882'));

  const updatedRental = await db.collection('support_tickets').doc(rental.ticketId).get();
  const closedEvent = await db.collection('support_tickets').doc(event.ticketId).get();
  assert.equal(updatedRental.get('status'), 'In Progress');
  assert.equal(updatedRental.get('customerComments').length, 1);
  assert.equal(closedEvent.get('status'), 'Closed');
  assert.equal(closedEvent.get('customerResolution'), 'completed');
  const activity = await db.collection('support_ticket_activity')
      .where('ticketId', '==', rental.ticketId).get();
  assert.equal(activity.size, 1);
  assert.equal(activity.docs[0].get('actorRole'), 'support');
});

test('only the current approved Tailor can obtain a linked recording playback grant', async () => {
  const id = orderId('recording-access');
  const accountId = `${testRunId}-recording-tailor`;
  const profileId = 'tailor-profile';
  const offerId = 'offer-1';
  const storagePath = `order_instruction_media/customer-owner/orders/${id}/voice.m4a`;
  createdAccountIds.add(accountId);
  const account = db.doc(`accounts/${accountId}`);
  const profile = account.collection('profiles').doc(profileId);
  const offer = profile.collection('order_offers').doc(offerId);
  const grant = db.doc(`order_note_access/${id}/actors/tailor-uid`);
  try {
    await seedOrder(id, {assignmentStatus: 'offered', instructionMedia: [{kind: 'audio', storagePath}]});
    await account.set({mobileE164: '+15550000999'});
    await profile.set({role: 'partner', partnerType: 'tailor', status: 'active',
      operationalStatus: 'active', activationStatus: 'active', approvalStatus: 'approved', kycStatus: 'verified'});
    await db.doc(`order_assignment_state/${id}`).set({
      status: 'offered', currentOfferId: offerId, activeCandidate: {accountId, profileId},
    });
    await offer.set({offerId, status: 'offered', targetAccountId: accountId, targetProfileId: profileId,
      expiresAt: admin.firestore.Timestamp.fromMillis(Date.now() + 60000)});
    const args = {orderId: id, storagePath, accountId, profileId, accessMode: 'storage'};
    assert.deepEqual(await tailoring.getTailoringOrderInstructionMediaUrl.run(args, auth('tailor-uid')), {storagePath});
    assert.equal((await grant.get()).get('customerUid'), 'customer-owner');
    await assert.rejects(() => tailoring.getTailoringOrderInstructionMediaUrl.run(args, auth('other', '+15550000000')),
      (error) => error.code === 'permission-denied');
    await assert.rejects(() => tailoring.getTailoringOrderInstructionMediaUrl.run(
      {...args, storagePath: storagePath.replace('voice.m4a', 'other.m4a')}, auth('tailor-uid')),
      (error) => error.code === 'permission-denied');
  } finally {
    await Promise.all([grant.delete(), offer.delete()]);
  }
});

test('Admin and Helpdesk can authorize linked voice and video notes without granting outsiders access', async () => {
  const id = orderId('staff-recording-access');
  const prefix = `order_instruction_media/customer-owner/orders/${id}`;
  const paths = [`${prefix}/voice.m4a`, `${prefix}/video.mp4`];
  const actors = ['recording-admin', 'recording-support', 'recording-outsider'];
  const grants = actors.map((uid) => db.doc(`order_note_access/${id}/actors/${uid}`));
  try {
    await seedOrder(id, {assignmentStatus: 'offered', instructionMedia: [
      {kind: 'audio', storagePath: paths[0]}, {kind: 'video', storagePath: paths[1]},
    ]});
    await db.doc('config/admin').set({adminUids: [actors[0]]});
    await db.doc('config/support').set({supportUids: [actors[1]]});
    for (const uid of actors.slice(0, 2)) {
      for (const storagePath of paths) {
        assert.deepEqual(await tailoring.getTailoringOrderInstructionMediaUrl.run(
          {orderId: id, storagePath, accessMode: 'storage'}, auth(uid)), {storagePath});
      }
      const grant = await db.doc(`order_note_access/${id}/actors/${uid}`).get();
      assert.deepEqual(grant.get('paths'), paths);
      assert.equal(grant.get('customerUid'), 'customer-owner');
    }
    await assert.rejects(() => tailoring.getTailoringOrderInstructionMediaUrl.run(
      {orderId: id, storagePath: paths[0], accessMode: 'storage'}, auth(actors[2])),
    (error) => error.code === 'permission-denied');
    assert.equal((await grants[2].get()).exists, false);
  } finally {
    await Promise.all(grants.map((grant) => grant.delete()));
  }
});
