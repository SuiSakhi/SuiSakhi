import assert from 'node:assert/strict';
import {after, before, test} from 'node:test';
import {createRequire} from 'node:module';
import {randomUUID} from 'node:crypto';

const functionsRequire = createRequire(new URL('../../firebase/functions/index.js', import.meta.url));
const admin = functionsRequire('firebase-admin');
if (!admin.apps.length) {
  admin.initializeApp({projectId: process.env.GCLOUD_PROJECT || 'demo-suisakhi-rules'});
}
const garmentCare = functionsRequire('./garment_care.js');
const db = admin.firestore();
const testRunId = `reg-${randomUUID().replaceAll('-', '')}`;
const fixtures = [];
const customerAccounts = new Set();
const partnerAccounts = new Set();
const checkoutIds = new Set();
let priorPricingPointer = null;
let priorSequenceCounter = null;

function auth(uid) {
  return {auth: {uid, token: {phone_number: '+15550000999'}}};
}

function futurePickupAtMillis() {
  const indiaDate = Object.fromEntries(new Intl.DateTimeFormat('en-US', {
    timeZone: 'Asia/Kolkata', year: 'numeric', month: 'numeric', day: 'numeric',
  }).formatToParts(new Date()).map(({type, value}) => [type, value]));
  return Date.UTC(Number(indiaDate.year), Number(indiaDate.month) - 1, Number(indiaDate.day) + 1, 3, 30);
}

async function seedInvoice(label) {
  const orderId = `${testRunId}-${label}-order`;
  const deliveryGroupId = `${testRunId}-${label}-group`;
  const jobId = `${testRunId}-${label}-job`;
  const customerUid = `${testRunId}-${label}-customer`;
  const paymentId = `payment_${deliveryGroupId}`;
  const invoiceRef = db.collection('garment_care_invoices').doc(deliveryGroupId);
  fixtures.push({orderId, deliveryGroupId, jobId, customerUid, paymentId, invoiceId: invoiceRef.id});
  await Promise.all([
    db.collection('garment_care_orders').doc(orderId).set({
      customerUid,
      orderNumber: `${testRunId}-${label}`,
      paymentStatus: 'unpaid',
      statusProjection: 'awaiting_payment',
    }),
    db.collection('garment_care_orders').doc(orderId)
      .collection('delivery_groups').doc(deliveryGroupId).set({
        invoiceStatus: 'issued',
        paymentStatus: 'requiresCustomerAction',
      }),
    db.collection('garment_care_service_jobs').doc(jobId).set({
      orderId,
      deliveryGroupId,
      garmentId: `${testRunId}-${label}-garment`,
      status: 'completed',
    }),
    invoiceRef.set({
      orderId,
      deliveryGroupId,
      paymentId,
      customerUid,
      invoiceStatus: 'issued',
      grandTotal: 845,
      currency: 'INR',
      lines: [{jobId, garmentId: `${testRunId}-${label}-garment`, amount: 845}],
    }),
    db.collection('garment_care_payments').doc(paymentId).set({
      orderId,
      deliveryGroupId,
      invoiceId: invoiceRef.id,
      customerUid,
      amount: 845,
      status: 'requiresCustomerAction',
    }),
  ]);
  return {orderId, deliveryGroupId, jobId, customerUid, paymentId, invoiceId: invoiceRef.id};
}

