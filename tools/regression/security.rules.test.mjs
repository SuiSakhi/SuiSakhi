import {readFile} from 'node:fs/promises';
import {after, before, beforeEach, test} from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';

const projectId = 'demo-suisakhi-rules';
const orderId = 'order-core-1';
const otherOrderId = 'order-quickcare-1';
const offeredOrderId = 'order-offered-1';

let testEnv;

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId,
    firestore: {
      rules: await readFile(new URL('../../firebase/firestore.rules', import.meta.url), 'utf8'),
    },
    storage: {
      rules: await readFile(new URL('../../firebase/storage.rules', import.meta.url), 'utf8'),
    },
  });
});

after(async () => {
  await testEnv?.cleanup();
});

beforeEach(async () => {
  await testEnv.clearFirestore();
  await testEnv.clearStorage();
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await Promise.all([
      db.doc('users/tailor-uid').set({accountId: 'acct-tailor', activeProfileId: 'tailor-profile'}),
      db.doc('users/measurement-uid').set({accountId: 'acct-measurement', activeProfileId: 'measurement-profile'}),
      db.doc('users/delivery-uid').set({accountId: 'acct-delivery', activeProfileId: 'delivery-profile'}),
      db.doc('users/other-uid').set({accountId: 'acct-other', activeProfileId: 'other-profile'}),
      db.doc('accounts/acct-tailor').set({mobileE164: '+15550000101'}),
      db.doc('accounts/acct-measurement').set({mobileE164: '+15550000102'}),
      db.doc('accounts/acct-delivery').set({mobileE164: '+15550000103'}),
      db.doc('accounts/acct-other').set({mobileE164: '+15550000104'}),
      db.doc('config/admin').set({adminUids: ['admin-uid']}),
      db.doc('config/support').set({supportUids: ['support-uid']}),
      db.doc(`orders/${orderId}`).set({
        customerId: 'customer-uid',
        orderModuleType: 'coreTailoring',
        assignmentVersion: 'v1',
        assignmentStatus: 'finalized',
        assignedTailorAccountId: 'acct-tailor',
        assignedTailorProfileId: 'tailor-profile',
        measurementPartnerAccountId: 'acct-measurement',
        measurementPartnerProfileId: 'measurement-profile',
        measurementStatus: 'appointment_scheduled',
        inboundPickupPartnerAccountId: 'acct-measurement',
        inboundPickupPartnerProfileId: 'delivery-profile',
        inboundPickupPartnerType: 'deliveryPartner',
        inboundPickupStatus: 'assigned',
        deliveryPartnerAccountId: 'acct-delivery',
      }),
      db.doc(`orders/${otherOrderId}`).set({
        customerUid: 'customer-uid',
        orderModuleType: 'quickCare',
        assignedPartnerAccountId: 'acct-delivery',
        assignedPartnerProfileId: 'delivery-profile',
      }),
      db.doc(`orders/${offeredOrderId}`).set({
        customerId: 'customer-uid',
        orderModuleType: 'coreTailoring',
        assignmentVersion: 'v1',
        assignmentStatus: 'offered',
      }),
      db.doc(`order_assignment_state/${offeredOrderId}`).set({
        orderId: offeredOrderId,
        customerUid: 'customer-uid',
        status: 'offered',
        activeCandidate: {accountId: 'acct-tailor', profileId: 'tailor-profile'},
      }),
      db.doc(`order_note_access/${orderId}/actors/tailor-uid`).set({
        customerUid: 'customer-uid',
        paths: [`order_instruction_media/customer-uid/orders/${orderId}/voice.m4a`,
          `order_instruction_media/customer-uid/orders/${orderId}/video.mp4`],
        expiresAt: new Date(Date.now() + 60000),
      }),
      db.doc(`order_note_access/${offeredOrderId}/actors/tailor-uid`).set({
        customerUid: 'customer-uid',
        paths: [`order_instruction_media/customer-uid/orders/${offeredOrderId}/voice.m4a`,
          `order_instruction_media/customer-uid/orders/${offeredOrderId}/video.mp4`],
        expiresAt: new Date(Date.now() + 60000),
      }),
      ...[orderId, offeredOrderId].flatMap((id) => ['admin-uid', 'support-uid'].map((uid) =>
        db.doc(`order_note_access/${id}/actors/${uid}`).set({
          customerUid: 'customer-uid',
          paths: [`order_instruction_media/customer-uid/orders/${id}/voice.m4a`,
            `order_instruction_media/customer-uid/orders/${id}/video.mp4`],
          expiresAt: new Date(Date.now() + 60000),
        }))),
      db.doc('garment_care_service_jobs/care-job').set({
        assignedPartnerAccountId: 'acct-care', assignedPartnerProfileId: 'care-profile',
        status: 'assigned',
        careAudioStoragePath: 'order_instruction_media/customer-uid/drafts/care_123/audio_123.m4a',
      }),
      db.doc('care_note_access/customer-uid/recordings/care_123/actors/care-uid').set({
        jobId: 'care-job', accountId: 'acct-care', profileId: 'care-profile',
        staff: false, expiresAt: new Date(Date.now() + 60000),
      }),
      db.doc(`order_instruction_media_access/${orderId}`).set({
        orderId,
        customerUid: 'customer-uid',
        tailorUid: 'tailor-uid',
        fabricTailorAccountId: 'acct-tailor',
        fabricTailorAccessUntil: null,
        adminUids: ['admin-uid'],
        supportUids: ['support-uid'],
        supportPhones: [],
      }),
      db.doc(`order_instruction_media_access/${offeredOrderId}`).set({
        orderId: offeredOrderId,
        customerUid: 'customer-uid',
        tailorUid: 'tailor-uid',
        fabricTailorAccountId: 'acct-tailor',
        fabricTailorAccessUntil: new Date(Date.now() + 600000),
        adminUids: ['admin-uid'],
        supportUids: ['support-uid'],
        supportPhones: [],
      }),
    ]);
    const storage = context.storage();
    await Promise.all([
      storage.ref(`order_pickup_photos/${orderId}/measurement-uid/pickup.jpg`)
        .put(Buffer.from('pickup-evidence'), {contentType: 'image/jpeg'}),
      storage.ref(`order_pickup_photos/${otherOrderId}/delivery-uid/evidence.jpg`)
        .put(Buffer.from('quickcare-evidence'), {contentType: 'image/jpeg'}),
      storage.ref(`customer_fabrics/customer-uid/orders/${offeredOrderId}/design/front.jpg`)
        .put(Buffer.from('design-reference'), {contentType: 'image/jpeg'}),
      storage.ref('order_instruction_media/customer-uid/drafts/care_123/audio_123.m4a')
        .put(Buffer.from('care-voice'), {
          contentType: 'audio/mp4', customMetadata: {customerUid: 'customer-uid'},
        }),
      storage.ref(`order_instruction_media/customer-uid/orders/${orderId}/voice.m4a`)
        .put(Buffer.from('voice-note'), {
          contentType: 'audio/mp4',
          customMetadata: {customerUid: 'customer-uid', orderId},
        }),
      storage.ref(`order_instruction_media/customer-uid/orders/${orderId}/video.mp4`)
        .put(Buffer.from('video-note'), {
          contentType: 'video/mp4',
          customMetadata: {customerUid: 'customer-uid', orderId},
        }),
      storage.ref(`order_instruction_media/customer-uid/orders/${offeredOrderId}/voice.m4a`)
        .put(Buffer.from('offered-voice-note'), {
          contentType: 'audio/mp4',
          customMetadata: {customerUid: 'customer-uid', orderId: offeredOrderId},
        }),
      storage.ref(`order_instruction_media/customer-uid/orders/${offeredOrderId}/video.mp4`)
        .put(Buffer.from('offered-video-note'), {
          contentType: 'video/mp4',
          customMetadata: {customerUid: 'customer-uid', orderId: offeredOrderId},
        }),
    ]);
  });
});

