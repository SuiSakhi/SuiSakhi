import assert from 'node:assert/strict';
import {after, before, beforeEach, test} from 'node:test';
import {createRequire} from 'node:module';
import {randomUUID} from 'node:crypto';
import {
  assertFails,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {readFile} from 'node:fs/promises';
import firebase from 'firebase/compat/app';
import 'firebase/compat/firestore';

const functionsRequire = createRequire(new URL('../../firebase/functions/index.js', import.meta.url));
const admin = functionsRequire('firebase-admin');
if (!admin.apps.length) {
  admin.initializeApp({projectId: process.env.GCLOUD_PROJECT || 'demo-suisakhi-rules'});
}
const helpdesk = functionsRequire('../../firebase/functions/helpdesk.js');
const db = admin.firestore();
const projectId = process.env.GCLOUD_PROJECT || 'demo-suisakhi-rules';
const testRunId = `fashion-${randomUUID().replaceAll('-', '')}`;
const adminUid = `${testRunId}-admin`;
const partnerUid = `${testRunId}-partner`;
const customerUid = `${testRunId}-customer`;
const accountId = `${testRunId}-account`;
const profileId = `${testRunId}-brand`;
const directProductId = `${testRunId}-direct-product`;
const enquiryProductId = `${testRunId}-enquiry-product`;
let testEnv;

function callableAuth(uid) {
  return {auth: {uid, token: {phone_number: '+15550000999'}}};
}

function productData({orderMode = 'enquiry', enabled = true} = {}) {
  const now = admin.firestore.Timestamp.now();
  return {
    partnerAccountId: accountId,
    partnerProfileId: profileId,
    partnerType: 'brand',
    sellerName: 'NAQSH',
    name: 'Cotton suit',
    description: 'Regression product',
    categoryCode: 'ready_to_wear',
    categoryLabel: 'Ready-to-wear',
    subcategory: 'Suits',
    priceInr: 450,
    discountPriceInr: null,
    stockQuantity: 4,
    status: 'published',
    brandName: 'NAQSH',
    unit: 'piece',
    fabricComposition: '',
    fabricWidth: '',
    minimumQuantity: 1,
    fashionStoreEnabled: enabled,
    fashionStoreOrderMode: orderMode,
    lastMarketplaceOrderId: null,
    sizes: ['S', 'M'],
    colors: ['Red', 'Blue'],
    images: [],
    createdByUid: partnerUid,
    createdAt: now,
    updatedAt: now,
  };
}

async function seedPartnerAndProducts() {
  await Promise.all([
    db.doc('config/admin').set({adminUids: [adminUid]}),
    db.doc('config/support').set({supportUids: []}),
    db.doc(`accounts/${accountId}`).set({mobileE164: '+15550000999'}),
    db.doc(`accounts/${accountId}/profiles/${profileId}`).set({
      role: 'partner',
      partnerType: 'brand',
      status: 'active',
      operationalStatus: 'active',
      activationStatus: 'active',
      approvalStatus: 'approved',
      kycStatus: 'verified',
      businessName: 'NAQSH',
      fashionStoreEnabled: true,
      fashionStoreOrderMode: 'enquiry',
    }),
    db.doc(`store_products/${directProductId}`).set(productData()),
    db.doc(`store_products/${enquiryProductId}`).set(productData()),
  ]);
}

before(async () => {
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    throw new Error('Fashion Store regression requires the Firestore emulator.');
  }
  testEnv = await initializeTestEnvironment({
    projectId,
    firestore: {
      rules: await readFile(new URL('../../firebase/firestore.rules', import.meta.url), 'utf8'),
    },
  });
});

beforeEach(async () => {
  await testEnv.clearFirestore();
  await seedPartnerAndProducts();
});

after(async () => {
  await testEnv?.cleanup();
});

test('Admin controls update Fashion Store listing visibility and order mode only', async () => {
  const direct = await helpdesk.listHelpdeskOrders.run({
    action: 'updateFashionStorePartnerSettings',
    accountId,
    profileId,
    fashionStoreEnabled: true,
    fashionStoreOrderMode: 'direct_order',
  }, callableAuth(adminUid));
  assert.equal(direct.ok, true);
  assert.equal(direct.updatedProducts, 2);
  for (const productId of [directProductId, enquiryProductId]) {
    const product = await db.doc(`store_products/${productId}`).get();
    assert.equal(product.get('fashionStoreOrderMode'), 'direct_order');
    assert.equal(product.get('fashionStoreEnabled'), true);
  }

  await helpdesk.listHelpdeskOrders.run({
    action: 'updateFashionStorePartnerSettings',
    accountId,
    profileId,
    fashionStoreEnabled: false,
    fashionStoreOrderMode: 'enquiry',
  }, callableAuth(adminUid));
  assert.equal((await db.doc(`accounts/${accountId}/profiles/${profileId}`).get())
    .get('fashionStoreEnabled'), false);
  for (const productId of [directProductId, enquiryProductId]) {
    const product = await db.doc(`store_products/${productId}`).get();
    assert.equal(product.get('fashionStoreEnabled'), false);
    assert.equal(product.get('fashionStoreOrderMode'), 'enquiry');
  }
});

test('a Partner cannot change Admin-owned Fashion Store controls', async () => {
  const partnerDb = testEnv.authenticatedContext(partnerUid, {
    phone_number: '+15550000999',
  }).firestore();
  await assertFails(partnerDb
    .doc(`accounts/${accountId}/profiles/${profileId}`)
    .update({fashionStoreEnabled: false}));
});