async function seedCustomerReturn(label, {
  includePendingService = false,
  includeCompletedSiblingService = false,
} = {}) {
  const orderId = `${testRunId}-${label}-order`;
  const deliveryGroupId = `${testRunId}-${label}-group`;
  const jobId = `${testRunId}-${label}-job`;
  const siblingJobId = `${testRunId}-${label}-sibling-job`;
  const pendingJobId = `${testRunId}-${label}-pending-job`;
  const customerUid = `${testRunId}-${label}-customer`;
  const partnerAccountId = `${testRunId}-${label}-partner-account`;
  const partnerProfileId = `${testRunId}-${label}-partner-profile`;
  const garmentId = `${testRunId}-${label}-garment`;
  const shipmentId = `${testRunId}-${label}-shipment`;
  const packageId = `${testRunId}-${label}-package`;
  const paymentId = `payment_${deliveryGroupId}`;
  partnerAccounts.add(partnerAccountId);
  fixtures.push({
    orderId, deliveryGroupId, jobId, customerUid, paymentId,
    invoiceId: deliveryGroupId, shipmentId, garmentId, packageId,
  });
  const orderRef = db.collection('garment_care_orders').doc(orderId);
  const jobRef = db.collection('garment_care_service_jobs').doc(jobId);
  const shipmentRef = db.collection('garment_care_shipments').doc(shipmentId);
  const seedTasks = [
    orderRef.set({
      customerUid,
      orderNumber: `${testRunId}-${label}`,
      customerPhone: '+15550000999',
      pickupAddressSnapshot: {name: 'Regression Customer', mobileNumber: '+15550000999'},
      cartCheckoutId: null,
      statusProjection: 'awaiting_delivery',
      paymentStatus: 'paid',
      paymentActionRequired: false,
    }),
    orderRef.collection('delivery_groups').doc(deliveryGroupId).set({
      invoiceStatus: 'paid',
      paymentStatus: 'paid',
    }),
    jobRef.set({
      orderId,
      orderNumber: `${testRunId}-${label}`,
      deliveryGroupId,
      garmentId,
      status: 'completed',
      assignedPartnerAccountId: partnerAccountId,
      assignedPartnerProfileId: partnerProfileId,
      assignedPartnerName: 'Regression Garment Care',
      assignedPartnerContactPhone: '+15550000001',
    }),
    db.collection('garment_identities').doc(garmentId).set({customerUid}),
    db.collection('garment_care_invoices').doc(deliveryGroupId).set({
      orderId,
      orderNumber: `${testRunId}-${label}`,
      deliveryGroupId,
      paymentId,
      customerUid,
      invoiceStatus: 'paid',
      grandTotal: 100,
      currency: 'INR',
    }),
    db.collection('garment_care_payments').doc(paymentId).set({
      orderId,
      deliveryGroupId,
      invoiceId: deliveryGroupId,
      customerUid,
      amount: 100,
      capturedAmount: 100,
      currency: 'INR',
      status: 'captured',
      providerVerifiedCapture: true,
    }),
    shipmentRef.set({
      shipmentId,
      orderId,
      orderNumber: `${testRunId}-${label}`,
      deliveryGroupId,
      garmentId,
      garmentIds: [garmentId],
      returnJobIds: includePendingService
        ? [jobId, pendingJobId]
        : includeCompletedSiblingService ? [jobId, siblingJobId] : [jobId],
      packageId,
      shipmentType: 'customer_return',
      deliveryMode: 'service_partner',
      toCustomerUid: customerUid,
      fromPartnerAccountId: partnerAccountId,
      fromPartnerProfileId: partnerProfileId,
      deliveryPartnerName: 'Regression Garment Care',
      deliveryPartnerContactPhone: '+15550000001',
      status: 'planned',
      careComplete: true,
      paymentStatusAtDelivery: 'paid',
    }),
    db.collection('garment_care_packages').doc(packageId).set({
      packageId,
      orderId,
      garmentIds: [garmentId],
      packageType: 'customer_return_container',
    }),
    db.collection('accounts').doc(partnerAccountId).set({mobileE164: '+15550000999'}),
    db.collection('accounts').doc(partnerAccountId).collection('profiles')
      .doc(partnerProfileId).set({
        role: 'partner',
        partnerType: 'garmentCare',
        status: 'active',
        operationalStatus: 'active',
        activationStatus: 'active',
        approvalStatus: 'approved',
        kycStatus: 'verified',
        contactPhone: '+15550000001',
      }),
  ];
  if (includePendingService) {
    seedTasks.push(db.collection('garment_care_service_jobs').doc(pendingJobId).set({
      orderId,
      deliveryGroupId,
      garmentId,
      status: 'queued',
      assignedPartnerAccountId: partnerAccountId,
      assignedPartnerProfileId: partnerProfileId,
    }));
  }
  if (includeCompletedSiblingService) {
    seedTasks.push(db.collection('garment_care_service_jobs').doc(siblingJobId).set({
      orderId,
      deliveryGroupId,
      garmentId,
      status: 'completed',
      assignedPartnerAccountId: partnerAccountId,
      assignedPartnerProfileId: partnerProfileId,
    }));
  }
  await Promise.all(seedTasks);
  return {
    orderId, deliveryGroupId, jobId, siblingJobId, pendingJobId, customerUid,
    partnerAccountId, partnerProfileId, garmentId, shipmentId,
  };
}

