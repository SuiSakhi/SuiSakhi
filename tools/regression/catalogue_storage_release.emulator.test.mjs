import {readFile} from 'node:fs/promises';
import {test,before,after} from 'node:test';
import {initializeTestEnvironment,assertSucceeds,assertFails} from '@firebase/rules-unit-testing';
let env;
const path='catalogue_designs/d1/versions/v1/views/front/original/source.png';
const candidate='catalogue_designs/d1/versions/v1/generated_candidates/c.png';
const bytes=new Uint8Array([137,80,78,71]);
before(async()=>{
 env=await initializeTestEnvironment({projectId:'demo-suisakhi-rules',firestore:{rules:await readFile(new URL('../../firebase/firestore.rules', import.meta.url),'utf8')},storage:{rules:await readFile(new URL('../../firebase/storage.rules', import.meta.url),'utf8')}});
 await env.withSecurityRulesDisabled(async c=>{
  await c.firestore().doc('config/admin').set({adminUids:['admin']});
  await c.firestore().doc('designs/d1').set({ownerType:'designer',submittedByUid:'owner',lifecycleStatus:'draft',publicationStatus:'draft'});
  await c.storage().ref(candidate).put(bytes,{contentType:'image/png'});
 });
});
after(async()=>env?.cleanup());
test('owner may create immutable source',async()=>{
 const ref=env.authenticatedContext('owner').storage().ref(path);
 await assertSucceeds(ref.put(bytes,{contentType:'image/png'}));
 await assertFails(ref.put(bytes,{contentType:'image/png'}));
});
test('other users cannot upload or read private sources',async()=>{
 const ref=env.authenticatedContext('other').storage().ref(path);
 await assertFails(ref.getMetadata());
 await assertFails(ref.put(bytes,{contentType:'image/png'}));
});
test('candidate remains private to owner and admin',async()=>{
 await assertSucceeds(env.authenticatedContext('owner').storage().ref(candidate).getMetadata());
 await assertSucceeds(env.authenticatedContext('admin').storage().ref(candidate).getMetadata());
 await assertFails(env.authenticatedContext('other').storage().ref(candidate).getMetadata());
 await assertFails(env.unauthenticatedContext().storage().ref(candidate).getMetadata());
});
test('published design is readable by signed-in users',async()=>{
 await env.withSecurityRulesDisabled(c=>c.firestore().doc('designs/d1').update({lifecycleStatus:'approved',publicationStatus:'published'}));
 await assertSucceeds(env.authenticatedContext('other').storage().ref(path).getMetadata());
 await assertFails(env.unauthenticatedContext().storage().ref(path).getMetadata());
});