test('enquiry-only products accept the existing customer enquiry order record', async () => {
  const customerDb = testEnv.authenticatedContext(customerUid).firestore();
  const enquiryRef = customerDb.collection('orders').doc(`${testRunId}-enquiry`);
  await enquiryRef.set({
    customerId: customerUid,
    dressType: 'Shop — Cotton suit',
    tailorName: '',
    status: 'pending',
    orderDate: firebase.firestore.FieldValue.serverTimestamp(),
    price: 0,
    paymentStatus: 'unpaid',
    advancePercent: 50,
    advanceAmount: 0,
    balanceAmount: 0,
    orderModuleType: 'marketplace',
    marketplaceCategoryId: 'ready_to_wear',
    marketplaceEnquiryProductId: enquiryProductId,
    marketplacePartnerAccountId: accountId,
    marketplacePartnerProfileId: profileId,
    marketplacePartnerName: 'NAQSH',
    notes: `Customer enquiry for Cotton suit (${enquiryProductId}) from NAQSH.`,
  });
  assert.equal((await enquiryRef.get()).get('price'), 0);
});

test('enquiry requests stop as soon as Admin disables the listing', async () => {
  await db.doc(`store_products/${enquiryProductId}`).update({
    fashionStoreEnabled: false,
  });
  const customerDb = testEnv.authenticatedContext(customerUid).firestore();
  await assertFails(customerDb.collection('orders').doc(`${testRunId}-hidden-enquiry`).set({
    customerId: customerUid,
    dressType: 'Shop — Cotton suit',
    tailorName: '',
    status: 'pending',
    orderDate: firebase.firestore.FieldValue.serverTimestamp(),
    price: 0,
    paymentStatus: 'unpaid',
    advancePercent: 50,
    advanceAmount: 0,
    balanceAmount: 0,
    orderModuleType: 'marketplace',
    marketplaceCategoryId: 'ready_to_wear',
    marketplaceEnquiryProductId: enquiryProductId,
  }));
});

test('direct product order creates the marketplace order and reserves stock atomically', async () => {
  await db.doc(`store_products/${directProductId}`).update({
    fashionStoreEnabled: true,
    fashionStoreOrderMode: 'direct_order',
  });
  await db.doc(`accounts/${accountId}/profiles/${profileId}`).update({
    fashionStoreEnabled: true,
    fashionStoreOrderMode: 'direct_order',
  });

  const customerDb = testEnv.authenticatedContext(customerUid).firestore();
  const productRef = customerDb.doc(`store_products/${directProductId}`);
  const orderRef = customerDb.collection('orders').doc(`${testRunId}-direct`);
  await customerDb.runTransaction(async (transaction) => {
    const product = (await transaction.get(productRef)).data();
    const quantity = 2;
    const unitPrice = product.discountPriceInr ?? product.priceInr;
    transaction.update(productRef, {
      stockQuantity: product.stockQuantity - quantity,
      lastMarketplaceOrderId: orderRef.id,
      updatedAt: firebase.firestore.FieldValue.serverTimestamp(),
    });
    transaction.set(orderRef, {
      customerId: customerUid,
      dressType: 'Fashion Store — Cotton suit',
      tailorName: 'NAQSH',
      status: 'pending',
      orderDate: firebase.firestore.FieldValue.serverTimestamp(),
      price: unitPrice * quantity,
      paymentStatus: 'unpaid',
      advancePercent: 0,
      advanceAmount: 0,
      balanceAmount: unitPrice * quantity,
      orderModuleType: 'marketplace',
      marketplaceCategoryId: product.categoryCode,
      marketplaceDirectOrder: true,
      marketplaceProductId: directProductId,
      marketplaceProductName: product.name,
      marketplacePartnerAccountId: product.partnerAccountId,
      marketplacePartnerProfileId: product.partnerProfileId,
      marketplacePartnerName: product.sellerName,
      marketplaceQuantity: quantity,
      marketplaceUnitPrice: unitPrice,
      marketplaceUnit: product.unit,
      marketplaceSize: 'M',
      marketplaceColor: 'Blue',
      marketplaceOrderStatus: 'pending_partner_confirmation',
    });
  });
  const savedOrder = await orderRef.get();
  assert.equal(savedOrder.get('price'), 900);
  assert.equal(savedOrder.get('marketplaceQuantity'), 2);
  assert.equal((await productRef.get()).get('stockQuantity'), 2);
});

test('direct-order checkout is rejected while the Admin leaves a product enquiry-only', async () => {
  const customerDb = testEnv.authenticatedContext(customerUid).firestore();
  const productRef = customerDb.doc(`store_products/${enquiryProductId}`);
  const orderRef = customerDb.collection('orders').doc(`${testRunId}-invalid-direct`);
  await assert.rejects(customerDb.runTransaction(async (transaction) => {
    const product = (await transaction.get(productRef)).data();
    const quantity = 1;
    transaction.update(productRef, {
      stockQuantity: product.stockQuantity - quantity,
      lastMarketplaceOrderId: orderRef.id,
      updatedAt: firebase.firestore.FieldValue.serverTimestamp(),
    });
    transaction.set(orderRef, {
      customerId: customerUid,
      status: 'pending',
      paymentStatus: 'unpaid',
      advanceAmount: 0,
      balanceAmount: product.priceInr,
      orderModuleType: 'marketplace',
      price: product.priceInr,
      marketplaceDirectOrder: true,
      marketplaceOrderStatus: 'pending_partner_confirmation',
      marketplaceProductId: enquiryProductId,
      marketplaceProductName: product.name,
      marketplacePartnerAccountId: product.partnerAccountId,
      marketplacePartnerProfileId: product.partnerProfileId,
      marketplacePartnerName: product.sellerName,
      marketplaceQuantity: quantity,
      marketplaceUnitPrice: product.priceInr,
      marketplaceUnit: product.unit,
      marketplaceCategoryId: product.categoryCode,
      marketplaceSize: 'S',
      marketplaceColor: 'Red',
    });
  }));
});