async function cleanup() {
  for (const checkoutId of checkoutIds) {
    const checkoutRef = db.collection('garment_care_checkouts').doc(checkoutId);
    const checkout = await checkoutRef.get();
    const orderIds = checkout.exists && Array.isArray(checkout.get('orderIds'))
      ? checkout.get('orderIds') : [];
    for (const orderId of orderIds) {
      const orderRef = db.collection('garment_care_orders').doc(orderId);
      const [order, items, events, groups, jobs, shipments, packages] = await Promise.all([
        orderRef.get(), orderRef.collection('items').get(), orderRef.collection('events').get(),
        orderRef.collection('delivery_groups').get(),
        db.collection('garment_care_service_jobs').where('orderId', '==', orderId).get(),
        db.collection('garment_care_shipments').where('orderId', '==', orderId).get(),
        db.collection('garment_care_packages').where('orderId', '==', orderId).get(),
      ]);
      const garmentIds = new Set([
        ...items.docs.map((doc) => doc.get('garmentId')),
        ...jobs.docs.map((doc) => doc.get('garmentId')),
      ].filter(Boolean));
      const packageIds = new Set([
        ...(order.exists && Array.isArray(order.get('packageIds')) ? order.get('packageIds') : []),
        ...shipments.docs.map((doc) => doc.get('packageId')),
        ...packages.docs.map((doc) => doc.id),
      ].filter(Boolean));
      await Promise.all([
        ...items.docs.map((doc) => doc.ref.delete()),
        ...events.docs.map((doc) => doc.ref.delete()),
        ...groups.docs.map((doc) => doc.ref.delete()),
        ...jobs.docs.map((doc) => doc.ref.delete()),
        ...shipments.docs.map((doc) => doc.ref.delete()),
        ...[...packageIds].map((id) => db.collection('garment_care_packages').doc(id).delete()),
        ...[...garmentIds].map((id) => db.collection('garment_identities').doc(id).delete()),
        orderRef.delete(),
      ]);
    }
    await checkoutRef.delete();
  }
  for (const accountId of customerAccounts) {
    const accountRef = db.collection('accounts').doc(accountId);
    const [profiles, addresses] = await Promise.all([
      accountRef.collection('profiles').get(),
      accountRef.collection('addresses').get(),
    ]);
    const drafts = (await Promise.all(profiles.docs.map((profile) =>
      profile.ref.collection('garment_care_cart_drafts').get()))).flatMap((snap) => snap.docs);
    await Promise.all([
      ...profiles.docs.map((doc) => doc.ref.delete()),
      ...addresses.docs.map((doc) => doc.ref.delete()),
      ...drafts.map((doc) => doc.ref.delete()),
      accountRef.delete(),
    ]);
  }
  const pricingPointerRef = db.doc('config/garmentCarePricing');
  if (priorPricingPointer) await pricingPointerRef.set(priorPricingPointer);
  else await pricingPointerRef.delete();
  await db.collection('garment_care_pricing_versions').doc(`${testRunId}-pricing`).delete();
  const sequenceRef = db.collection('garment_care_order_number_counters').doc('global');
  if (priorSequenceCounter) await sequenceRef.set(priorSequenceCounter);
  else await sequenceRef.delete();
  for (const fixture of fixtures) {
    const orderRef = db.collection('garment_care_orders').doc(fixture.orderId);
    const [events, jobs, paymentEvents, shipments, custodyEvents, historyEvents] = await Promise.all([
      orderRef.collection('events').get(),
      db.collection('garment_care_service_jobs').where('orderId', '==', fixture.orderId).get(),
      db.collection('garment_care_payment_events').where('invoiceId', '==', fixture.invoiceId).get(),
      db.collection('garment_care_shipments').where('orderId', '==', fixture.orderId).get(),
      fixture.shipmentId
        ? db.collection('garment_care_custody_events').where('shipmentId', '==', fixture.shipmentId).get()
        : Promise.resolve({docs: []}),
      fixture.shipmentId
        ? db.collection('garment_care_history_events').where('shipmentId', '==', fixture.shipmentId).get()
        : Promise.resolve({docs: []}),
    ]);
    const shipmentEvents = (await Promise.all(shipments.docs.map((shipment) =>
      shipment.ref.collection('events').get()))).flatMap((snapshot) => snapshot.docs);
    await Promise.all([
      ...events.docs.map((doc) => doc.ref.delete()),
      ...jobs.docs.map((doc) => doc.ref.delete()),
      ...paymentEvents.docs.map((doc) => doc.ref.delete()),
      ...custodyEvents.docs.map((doc) => doc.ref.delete()),
      ...historyEvents.docs.map((doc) => doc.ref.delete()),
      ...shipmentEvents.map((doc) => doc.ref.delete()),
      ...shipments.docs.map((doc) => doc.ref.delete()),
      orderRef.collection('delivery_groups').doc(fixture.deliveryGroupId).delete(),
      orderRef.delete(),
      db.collection('garment_care_invoices').doc(fixture.invoiceId).delete(),
      db.collection('garment_care_payments').doc(fixture.paymentId).delete(),
    ]);
  }
  for (const accountId of partnerAccounts) {
    const accountRef = db.collection('accounts').doc(accountId);
    const profiles = await accountRef.collection('profiles').get();
    await Promise.all([...profiles.docs.map((doc) => doc.ref.delete()), accountRef.delete()]);
  }
  await db.doc('config/payouts').delete();
}

before(async () => {
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    throw new Error('Garment Care integration tests require the Firestore emulator.');
  }
  const accountId = `${testRunId}-routing-account`;
  partnerAccounts.add(accountId);
  await db.doc(`accounts/${accountId}/profiles/care`).set({
    role: 'partner', partnerType: 'garmentCare', status: 'active', operationalStatus: 'active',
    activationStatus: 'active', approvalStatus: 'approved', kycStatus: 'verified',
    partnerData: {extensions: {garmentCare: {
      operational: {availableForOrders: true, adminPriority: 1, openAt: '08:00', closeAt: '23:00'},
      capabilities: {declaredCapabilityCodes: ['garmentCare.pickupDelivery', 'garmentCare.laundry',
        'garmentCare.dryCleaning', 'garmentCare.steamPressing', 'garmentCare.rollPress',
        'garmentCare.pressing', 'garmentCare.stainRemoval', 'garmentCare.fabricCare',
        'garmentCare.sareeCare', 'garmentCare.specialGarmentCare', 'garmentCare.homeTextileCare',
        'garmentCare.footwearCare', 'garmentCare.accessoriesCare']},
    }}},
  });
});
after(cleanup);

