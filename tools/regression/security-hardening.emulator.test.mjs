import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {before, after, beforeEach, test} from 'node:test';
import {initializeTestEnvironment, assertFails, assertSucceeds} from '@firebase/rules-unit-testing';
import firebase from 'firebase/compat/app';
import 'firebase/compat/firestore';

let env;
before(async () => {
  if (!process.env.FIRESTORE_EMULATOR_HOST) throw Error('Firestore emulator required');
  env = await initializeTestEnvironment({
    projectId: 'demo-suisakhi-hardening',
    firestore: {rules: await readFile(new URL('../../firebase/firestore.rules', import.meta.url), 'utf8')},
  });
});
after(async () => { await env?.cleanup(); });
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async context => {
    const db = context.firestore();
    await Promise.all([
      db.doc('config/admin').set({adminUids: ['admin']}),
      db.doc('accounts/account-a').set({accountId: 'account-a', mobileE164: '+919000000001'}),
      db.doc('accounts/account-b').set({accountId: 'account-b', mobileE164: '+919000000002'}),
      db.doc('mobile_accounts/m_919000000001').set({accountId: 'account-a', mobileE164: '+919000000001'}),
      db.doc('phoneRegistry/919000000001').set({uid: 'a', role: 'customer'}),
      db.doc('subscriptions/partner@example.test').set({active: true}),
      db.doc('orders/legacy').set({assignmentVersion: 'v0'}),
      db.doc('orders/current').set({assignmentVersion: 'v1'}),
    ]);
  });
});
const user = (uid, token = {}) => env.authenticatedContext(uid, token).firestore();
const phoneA = () => user('a', {phone_number: '+919000000001'});
const phoneB = () => user('b', {phone_number: '+919000000002'});

test('phone registry is accessible only to its verified phone owner', async () => {
  const anon = env.unauthenticatedContext().firestore();
  await assertFails(anon.doc('phoneRegistry/919000000001').get());
  await assertSucceeds(phoneA().doc('phoneRegistry/919000000001').get());
  await assertFails(phoneB().doc('phoneRegistry/919000000001').get());
  await assertFails(phoneB().doc('phoneRegistry/919000000001').set({uid:'b', role:'customer'}));
  await assertSucceeds(phoneA().doc('phoneRegistry/919000000001').set({uid:'a', role:'customer', name:'A'}));
});
test('mobile mappings cannot be read or redirected across phones', async () => {
  const path = 'mobile_accounts/m_919000000001';
  await assertSucceeds(phoneA().doc(path).get());
  await assertFails(phoneB().doc(path).get());
  await assertFails(phoneB().doc(path).set({accountId:'account-b', mobileE164:'+919000000002'}));
  await assertFails(phoneB().doc('mobile_accounts/m_919000000002').set({accountId:'account-a', mobileE164:'+919000000002'}));
  await assertSucceeds(phoneB().doc('mobile_accounts/m_919000000002').set({accountId:'account-b', mobileE164:'+919000000002'}));
  await assertFails(phoneA().doc('accounts/account-a').update({mobileE164:'+919000000002'}));
});
test('legacy orders cannot be deleted by ordinary users and current orders remain protected', async () => {
  await assertFails(phoneA().doc('orders/legacy').delete());
  await assertSucceeds(user('admin').doc('orders/legacy').delete());
  await assertFails(user('admin').doc('orders/current').delete());
});
test('subscription reads require verified owner or admin; writes require admin', async () => {
  const path='subscriptions/partner@example.test';
  const partner=user('partner', {email:'partner@example.test', email_verified:true});
  await assertSucceeds(partner.doc(path).get());
  await assertFails(user('other', {email:'other@example.test', email_verified:true}).doc(path).get());
  await assertFails(user('unverified', {email:'partner@example.test', email_verified:false}).doc(path).get());
  await assertFails(partner.doc(path).update({active:true}));
  await assertSucceeds(user('admin').doc(path).update({active:false}));
});

test('customers can open an absent care cart and restore their own saved draft', async () => {
  await env.withSecurityRulesDisabled(async context => {
    await context.firestore().doc('accounts/account-a/profiles/customer').set({
      role: 'customer', status: 'active',
    });
  });
  const path = 'accounts/account-a/profiles/customer/garment_care_cart_drafts/current';
  const draft = phoneA().doc(path);
  assert.equal((await assertSucceeds(draft.get())).exists, false);
  await assertSucceeds(draft.set({
    customerUid: 'a', accountId: 'account-a', profileId: 'customer',
    schemaVersion: 1, checkoutRequestId: '1234567890123456',
    items: [], pickupAddressId: null, pickupSlotsByGroup: {}, pickupDatesByGroup: {},
    updatedAt: firebase.firestore.FieldValue.serverTimestamp(),
  }));
  assert.equal((await assertSucceeds(draft.get())).exists, true);
  await assertFails(phoneB().doc(path).get());
  await assertFails(phoneB().doc(path).delete());
});
