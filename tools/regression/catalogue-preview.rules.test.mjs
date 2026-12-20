import {readFile} from 'node:fs/promises';
import {before, after, test} from 'node:test';
import {assertFails, assertSucceeds, initializeTestEnvironment} from '@firebase/rules-unit-testing';

let env;
before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-suisakhi-catalogue-preview',
    firestore: {rules: await readFile(new URL('../../firebase/firestore.rules', import.meta.url), 'utf8')},
  });
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async ctx => {
    const db = ctx.firestore();
    await Promise.all([
      db.doc('designs/paid-preview').set({migration: {checkoutBlocked: true}}),
      db.doc('designs/free-design').set({migration: {checkoutBlocked: false}}),
      db.doc('designs/normal-design').set({}),
    ]);
  });
});
after(async () => env?.cleanup());
const order = extra => ({
  customerId: 'customer', orderModuleType: 'coreTailoring',
  assignmentVersion: 'v1', assignmentStatus: 'searching',
  paymentStatus: 'unpaid', advancePercent: 50, advanceAmount: 0,
  status: 'pending', ...extra,
});
test('paid preview cannot be ordered even if the client claims it is free', async () => {
  const db = env.authenticatedContext('customer').firestore();
  await assertFails(db.doc('orders/blocked').set(order({
    designTemplateId: 'paid-preview', catalogueCommercialType: 'free', approvedDesignCharge: 0,
  })));
  await assertFails(db.doc('orders/blocked-snapshot').set(order({
    catalogueDesignSnapshot: {designId: 'paid-preview'},
  })));
});
test('free, ordinary and legacy orders remain available', async () => {
  const db = env.authenticatedContext('customer').firestore();
  for (const id of ['free-design', 'normal-design', 'legacy-template']) {
    await assertSucceeds(db.doc('orders/' + id).set(order({designTemplateId: id})));
  }
  await assertSucceeds(db.doc('orders/no-design').set(order({})));
});
test('legacy updates cannot attach a blocked design', async () => {
  await env.withSecurityRulesDisabled(async ctx => {
    await ctx.firestore().doc('orders/legacy').set({assignmentVersion: 'legacy'});
  });
  const db = env.authenticatedContext('customer').firestore();
  await assertFails(db.doc('orders/legacy').update({designTemplateId: 'paid-preview'}));
});