test('Garment Care sandbox invoice payment completes once and a repeat is idempotent', async () => {
  const fixture = await seedInvoice('payment');
  await db.doc('config/payouts').set({sandboxMode: true});
  const result = await garmentCare.completeSandboxGarmentCarePayment.run({
    invoiceId: fixture.invoiceId,
    paymentMethod: 'upi',
  }, auth(fixture.customerUid));
  assert.deepEqual(result, {
    status: 'paid', alreadyPaid: false, amount: 845, orderPaymentStatus: 'paid',
  });

  const invoice = await db.collection('garment_care_invoices').doc(fixture.invoiceId).get();
  const payment = await db.collection('garment_care_payments').doc(fixture.paymentId).get();
  const order = await db.collection('garment_care_orders').doc(fixture.orderId).get();
  assert.equal(invoice.get('invoiceStatus'), 'paid');
  assert.equal(payment.get('status'), 'captured');
  assert.equal(payment.get('providerVerifiedCapture'), true);
  assert.equal(payment.get('providerReadiness'), 'sandbox_test_only_no_money_moved');
  assert.equal(order.get('paymentStatus'), 'paid');
  assert.equal(order.get('statusProjection'), 'awaiting_delivery');
  assert.equal((await order.ref.collection('events').get()).size, 1);

  const repeated = await garmentCare.completeSandboxGarmentCarePayment.run({
    invoiceId: fixture.invoiceId,
    paymentMethod: 'upi',
  }, auth(fixture.customerUid));
  assert.deepEqual(repeated, {status: 'paid', alreadyPaid: true, amount: 845});
  assert.equal((await order.ref.collection('events').get()).size, 1);
});

test('Garment Care payment enforces invoice ownership and live-mode guard without recording payment', async () => {
  const fixture = await seedInvoice('payment-guard');
  await db.doc('config/payouts').set({sandboxMode: true});
  await assert.rejects(
    () => garmentCare.completeSandboxGarmentCarePayment.run({
      invoiceId: fixture.invoiceId,
      paymentMethod: 'card',
    }, auth(`${testRunId}-other-customer`)),
    (error) => error.code === 'permission-denied',
  );
  await db.doc('config/payouts').set({sandboxMode: false});
  await assert.rejects(
    () => garmentCare.completeSandboxGarmentCarePayment.run({
      invoiceId: fixture.invoiceId,
      paymentMethod: 'card',
    }, auth(fixture.customerUid)),
    (error) => error.code === 'failed-precondition',
  );
  assert.equal((await db.collection('garment_care_invoices').doc(fixture.invoiceId).get()).get('invoiceStatus'), 'issued');
  assert.equal((await db.collection('garment_care_payments').doc(fixture.paymentId).get()).get('status'), 'requiresCustomerAction');
  assert.equal((await db.collection('garment_care_orders').doc(fixture.orderId).collection('events').get()).size, 0);
});

test('Garment Care checkout retry returns the original order IDs without creating another order', async () => {
  const accountId = `${testRunId}-checkout-account`;
  const customerUid = `${testRunId}-checkout-customer`;
  const profileId = `${testRunId}-checkout-profile`;
  const checkoutId = `${testRunId}-existing-checkout`;
  const existingOrderId = `${testRunId}-existing-order`;
  customerAccounts.add(accountId);
  checkoutIds.add(checkoutId);
  await db.collection('accounts').doc(accountId).set({mobileE164: '+15550000999'});
  await db.collection('accounts').doc(accountId).collection('profiles').doc(profileId).set({
    role: 'customer', status: 'active', displayName: 'Synthetic Customer',
  });
  await db.collection('garment_care_checkouts').doc(checkoutId).set({
    checkoutId,
    customerUid,
    customerAccountId: accountId,
    customerProfileId: profileId,
    orderIds: [existingOrderId],
    orders: [{orderId: existingOrderId, orderNumber: '411057-SYN001', serviceGroupCode: 'wash_care'}],
  });

  const result = await garmentCare.createGarmentCareOrder.run({
    customerAccountId: accountId,
    customerProfileId: profileId,
    checkoutRequestId: checkoutId,
  }, auth(customerUid));
  assert.equal(result.alreadyCreated, true);
  assert.equal(result.checkoutId, checkoutId);
  assert.deepEqual(result.orderIds, [existingOrderId]);
  assert.equal((await db.collection('garment_care_orders').doc(existingOrderId).get()).exists, false);
});

