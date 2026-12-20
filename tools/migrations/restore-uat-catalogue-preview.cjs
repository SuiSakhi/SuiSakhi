// UAT-only restoration of approved source designs for customer preview.
// Run without flags for preflight. --approved-uat-preview publishes the records.
// No source identities or legal acceptances are recreated in UAT.
const {execFileSync} = require('node:child_process');
const {createHash, randomUUID} = require('node:crypto');
const {createRequire} = require('node:module');
const path = require('node:path');
const fs = require('node:fs');
const sharp = createRequire(path.resolve(__dirname, '../../firebase/functions/package.json'))('sharp');
const project = 'suisakhi-uat';
const bucket = project + '.firebasestorage.app';
const root = 'https://firestore.googleapis.com/v1/projects/' + project + '/databases/(default)/documents';
const objects = 'https://storage.googleapis.com/storage/v1/b/' + bucket + '/o/';
const token = execFileSync('gcloud', ['auth','print-access-token'], {encoding:'utf8'}).trim();
const headers = {Authorization:'Bearer ' + token, 'x-goog-user-project':project};
const apply = process.argv.includes('--approved-uat-preview');
const hash = s => createHash('sha256').update(s).digest('hex');
const legacy = (kind, value) => 'legacy-dev-' + hash('suisakhitest/' + kind + '/' + value);
const pick = (obj, keys) => Object.fromEntries(keys.filter(k => obj[k] !== undefined).map(k => [k,obj[k]]));
async function api(url, options = {}) {
  const {binary, ...request} = options;
  const response = await fetch(url, {...request, headers:{...headers, ...(request.headers || {})}});
  if (!response.ok) { const e = new Error('Google API ' + response.status + ' at ' + new URL(url).hostname); e.status=response.status; throw e; }
  return binary ? Buffer.from(await response.arrayBuffer()) : response.json();
}
async function maybe(url) { try { return await api(url); } catch(e) { if(e.status===404)return null; throw e; } }
function decode(v) {
  if(!v || 'nullValue' in v)return null;
  if('stringValue' in v)return v.stringValue;
  if('booleanValue' in v)return v.booleanValue;
  if('integerValue' in v)return Number(v.integerValue);
  if('doubleValue' in v)return v.doubleValue;
  if('timestampValue' in v)return new Date(v.timestampValue);
  if('arrayValue' in v)return (v.arrayValue.values || []).map(decode);
  if('mapValue' in v)return decodeFields(v.mapValue.fields || {});
  throw Error('Unsupported Firestore value');
}
function decodeFields(f) { return Object.fromEntries(Object.entries(f).map(([k,v])=>[k,decode(v)])); }
function encode(v) {
  if(v==null)return {nullValue:null};
  if(v instanceof Date)return {timestampValue:v.toISOString()};
  if(typeof v==='string')return {stringValue:v};
  if(typeof v==='boolean')return {booleanValue:v};
  if(typeof v==='number' && Number.isFinite(v))return Number.isSafeInteger(v)?{integerValue:String(v)}:{doubleValue:v};
  if(Array.isArray(v))return {arrayValue:{values:v.map(encode)}};
  if(typeof v==='object')return {mapValue:{fields:encodeFields(v)}};
  throw Error('Unsupported value');
}
function encodeFields(o) {return Object.fromEntries(Object.entries(o).map(([k,v])=>[k,encode(v)]));}
async function list(collection) {
  let page='', out=[];
  do {const r=await api(root+'/'+collection+'?pageSize=100'+(page?'&pageToken='+encodeURIComponent(page):''));
    out.push(...(r.documents||[]).map(d=>({id:d.name.split('/').pop(),data:decodeFields(d.fields||{})})));
    page=r.nextPageToken;
  } while(page);
  return out;
}
const extensions={'image/png':'png','image/jpeg':'jpg','image/webp':'webp'};
const objectUrl = p => objects + encodeURIComponent(p);
const previewUrl = (p,t) => 'https://firebasestorage.googleapis.com/v0/b/'+bucket+'/o/'+encodeURIComponent(p)+'?alt=media&token='+t;
const processFields = p => pick(p||{},['status','profileCode','presentLayers','missingLayers','qualityScore',
  'pathCount','svgByteSize','processingEngine','processingVersion','processedAt']);