function user(uid, phone) {
  return testEnv.authenticatedContext(uid, phone ? {phone_number: phone} : {});
}

function getStorageUrl(uid, path, phone) {
  return user(uid, phone).storage().ref(path).getDownloadURL();
}

test('signed-in customers can save their own profile and load role configuration', async () => {
  const customerDb = user('profile-owner-uid').firestore();
  const strangerDb = user('profile-stranger-uid').firestore();

  await assertSucceeds(customerDb.doc('users/profile-owner-uid').set({
    name: 'UAT Customer',
    role: 'customer',
  }));
  await assertSucceeds(customerDb.doc('users/profile-owner-uid').get());
  await assertSucceeds(customerDb.doc('config/admin').get());
  await assertFails(strangerDb.doc('users/profile-owner-uid').get());
  await assertFails(strangerDb.doc('users/profile-owner-uid').set({
    role: 'owner',
  }));
});

test('Firestore order reads are scoped to the customer, assigned partner, current offer, and operations staff', async () => {
  const owner = user('customer-uid').firestore();
  const stranger = user('stranger-uid').firestore();
  const tailor = user('tailor-uid').firestore();
  const measurement = user('measurement-uid').firestore();
  const delivery = user('delivery-uid').firestore();
  const offeredTailor = user('tailor-uid').firestore();
  const admin = user('admin-uid').firestore();
  const support = user('support-uid').firestore();

  await assertSucceeds(owner.doc(`orders/${orderId}`).get());
  await assertFails(stranger.doc(`orders/${orderId}`).get());
  await assertSucceeds(tailor.doc(`orders/${orderId}`).get());
  await assertSucceeds(measurement.doc(`orders/${orderId}`).get());
  await assertSucceeds(delivery.doc(`orders/${otherOrderId}`).get());
  await assertSucceeds(offeredTailor.doc(`orders/${offeredOrderId}`).get());
  await assertSucceeds(admin.doc(`orders/${orderId}`).get());
  await assertSucceeds(support.doc(`orders/${orderId}`).get());
  await assertFails(user('other-uid').firestore().doc(`orders/${orderId}`).get());
});