test('Garment Care checkout retry cannot reveal another profile’s checkout', async () => {
  const accountId = `${testRunId}-profile-account`;
  const customerUid = `${testRunId}-profile-customer`;
  const ownerProfileId = `${testRunId}-profile-owner`;
  const otherProfileId = `${testRunId}-profile-other`;
  const checkoutId = `${testRunId}-private-checkout`;
  customerAccounts.add(accountId);
  checkoutIds.add(checkoutId);
  await db.collection('accounts').doc(accountId).set({mobileE164: '+15550000999'});
  const profiles = db.collection('accounts').doc(accountId).collection('profiles');
  await Promise.all([
    profiles.doc(ownerProfileId).set({role: 'customer', status: 'active'}),
    profiles.doc(otherProfileId).set({role: 'customer', status: 'active'}),
  ]);
  await db.collection('garment_care_checkouts').doc(checkoutId).set({
    checkoutId,
    customerUid,
    customerAccountId: accountId,
    customerProfileId: ownerProfileId,
    orderIds: [`${testRunId}-private-order`],
    orders: [],
  });

  await assert.rejects(
    () => garmentCare.createGarmentCareOrder.run({
      customerAccountId: accountId,
      customerProfileId: otherProfileId,
      checkoutRequestId: checkoutId,
    }, auth(customerUid)),
    (error) => error.code === 'permission-denied',
  );
});

test('Garment Care checkout creates a linked order, job, garment identity and pickup shipment once', async () => {
  const accountId = `${testRunId}-full-checkout-account`;
  const customerUid = `${testRunId}-full-checkout-customer`;
  const profileId = `${testRunId}-full-checkout-profile`;
  const addressId = `${testRunId}-full-checkout-address`;
  const checkoutId = `${testRunId}-full-checkout-key`;
  const pricingVersionId = `${testRunId}-pricing`;
  customerAccounts.add(accountId);
  checkoutIds.add(checkoutId);
  const pricingPointerRef = db.doc('config/garmentCarePricing');
  const sequenceRef = db.collection('garment_care_order_number_counters').doc('global');
  const [oldPointer, oldCounter] = await Promise.all([pricingPointerRef.get(), sequenceRef.get()]);
  priorPricingPointer = oldPointer.exists ? oldPointer.data() : null;
  priorSequenceCounter = oldCounter.exists ? oldCounter.data() : null;

  const pickupAtMillis = futurePickupAtMillis();
  await Promise.all([
    db.collection('accounts').doc(accountId).set({mobileE164: '+15550000999'}),
    db.collection('accounts').doc(accountId).collection('profiles').doc(profileId).set({
      role: 'customer', status: 'active', displayName: 'Synthetic Care Customer',
    }),
    db.collection('accounts').doc(accountId).collection('addresses').doc(addressId).set({
      status: 'active', addressType: 'Home', name: 'Synthetic Care Customer',
      mobileNumber: '+15550000999', addressLine1: '100 Test Lane', cityName: 'Pune',
      stateName: 'Maharashtra', pincode: '411057', formattedAddress: '100 Test Lane, Pune 411057',
    }),
    pricingPointerRef.set({activeVersionId: pricingVersionId}),
    db.collection('garment_care_pricing_versions').doc(pricingVersionId).set({
      currency: 'INR', pricingModelVersion: 3, taxPercent: 0, logisticsAmount: 0,
      serviceRates: {
        wash_iron: {customerAmount: 200, partnerAmount: 150},
        wash_fold: {customerAmount: 180, partnerAmount: 135},
        steam_ironing: {customerAmount: 100, partnerAmount: 75},
        roll_pressing: {customerAmount: 120, partnerAmount: 90},
      },
    }),
  ]);

  const data = {
    customerAccountId: accountId,
    customerProfileId: profileId,
    pickupAddressId: addressId,
    checkoutRequestId: checkoutId,
    items: [{
      groupCode: 'washing_cleaning',
      serviceIds: ['wash_iron'],
      quantity: 1,
      itemTypeCode: 'shirt',
      displayName: 'Synthetic test shirt',
      material: 'cotton',
      conditionNotes: 'No visible damage in synthetic test fixture.',
      careNotes: 'Local emulator regression item.',
    }],
    pickupByServiceGroup: {
      washing_cleaning: {
        pickupSlot: '9:00 AM–1:00 PM',
        preferredPickupAtMillis: pickupAtMillis,
      },
    },
  };
  const result = await garmentCare.createGarmentCareOrder.run(data, auth(customerUid));
  assert.equal(result.checkoutId, checkoutId);
  assert.equal(result.orderIds.length, 1);
  assert.equal(result.jobIds.length, 1);
  const orderRef = db.collection('garment_care_orders').doc(result.orderIds[0]);
  const [checkout, order, items, groups, jobs, shipments] = await Promise.all([
    db.collection('garment_care_checkouts').doc(checkoutId).get(),
    orderRef.get(), orderRef.collection('items').get(), orderRef.collection('delivery_groups').get(),
    db.collection('garment_care_service_jobs').where('orderId', '==', result.orderIds[0]).get(),
    db.collection('garment_care_shipments').where('orderId', '==', result.orderIds[0]).get(),
  ]);
  assert.equal(checkout.get('customerUid'), customerUid);
  assert.deepEqual(checkout.get('orderIds'), result.orderIds);
  assert.equal(order.get('statusProjection'), 'partner_assignment');
  assert.equal(order.get('estimatedGrandTotal'), 200);
  assert.equal(items.size, 1);
  assert.equal(items.docs[0].get('serviceIds')[0], 'wash_iron');
  assert.equal(groups.size, 1);
  assert.equal(groups.docs[0].get('pickupSlot'), '9:00 AM–1:00 PM');
  assert.equal(groups.docs[0].get('preferredPickupAt').toMillis(), pickupAtMillis);
  assert.equal(jobs.size, 1);
  assert.equal(jobs.docs[0].get('status'), 'queued');
  assert.equal(jobs.docs[0].get('dispatchEligible'), true);
  assert.equal(shipments.size, 1);
  assert.equal(shipments.docs[0].get('shipmentType'), 'customer_pickup');
  assert.equal(shipments.docs[0].get('status'), 'assigned');
  const identity = await db.collection('garment_identities').doc(items.docs[0].get('garmentId')).get();
  assert.equal(identity.get('customerUid'), customerUid);
  assert.equal(identity.get('currentCustodianType'), 'customer');

  const retry = await garmentCare.createGarmentCareOrder.run(data, auth(customerUid));
  assert.equal(retry.alreadyCreated, true);
  assert.deepEqual(retry.orderIds, result.orderIds);
  assert.equal((await db.collection('garment_care_orders').where('cartCheckoutId', '==', checkoutId).get()).size, 1);
});