async function prepareAsset(a, stageMap, fingerprint, write) {
  const source=stageMap.get(a.asset.storagePath);
  if(!source || !source.startsWith('migration_staging/catalogue/'))throw Error('Invalid staged asset');
  const meta=await maybe(objectUrl(source));
  if(!meta || meta.metadata?.firebaseStorageDownloadTokens)throw Error('Missing or public staged asset');
  const marker=fingerprint+':'+hash(a.dest);
  let target=await maybe(objectUrl(a.dest));
  if(target && target.metadata?.suisakhiCatalogueMigration!==marker)throw Error('Conflicting destination asset');
  if(!target && write) {
    const custom={suisakhiCatalogueMigration:marker};
    if(a.preview)custom.firebaseStorageDownloadTokens=randomUUID();
    if(a.generated) {
      const raw=await api(objectUrl(source)+'?alt=media',{binary:true});
      const image=await sharp(raw).resize({width:900,height:1200,fit:'inside',withoutEnlargement:true}).webp({quality:85}).toBuffer();
      const boundary='suisakhi-'+randomUUID();
      const info=JSON.stringify({name:a.dest,contentType:'image/webp',metadata:custom});
      const body=Buffer.concat([Buffer.from('--'+boundary+'\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n'+info+'\r\n--'+boundary+'\r\nContent-Type: image/webp\r\n\r\n'),image,Buffer.from('\r\n--'+boundary+'--')]);
      target=await api('https://storage.googleapis.com/upload/storage/v1/b/'+bucket+'/o?uploadType=multipart&ifGenerationMatch=0',
        {method:'POST',headers:{'Content-Type':'multipart/related; boundary='+boundary},body});
    } else {
      const url=objectUrl(source)+'/rewriteTo/b/'+bucket+'/o/'+encodeURIComponent(a.dest)+
        '?ifGenerationMatch=0&ifSourceGenerationMatch='+meta.generation;
      const body=JSON.stringify({contentType:a.asset.mimeType,metadata:custom});
      let result=await api(url,{method:'POST',headers:{'Content-Type':'application/json'},body});
      while(!result.done)result=await api(url+'&rewriteToken='+encodeURIComponent(result.rewriteToken),
        {method:'POST',headers:{'Content-Type':'application/json'},body});
      target=result.resource;
      if(meta.md5Hash && target.md5Hash!==meta.md5Hash)throw Error('Asset checksum mismatch');
    }
  }
  const result={...pick(a.asset,['assetType','mimeType','byteSize','width','height','sha256','createdAt']),storagePath:a.dest};
  if(a.generated) {
    result.assetType='thumbnail';result.mimeType='image/webp';
    if(target){result.byteSize=Number(target.size);delete result.width;delete result.height;delete result.sha256;}
  }
  if(target && a.preview) {
    if(!target.metadata?.firebaseStorageDownloadTokens)throw Error('Missing preview token');
    result.downloadUrl=previewUrl(a.dest,target.metadata.firebaseStorageDownloadTokens);
  }
  if(target && !a.preview && target.metadata?.firebaseStorageDownloadTokens)throw Error('Original must stay private');
  return result;
}
async function verifyRules() {
  const base='https://firebaserules.googleapis.com/v1/';
  const release=await api(base+'projects/'+project+'/releases/cloud.firestore');
  const rules=await api(base+release.rulesetName);
  const local=fs.readFileSync(path.resolve(__dirname,'../../firebase/firestore.rules'),'utf8');
  if(rules.source.files.length!==1 || rules.source.files[0].content!==local ||
    !local.includes('catalogueOrderCheckoutAllowed(request.resource.data)'))throw Error('Verified UAT checkout restriction is required');
}
async function main() {
  await verifyRules();
  const staged=(await list('catalogue_migration_staging')).filter(r=>r.data.sourceDesign);
  if(staged.length!==15)throw Error('Unexpected staged design count');
  const current=new Map((await list('designs')).map(r=>[r.id,r.data]));
  const plans=[];let skipped=0;
  for(const row of staged) {
    const s=row.data,d=s.sourceDesign,v=s.sourceVersion;
    if(s.sourceProject!=='suisakhitest'||d.lifecycleStatus!=='approved'||d.publicationStatus!=='published'||
       !['free','paid','premium'].includes(d.commercial?.commercialType)||!d.rightsDeclaration?.rightsConfirmed||
       !d.designId||!d.submittedByUid||!d.ownerAccountId||!d.ownerProfileId||
       d.activeVersionId!==v?.versionId||!s.fingerprint||!s.sourceViews?.length)throw Error('Invalid staged design');
    const paid=d.commercial.commercialType!=='free';
    if(paid && !(d.commercial.approvedDesignCharge>0))throw Error('Missing approved price');
    if(current.has(d.designId)) {
      if(current.get(d.designId).migration?.sourceFingerprint!==s.fingerprint)throw Error('Conflicting live design');
      skipped++;continue;
    }
    const stageMap=new Map(s.assetMap.map(a=>[a.sourcePath,a.stagedPath]));
    const uid=legacy('uid',d.submittedByUid);
    const design={...pick(d,['designId','ownerType','title','description','garmentTypeCodes','occasionCodes','styleCodes',
      'fabricCompatibilityCodes','eventCapabilityTags','constructionMetadata','commercial','activeVersionId',
      'lifecycleStatus','publicationStatus','createdAt','updatedAt','publishedAt','reviewedAt','submittedAt']),
      submittedByUid:uid,ownerAccountId:legacy('account',d.ownerAccountId),ownerProfileId:legacy('profile',d.ownerProfileId),
      migration:{sourceProject:'suisakhitest',sourceFingerprint:s.fingerprint,ownershipMapping:'pending',checkoutBlocked:paid}};
    if(d.title?.trim().toLowerCase()==='coat'&&d.garmentTypeCodes?.length===1&&d.garmentTypeCodes[0]==='other')
      design.garmentTypeCodes=['coat'];
    const version={...pick(v,['versionId','designId','versionNumber','primaryViewId','submittedAt','reviewedAt',
      'publishedAt','createdAt','updatedAt']),viewCount:s.sourceViews.length,submittedByUid:uid,processing:processFields(v.processing)};
    const docs=[{path:'designs/'+d.designId,data:design},{path:'designs/'+d.designId+'/versions/'+v.versionId,data:version}];
    const assets=[];
    for(const item of s.sourceViews) {
      const x=item.data;
      if(x.designId!==d.designId||x.versionId!==v.versionId||x.viewId!==item.id||!x.originalAsset?.storagePath)throw Error('Invalid view');
      const base='catalogue_designs/'+d.designId+'/versions/'+v.versionId+'/views/'+x.viewId;
      const view={...pick(x,['viewId','designId','versionId','viewType','displayOrder','isPrimary','title','createdAt','updatedAt']),
        processing:processFields(x.processing)};
      for(const [key,label,preview] of [['originalAsset','original/source',false],['normalizedPreviewAsset','previews/normalized',true],
        ['thumbnailAsset','previews/thumbnail',true],['structuredSvgAsset','original/structured',false]]) {
        const asset=x[key];if(!asset?.storagePath)continue;
        const ext=extensions[asset.mimeType];if(!ext)throw Error('Unsupported image MIME type');
        assets.push({view,key,asset,dest:base+'/'+label+'.'+ext,preview});
      }
      if(!x.thumbnailAsset?.storagePath&&!x.normalizedPreviewAsset?.storagePath)
        assets.push({view,key:'thumbnailAsset',asset:x.originalAsset,dest:base+'/previews/thumbnail.webp',preview:true,generated:true});
      docs.push({path:'designs/'+d.designId+'/versions/'+v.versionId+'/views/'+x.viewId,data:view});
    }
    plans.push({docs,assets,stageMap,fingerprint:s.fingerprint});
  }
  // Complete read-only conflict checks before copying any objects.
  for(const p of plans)for(const a of p.assets)await prepareAsset(a,p.stageMap,p.fingerprint,false);
  console.log(JSON.stringify({mode:apply?'approved UAT preview':'preflight',designs:plans.length,alreadyRestored:skipped,
    paidCheckoutBlocked:plans.filter(p=>p.docs[0].data.migration.checkoutBlocked).length,
    assets:plans.reduce((n,p)=>n+p.assets.length,0)}));
  if(!apply)return;
  const writes=[];
  for(const p of plans) {
    for(const a of p.assets)a.view[a.key]=await prepareAsset(a,p.stageMap,p.fingerprint,true);
    for(const doc of p.docs)writes.push({update:{name:'projects/'+project+'/databases/(default)/documents/'+doc.path,
      fields:encodeFields(doc.data)},currentDocument:{exists:false}});
  }
  if(writes.length)await api(root+':commit',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({writes})});
  console.log('UAT preview documents published:',writes.length);
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});