test('order event history follows the parent order access boundary', async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context.firestore().doc(`orders/${orderId}/events/event-1`).set({type: 'seed'});
  });
  await assertSucceeds(user('customer-uid').firestore().doc(`orders/${orderId}/events/event-1`).get());
  await assertFails(user('stranger-uid').firestore().doc(`orders/${orderId}/events/event-1`).get());
});

test('order instruction media access projections remain server-only', async () => {
  await assertFails(user('tailor-uid').firestore()
    .doc(`order_instruction_media_access/${orderId}`).get());
  await assertFails(user('admin-uid').firestore()
    .doc(`order_instruction_media_access/${orderId}`).set({tailorUid: 'stranger-uid'}));
});

test('common customer, Tailor, and Delivery order queries remain usable with scoped rules', async () => {
  const ownerDb = user('customer-uid').firestore();
  const tailorDb = user('tailor-uid').firestore();
  const deliveryDb = user('delivery-uid').firestore();
  const adminDb = user('admin-uid').firestore();

  await assertSucceeds(ownerDb.collection('orders').where('customerId', '==', 'customer-uid').get());
  await assertFails(ownerDb.collection('orders').get());
  await assertSucceeds(tailorDb.collection('orders')
    .where('assignedTailorAccountId', '==', 'acct-tailor')
    .where('assignedTailorProfileId', '==', 'tailor-profile').get());
  await assertSucceeds(deliveryDb.collection('orders')
    .where('assignedPartnerAccountId', '==', 'acct-delivery')
    .where('assignedPartnerProfileId', '==', 'delivery-profile').get());
  const sharedPartnerDb = user('measurement-uid', '+15550000102').firestore();
  const sharedPickup = await assertSucceeds(sharedPartnerDb.collection('orders')
    .where('inboundPickupPartnerAccountId', '==', 'acct-measurement')
    .where('inboundPickupStatus', '==', 'assigned').get());
  if (!sharedPickup.docs.some((doc) => doc.id === orderId)) {
    throw new Error('The shared inbound pickup was not returned to the partner account.');
  }
  await assertSucceeds(adminDb.collection('orders').get());
});

test('order pickup photos are private to the order owner, assigned participants, Admin, and Helpdesk', async () => {
  const path = `order_pickup_photos/${orderId}/measurement-uid/pickup.jpg`;
  await assertSucceeds(getStorageUrl('customer-uid', path));
  await assertSucceeds(getStorageUrl('measurement-uid', path, '+15550000102'));
  await assertSucceeds(getStorageUrl('tailor-uid', path, '+15550000101'));
  await assertSucceeds(getStorageUrl('delivery-uid', path, '+15550000103'));
  await assertSucceeds(getStorageUrl('admin-uid', path));
  await assertSucceeds(getStorageUrl('support-uid', path));
  await assertFails(getStorageUrl('stranger-uid', path));
});

