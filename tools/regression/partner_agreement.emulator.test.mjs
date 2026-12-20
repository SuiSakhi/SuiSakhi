import {readFile} from 'node:fs/promises';
import {after, before, test} from 'node:test';
import {assertFails, assertSucceeds, initializeTestEnvironment} from '@firebase/rules-unit-testing';
import firebase from 'firebase/compat/app';
import 'firebase/compat/firestore';

let env;
const phone = '+15550000101';
const consentText = 'I have reviewed and affirmatively accept each Partner agreement listed for my application. I confirm that I am the Partner or have authority to accept on behalf of the named legal entity.';
const stamp = () => firebase.firestore.FieldValue.serverTimestamp();
const packs = ['partner_master', 'partner_safety', 'individual_undertaking'];

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-suisakhi-rules',
    firestore: {rules: await readFile(new URL('../../firebase/firestore.rules', import.meta.url), 'utf8')},
  });
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async context => {
    const db = context.firestore();
    await Promise.all([
      db.doc('accounts/account').set({mobileE164: phone}),
      db.doc('accounts/account/profiles/customer').set({role: 'customer', status: 'active'}),
      db.doc('config/payouts').set({partnerJoiningSecurityDeposit: 0}),
      ...packs.map(id => db.doc('template_security/' + id).set({
        sourcePackId: id, title: id, body: 'Approved text for ' + id,
        isPublished: true, legalReviewComplete: true, audiences: ['partner'], partnerCategories: [],
      })),
      ...['tailor', 'measurementPartner'].map(partnerType =>
        db.doc('partner_applications/' + partnerType).set({
          applicationId: partnerType, createdByUid: 'owner', accountId: 'account',
          customerProfileId: 'customer', partnerType, status: 'draft',
          reviewedAt: null, reviewedByUid: null, reviewNotes: null,
          rejectionReason: null, approvedPartnerProfileId: null,
        })),
    ]);
  });
});
after(async () => { await env?.cleanup(); });

function submission(partnerType, ids) {
  return {
    status: 'submitted', submittedAt: stamp(), updatedAt: stamp(),
    reviewedAt: null, reviewedByUid: null, reviewNotes: null, rejectionReason: null,
    legalAcceptance: {
      schemaVersion: 1, applicationId: partnerType, accountId: 'account',
      customerProfileId: 'customer', partnerType, acceptedByUid: 'owner',
      verifiedLoginPhone: phone, partnerLegalName: 'Business', signatoryName: 'Owner',
      signatoryCapacity: 'Owner / authorised signatory', consentText,
      acceptedDocumentIds: ids,
      documents: ids.map(id => ({
        templateId: id, sourcePackId: id, title: id, category: 'Partner Terms',
        version: id, bodySnapshot: 'Approved text for ' + id, accepted: true,
      })),
      joiningSecurityDeposit: {amount: 0, currency: 'INR', accepted: true,
        termsText: 'No Partner joining security deposit is currently charged.',
        collectionStatus: 'notRequired'},
      acceptedAt: stamp(),
    },
  };
}
function dbFor(uid, number) {
  return env.authenticatedContext(uid, {phone_number: number}).firestore();
}
test('owner can submit a tailor agreement with the current client payload', async () => {
  await assertSucceeds(dbFor('owner', phone).doc('partner_applications/tailor').update(submission('tailor', packs.slice(0, 1))));
});
test('owner can submit all three applicable safety agreements', async () => {
  await assertSucceeds(dbFor('owner', phone).doc('partner_applications/measurementPartner').update(submission('measurementPartner', packs)));
});
async function seedApplication(id, status = 'draft') {
  await env.withSecurityRulesDisabled(async context => {
    await context.firestore().doc('partner_applications/' + id).set({
      applicationId: id, createdByUid: 'owner', accountId: 'account',
      customerProfileId: 'customer', partnerType: 'tailor', status,
      reviewedAt: null, reviewedByUid: null, reviewNotes: null,
      rejectionReason: null, approvedPartnerProfileId: null,
    });
  });
}
function payloadFor(id) {
  const payload = submission('tailor', packs.slice(0, 1));
  payload.legalAcceptance.applicationId = id;
  return payload;
}
test('owner can resubmit a changes-requested application', async () => {
  await seedApplication('resubmit', 'changesRequested');
  await assertSucceeds(dbFor('owner', phone).doc('partner_applications/resubmit').update(payloadFor('resubmit')));
});
test('submission rejects wrong owner, phone, altered text, missing consent, and protected changes', async () => {
  for (const id of ['wrong-owner', 'wrong-phone', 'altered', 'missing', 'protected']) {
    await seedApplication(id);
  }
  await assertFails(dbFor('other', phone).doc('partner_applications/wrong-owner').update(payloadFor('wrong-owner')));
  await assertFails(dbFor('owner', '+15550000999').doc('partner_applications/wrong-phone').update(payloadFor('wrong-phone')));
  const altered = payloadFor('altered');
  altered.legalAcceptance.documents[0].bodySnapshot = 'Unapproved wording';
  await assertFails(dbFor('owner', phone).doc('partner_applications/altered').update(altered));
  const missing = payloadFor('missing');
  missing.legalAcceptance.documents = [];
  await assertFails(dbFor('owner', phone).doc('partner_applications/missing').update(missing));
  const protectedChange = payloadFor('protected');
  protectedChange.approvedPartnerProfileId = 'unauthorized-profile';
  await assertFails(dbFor('owner', phone).doc('partner_applications/protected').update(protectedChange));
});
