import {readFile} from 'node:fs/promises';
import {after, before, beforeEach, test} from 'node:test';
import {assertFails, assertSucceeds, initializeTestEnvironment} from '@firebase/rules-unit-testing';

if (!/^(127\.0\.0\.1|localhost|\[::1\]):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST || '')) {
  throw new Error('Run against the local Firestore emulator only.');
}
let env;
const dbFor = (uid, claims = {}) => env.authenticatedContext(uid, claims).firestore();
const published = (id, type) => ({
  designId: id, ownerType: 'designer', submittedByUid: 'designer-uid',
  lifecycleStatus: 'approved', publicationStatus: 'published',
  commercial: {commercialType: type}, activeVersionId: 'v1',
});
before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-suisakhi-rules',
    firestore: {rules: await readFile(new URL('../../firebase/firestore.rules', import.meta.url), 'utf8')},
  });
});
after(async () => { await env?.cleanup(); });
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async context => {
    const db = context.firestore();
    await Promise.all([
      db.doc('config/admin').set({adminUids: ['admin-uid']}),
      db.doc('designs/free').set(published('free', 'free')),
      db.doc('designs/paid').set(published('paid', 'paid')),
      db.doc('designs/draft').set({...published('draft', 'free'), lifecycleStatus: 'draft', publicationStatus: 'unpublished'}),
      ...['free', 'paid', 'draft'].flatMap(id => [
        db.doc('designs/' + id + '/versions/v1').set({designId: id, versionId: 'v1'}),
        db.doc('designs/' + id + '/versions/v1/views/front').set({viewId: 'front'}),
      ]),
    ]);
  });
});
test('configured admin can inspect drafts and manage catalogue', async () => {
  const db = dbFor('admin-uid');
  await assertSucceeds(db.doc('designs/draft').get());
  await assertSucceeds(db.doc('designs/draft').update({title: 'Reviewed'}));
  await assertSucceeds(db.doc('config/admin').update({adminUids: ['admin-uid']}));
});
test('phone claim alone grants no admin privileges', async () => {
  const db = dbFor('ordinary-uid', {phone_number: '+919000000001'});
  await assertFails(db.doc('config/admin').update({adminUids: ['ordinary-uid']}));
  await assertFails(db.doc('designs/draft').get());
  await assertFails(db.doc('designs/free').update({publicationStatus: 'unpublished'}));
});
test('customer catalogue query includes published free and paid designs', async () => {
  const db = dbFor('customer-uid');
  const query = db.collection('designs')
    .where('lifecycleStatus', '==', 'approved')
    .where('publicationStatus', '==', 'published')
    .where('commercial.commercialType', 'in', ['free', 'paid', 'premium']);
  const result = await assertSucceeds(query.get());
  if (result.size !== 2) throw new Error('Expected exactly two published designs');
  for (const id of ['free', 'paid']) {
    await assertSucceeds(db.doc('designs/' + id + '/versions/v1').get());
    await assertSucceeds(db.doc('designs/' + id + '/versions/v1/views/front').get());
  }
  await assertFails(db.doc('designs/draft/versions/v1/views/front').get());
});
test('designer can read own draft while other customers and signed-out users cannot', async () => {
  await assertSucceeds(dbFor('designer-uid').doc('designs/draft').get());
  const anonymous = env.unauthenticatedContext().firestore();
  await assertFails(anonymous.doc('designs/free').get());
  await assertFails(dbFor('customer-uid').doc('designs/draft').get());
});