test('unrelated customers and partners cannot read another category order photo', async () => {
  const path = `order_pickup_photos/${otherOrderId}/delivery-uid/evidence.jpg`;
  await assertSucceeds(getStorageUrl('customer-uid', path));
  await assertSucceeds(getStorageUrl('delivery-uid', path, '+15550000103'));
  await assertFails(getStorageUrl('stranger-uid', path));
});

test('the current offered Tailor can read customer-selected order design media', async () => {
  const path = `customer_fabrics/customer-uid/orders/${offeredOrderId}/design/front.jpg`;
  await assertSucceeds(getStorageUrl('customer-uid', path));
  await assertSucceeds(getStorageUrl('tailor-uid', path, '+15550000101'));
  await assertSucceeds(getStorageUrl('admin-uid', path));
  await assertSucceeds(getStorageUrl('support-uid', path));
  await assertFails(getStorageUrl('tailor-uid', path, '+15550000104'));
  await assertFails(getStorageUrl('other-uid', path, '+15550000104'));
});

test('expired and revoked offers cannot read customer fabric', async () => {
  const path = `customer_fabrics/customer-uid/orders/${offeredOrderId}/design/front.jpg`;
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context.firestore().doc(`order_instruction_media_access/${offeredOrderId}`)
      .update({fabricTailorAccessUntil: new Date(Date.now() - 60000)});
  });
  await assertFails(getStorageUrl('tailor-uid', path, '+15550000101'));
  await assertSucceeds(getStorageUrl('customer-uid', path));
});

test('order instruction recordings are readable by the owner, assigned or offered Tailor, Admin, and Helpdesk', async () => {
  const assignedPath = `order_instruction_media/customer-uid/orders/${orderId}/voice.m4a`;
  const assignedVideoPath = `order_instruction_media/customer-uid/orders/${orderId}/video.mp4`;
  const offeredPath = `order_instruction_media/customer-uid/orders/${offeredOrderId}/voice.m4a`;
  const offeredVideoPath = `order_instruction_media/customer-uid/orders/${offeredOrderId}/video.mp4`;
  await assertSucceeds(getStorageUrl('customer-uid', assignedPath));
  await assertSucceeds(getStorageUrl('tailor-uid', assignedPath, '+15550000101'));
  await assertSucceeds(getStorageUrl('tailor-uid', assignedVideoPath, '+15550000101'));
  await assertSucceeds(getStorageUrl('tailor-uid', offeredPath, '+15550000101'));
  await assertSucceeds(getStorageUrl('tailor-uid', offeredVideoPath, '+15550000101'));
  await assertSucceeds(getStorageUrl('admin-uid', assignedPath));
  await assertSucceeds(getStorageUrl('support-uid', assignedPath));
  await assertFails(getStorageUrl('other-uid', assignedPath));
});

test('care voice playback requires a current grant for the assigned job', async () => {
  const path = 'order_instruction_media/customer-uid/drafts/care_123/audio_123.m4a';
  await assertSucceeds(getStorageUrl('customer-uid', path));
  await assertSucceeds(getStorageUrl('care-uid', path));
  await assertFails(getStorageUrl('stranger-uid', path));
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context.firestore().doc('garment_care_service_jobs/care-job')
      .update({assignedPartnerAccountId: 'different-account'});
  });
  await assertFails(getStorageUrl('care-uid', path));
});

test('clients cannot create or extend playback grants', async () => {
  await assertFails(user('stranger-uid').firestore()
    .doc(`order_note_access/${orderId}/actors/stranger-uid`).set({
      customerUid: 'customer-uid', paths: ['private'], expiresAt: new Date(Date.now() + 60000),
    }));
  await assertFails(user('care-uid').firestore()
    .doc('care_note_access/customer-uid/recordings/care_123/actors/care-uid')
    .update({expiresAt: new Date(Date.now() + 600000)}));
});

test('expired order playback grants cannot be used', async () => {
  const path = `order_instruction_media/customer-uid/orders/${orderId}/voice.m4a`;
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await context.firestore().doc(`order_note_access/${orderId}/actors/tailor-uid`)
      .update({expiresAt: new Date(Date.now() - 60000)});
  });
  await assertFails(getStorageUrl('tailor-uid', path));
});

test('only an assigned partner may upload order pickup evidence', async () => {
  const path = `order_pickup_photos/${orderId}/measurement-uid/new.jpg`;
  await assertSucceeds(user('measurement-uid', '+15550000102').storage().ref(path)
    .put(Buffer.from('new-evidence'), {contentType: 'image/jpeg'}));
  await assertFails(user('stranger-uid').storage()
    .ref(`order_pickup_photos/${orderId}/stranger-uid/new.jpg`)
    .put(Buffer.from('unauthorized'), {contentType: 'image/jpeg'}));
});