test('Garment Care checkout preserves one-group and multi-group cart shapes', async () => {
  const accountId = `${testRunId}-group-matrix-account`;
  const customerUid = `${testRunId}-group-matrix-customer`;
  const profileId = `${testRunId}-group-matrix-profile`;
  const addressId = `${testRunId}-group-matrix-address`;
  customerAccounts.add(accountId);
  await Promise.all([
    db.collection('accounts').doc(accountId).set({mobileE164: '+15550000999'}),
    db.collection('accounts').doc(accountId).collection('profiles').doc(profileId).set({
      role: 'customer', status: 'active', displayName: 'Synthetic Group Matrix Customer',
    }),
    db.collection('accounts').doc(accountId).collection('addresses').doc(addressId).set({
      status: 'active', addressType: 'Home', name: 'Synthetic Group Matrix Customer',
      mobileNumber: '+15550000999', addressLine1: '100 Test Lane', cityName: 'Pune',
      stateName: 'Maharashtra', pincode: '411057', formattedAddress: '100 Test Lane, Pune 411057',
    }),
  ]);

  const cases = [
    {
      name: 'several-garments-one-group',
      items: [
        {groupCode: 'washing_cleaning', serviceIds: ['wash_iron'], displayName: 'Matrix shirt'},
        {groupCode: 'washing_cleaning', serviceIds: ['wash_fold'], displayName: 'Matrix kurta'},
      ],
      expectedGroups: ['washing_cleaning'], expectedGarments: 2, expectedItems: 2, expectedJobs: 2,
    },
    {
      name: 'one-order-in-each-group',
      items: [
        {groupCode: 'washing_cleaning', serviceIds: ['wash_iron'], displayName: 'Group wash item'},
        {groupCode: 'pressing_finishing', serviceIds: ['steam_ironing'], displayName: 'Group pressing item'},
      ],
      expectedGroups: ['washing_cleaning', 'pressing_finishing'],
      expectedGarments: 2, expectedItems: 2, expectedJobs: 2,
    },
    {
      name: 'several-garments-across-several-groups',
      items: [
        {
          groupCode: 'washing_cleaning',
          serviceIds: ['wash_iron', 'steam_ironing'],
          serviceSteps: [
            {groupCode: 'washing_cleaning', serviceId: 'wash_iron'},
            {groupCode: 'pressing_finishing', serviceId: 'steam_ironing'},
          ],
          displayName: 'Matrix shirt A',
        },
        {
          groupCode: 'washing_cleaning',
          serviceIds: ['wash_fold', 'roll_pressing'],
          serviceSteps: [
            {groupCode: 'washing_cleaning', serviceId: 'wash_fold'},
            {groupCode: 'pressing_finishing', serviceId: 'roll_pressing'},
          ],
          displayName: 'Matrix shirt B',
        },
      ],
      expectedGroups: ['washing_cleaning', 'pressing_finishing'],
      expectedGarments: 2, expectedItems: 4, expectedJobs: 4,
    },
  ];
  const pickupAtMillis = futurePickupAtMillis();

  for (const scenario of cases) {
    const checkoutId = `${testRunId}-${scenario.name}`;
    checkoutIds.add(checkoutId);
    const items = scenario.items.map((item, index) => ({
      ...item,
      quantity: 1,
      itemTypeCode: 'shirt',
      material: 'cotton',
      conditionNotes: `Synthetic ${scenario.name} item ${index + 1}.`,
      careNotes: 'Group matrix regression.',
    }));
    const pickupByServiceGroup = Object.fromEntries(scenario.expectedGroups.map((groupCode) => [groupCode, {
      pickupSlot: '9:00 AM–1:00 PM', preferredPickupAtMillis: pickupAtMillis,
    }]));
    const result = await garmentCare.createGarmentCareOrder.run({
      customerAccountId: accountId,
      customerProfileId: profileId,
      pickupAddressId: addressId,
      checkoutRequestId: checkoutId,
      items,
      pickupByServiceGroup,
    }, auth(customerUid));

    assert.equal(result.alreadyCreated, undefined, `${scenario.name}: checkout should be created`);
    assert.equal(result.orderIds.length, scenario.expectedGroups.length, `${scenario.name}: order count`);
    assert.equal(result.jobIds.length, scenario.expectedJobs, `${scenario.name}: job count`);
    assert.deepEqual(new Set(result.orders.map((order) => order.serviceGroupCode)), new Set(scenario.expectedGroups));

    const checkout = await db.collection('garment_care_checkouts').doc(checkoutId).get();
    assert.equal(checkout.get('itemCount'), scenario.expectedGarments, `${scenario.name}: garment count`);
    assert.equal(checkout.get('serviceCount'), scenario.expectedJobs, `${scenario.name}: service count`);
    assert.deepEqual(new Set(checkout.get('serviceGroupCodes')), new Set(scenario.expectedGroups));
    assert.deepEqual(checkout.get('orderIds'), result.orderIds);

    const persistedOrders = await Promise.all(result.orderIds.map((orderId) =>
      db.collection('garment_care_orders').doc(orderId).get()));
    const orderJobs = await Promise.all(result.orderIds.map((orderId) =>
      db.collection('garment_care_service_jobs').where('orderId', '==', orderId).get()));
    const orderItems = await Promise.all(result.orderIds.map((orderId) =>
      db.collection('garment_care_orders').doc(orderId).collection('items').get()));
    assert.deepEqual(persistedOrders.map((order) => order.get('serviceGroupCode')).sort(),
      [...scenario.expectedGroups].sort(), `${scenario.name}: one order per service group`);
    assert.equal(orderJobs.flatMap((snapshot) => snapshot.docs).length, scenario.expectedJobs,
      `${scenario.name}: all jobs attached to their group order`);
    assert.equal(orderItems.flatMap((snapshot) => snapshot.docs).length, scenario.expectedJobs,
      `${scenario.name}: one persisted service item per step`);
    for (let index = 0; index < persistedOrders.length; index += 1) {
      assert.equal(persistedOrders[index].get('cartCheckoutId'), checkoutId);
      assert.equal(orderJobs[index].docs.length, orderItems[index].size);
      assert.ok(orderItems[index].size > 0);
    }

    const jobs = orderJobs.flatMap((snapshot) => snapshot.docs.map((doc) => doc.data()));
    const jobsByGarment = new Map();
    for (const job of jobs) {
      const chain = jobsByGarment.get(job.garmentId) || [];
      chain.push(job);
      jobsByGarment.set(job.garmentId, chain);
    }
    assert.equal(jobsByGarment.size, scenario.expectedGarments, `${scenario.name}: garment identity count`);
    for (const chain of jobsByGarment.values()) {
      const roots = chain.filter((job) => !job.dependsOnJobId);
      assert.equal(roots.length, 1, `${scenario.name}: exactly one first service is dispatchable`);
      for (const job of chain.filter((candidate) => candidate.jobId !== roots[0].jobId)) {
        assert.equal(job.dependsOnJobId, roots[0].jobId,
          `${scenario.name}: sequential service remains linked to its prior step`);
      }
    }
  }
});