test('delivery workspace queries only assigned orders', async () => {
  const delivery = user('delivery-uid').firestore();
  await assertSucceeds(delivery.collection('orders').where('deliveryPartnerAccountId', '==', 'acct-delivery').get());
  await assertSucceeds(delivery.collection('orders').where('outboundHandoverPartnerAccountId', '==', 'acct-delivery').get());
  await assertSucceeds(delivery.collection('orders').where('inboundPickupPartnerAccountId', '==', 'acct-delivery').get());
  await assertSucceeds(delivery.collection('orders').where('deliveryPartnerId', '==', 'delivery-uid').get());
  await assertFails(delivery.collection('orders').where('status', '==', 'readyForPickup').get());
  await assertFails(delivery.collection('orders').where('deliveryPartnerAccountId', '==', 'acct-other').get());
});

test('a customer can save two private fabric comparisons and their previews', async () => {
  const customer = user('comparison-customer');
  const stranger = user('comparison-stranger');
  const db = customer.firestore();
  const storage = customer.storage();
  for (const id of ['comparison-one', 'comparison-two']) {
    const root = `customer_fabrics/comparison-customer/wishlists/${id}/asset`;
    const photo = `${root}/fabric_photo.jpg`;
    const preview = `${root}/selected_preview_front.jpg`;
    for (const path of [photo, preview]) {
      await assertSucceeds(storage.ref(path).put(Buffer.from('image'), {contentType: 'image/jpeg'}));
      await assertSucceeds(storage.ref(path).getDownloadURL());
      await assertFails(stranger.storage().ref(path).getDownloadURL());
      await assertFails(stranger.storage().ref(path).put(Buffer.from('image'), {contentType: 'image/jpeg'}));
    }
    await assertSucceeds(db.doc(`customer_wishlists/comparison-customer/items/${id}`).set({
      designId: 'design', catalogueVersionId: 'version',
      fabricPhotoStoragePath: photo, fabricPreviewStoragePath: preview,
      fabricMetadata: {designId: 'design', catalogueVersionId: 'version',
        viewType: 'front', previews: [{storagePath: preview, viewType: 'front'}]},
      savedAt: new Date(),
    }));
  }
  const saved = await db.collection('customer_wishlists/comparison-customer/items').get();
  if (saved.size !== 2) throw new Error('Both comparisons must be saved separately.');
});


test('handwritten measurement notes are private and only the assigned partner can upload', async () => {
  const path = `measurement_note_photos/${orderId}/measurement-uid/note.jpg`;
  const storage = user('measurement-uid', '+15550000102').storage();
  await assertSucceeds(storage.ref(path).put(Buffer.from('note'), {contentType: 'image/jpeg'}));
  await assertSucceeds(user('tailor-uid', '+15550000101').storage().ref(path).getDownloadURL());
  await assertSucceeds(user('admin-uid').storage().ref(path).getDownloadURL());
  await assertFails(user('other-uid', '+15550000104').storage().ref(path).getDownloadURL());
  await assertFails(user('other-uid', '+15550000104').storage()
    .ref(`measurement_note_photos/${orderId}/other-uid/note.jpg`)
    .put(Buffer.from('note'), {contentType: 'image/jpeg'}));
  await assertFails(storage.ref(`measurement_note_photos/${orderId}/measurement-uid/file.txt`)
    .put(Buffer.from('text'), {contentType: 'text/plain'}));
  await assertFails(storage.ref(path).put(Buffer.from('replacement'), {contentType: 'image/jpeg'}));
});

test('authorized operations staff can watch recent order updates', async () => {
  await testEnv.withSecurityRulesDisabled(async context => {
    await context.firestore().doc(`orders/${orderId}`).update({updatedAt: new Date()});
  });
  const latest = db => db.collection('orders').orderBy('updatedAt', 'desc').limit(1).get();
  const result = await assertSucceeds(latest(user('admin-uid').firestore()));
  if (result.empty) throw new Error('Expected the latest updated order.');
  await assertSucceeds(latest(user('support-uid').firestore()));
  await assertFails(latest(user('other-uid', '+15550000104').firestore()));
});