test('Garment Care return handover repairs legacy job links and completes customer delivery', async () => {
  const fixture = await seedCustomerReturn('handover-repair', {
    includeCompletedSiblingService: true,
  });
  const partnerContext = auth(`${testRunId}-handover-partner`);

  const released = await garmentCare.recordGarmentCareHandover.run({
    shipmentId: fixture.shipmentId,
    partnerAccountId: fixture.partnerAccountId,
    partnerProfileId: fixture.partnerProfileId,
    action: 'release',
    confirmedGarmentIds: [fixture.garmentId],
  }, partnerContext);
  assert.deepEqual(released, {status: 'inTransit'});

  const linkedJob = await db.collection('garment_care_service_jobs').doc(fixture.jobId).get();
  assert.equal(linkedJob.get('returnWithShipmentId'), fixture.shipmentId);
  assert.equal(linkedJob.get('returnWithDeliveryGroupId'), fixture.deliveryGroupId);
  const linkedSiblingJob = await db.collection('garment_care_service_jobs')
    .doc(fixture.siblingJobId).get();
  assert.equal(linkedSiblingJob.get('returnWithShipmentId'), fixture.shipmentId);

  const confirmation = {
    shipmentId: fixture.shipmentId,
    pin: '0999',
    partnerAccountId: fixture.partnerAccountId,
    partnerProfileId: fixture.partnerProfileId,
  };
  await garmentCare.confirmGarmentCareCustomerDelivery.run(confirmation, partnerContext);
  const custodyEventsAfterConfirmation = await db.collection('garment_care_custody_events')
    .where('shipmentId', '==', fixture.shipmentId).get();
  await garmentCare.confirmGarmentCareCustomerDelivery.run(confirmation, partnerContext);

  const [shipment, identity, order, custodyEventsAfterRetry] = await Promise.all([
    db.collection('garment_care_shipments').doc(fixture.shipmentId).get(),
    db.collection('garment_identities').doc(fixture.garmentId).get(),
    db.collection('garment_care_orders').doc(fixture.orderId).get(),
    db.collection('garment_care_custody_events')
      .where('shipmentId', '==', fixture.shipmentId).get(),
  ]);
  assert.equal(shipment.get('status'), 'delivered');
  assert.equal(shipment.get('deliveryPinVerified'), true);
  assert.equal(identity.get('currentCustodianType'), 'customer');
  assert.equal(order.get('statusProjection'), 'completed');
  assert.equal(custodyEventsAfterRetry.size, custodyEventsAfterConfirmation.size,
    'a repeated confirmation must not create duplicate custody events');
});

test('Garment Care return handover still blocks when a service is unfinished', async () => {
  const fixture = await seedCustomerReturn('handover-incomplete', {
    includePendingService: true,
  });
  await assert.rejects(
    () => garmentCare.recordGarmentCareHandover.run({
      shipmentId: fixture.shipmentId,
      partnerAccountId: fixture.partnerAccountId,
      partnerProfileId: fixture.partnerProfileId,
      action: 'release',
      confirmedGarmentIds: [fixture.garmentId],
    }, auth(`${testRunId}-incomplete-partner`)),
    (error) => error.code === 'failed-precondition',
  );
  const [shipment, job, custodyEvents] = await Promise.all([
    db.collection('garment_care_shipments').doc(fixture.shipmentId).get(),
    db.collection('garment_care_service_jobs').doc(fixture.jobId).get(),
    db.collection('garment_care_custody_events')
      .where('shipmentId', '==', fixture.shipmentId).get(),
  ]);
  assert.equal(shipment.get('status'), 'planned');
  assert.equal(job.get('returnWithShipmentId'), undefined);
  assert.equal(custodyEvents.size, 0);
});

test('care voice grants require the assigned approved partner and matching customer path', async () => {
  const accountId = `${testRunId}-audio-account`;
  const profileId = 'care-profile';
  const orderId = `${testRunId}-audio-order`;
  const jobId = `${testRunId}-audio-job`;
  const customerUid = `${testRunId}-audio-customer`;
  const scope = 'care_123';
  const storagePath = `order_instruction_media/${customerUid}/drafts/${scope}/audio_123.m4a`;
  partnerAccounts.add(accountId);
  const grant = db.doc(`care_note_access/${customerUid}/recordings/${scope}/actors/care-uid`);
  try {
    await db.doc(`accounts/${accountId}`).set({mobileE164: '+15550000999'});
    await db.doc(`accounts/${accountId}/profiles/${profileId}`).set({
      role: 'partner', partnerType: 'garmentCare', status: 'active', operationalStatus: 'active',
      activationStatus: 'active', approvalStatus: 'approved', kycStatus: 'verified',
    });
    await db.doc(`garment_care_orders/${orderId}`).set({customerUid});
    await db.doc(`garment_care_service_jobs/${jobId}`).set({
      orderId, assignedPartnerAccountId: accountId, assignedPartnerProfileId: profileId,
      status: 'assigned', careAudioStoragePath: storagePath,
    });
    const args = {jobId, partnerAccountId: accountId, partnerProfileId: profileId, requestAudioAccess: true};
    assert.deepEqual(await garmentCare.getGarmentCarePartnerServiceJobDetails.run(args, auth('care-uid')), {storagePath});
    assert.equal((await grant.get()).get('jobId'), jobId);
    await assert.rejects(() => garmentCare.getGarmentCarePartnerServiceJobDetails.run(
      {...args, partnerProfileId: 'other-profile'}, auth('other')), (error) => error.code === 'permission-denied');
  } finally {
    await Promise.all([grant.delete(), db.doc(`garment_care_orders/${orderId}`).delete(),
      db.doc(`garment_care_service_jobs/${jobId}`).delete()]);
  }
});
