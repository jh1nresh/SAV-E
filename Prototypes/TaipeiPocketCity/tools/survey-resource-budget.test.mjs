import assert from 'node:assert/strict';
import test from 'node:test';
import {gzipSync} from 'node:zlib';
import {SurveyLayer,phoneTileEvictions} from '../survey-layer.js';

const tick=()=>new Promise(resolve=>setImmediate(resolve));
async function until(predicate){
  const deadline=Date.now()+3000;
  while(!predicate()){assert(Date.now()<deadline,'async fixture timed out');await new Promise(r=>setTimeout(r,5));}
}
function fixture(t,phone=true,landmarks=[]){
  const requests=[],events=new Map(),buffers=new Map();
  let moving=false,bound=null,peak=0,uploads=0,completedReads=0,zoom=17,textureUploads=0;
  const arrayBuffer=Response.prototype.arrayBuffer;
  t.mock.method(Response.prototype,'arrayBuffer',async function(...args){
    try{return await arrayBuffer.apply(this,args);}finally{completedReads++;}
  });
  const gl=new Proxy({
    texImage3D:(_target,_level,_format,width)=>{if(width>1)textureUploads++;},
    createBuffer:()=>({}),bindBuffer:(_target,value)=>{bound=value;},
    bufferData:(_target,data)=>{buffers.set(bound,data.byteLength);uploads++;peak=Math.max(peak,[...buffers.values()].reduce((a,b)=>a+b,0));},
    deleteBuffer:value=>buffers.delete(value),
    getShaderParameter:()=>true,getProgramParameter:()=>true,
    getParameter:()=>null,
  },{get:(obj,key)=>key in obj?obj[key]:/^[A-Z_0-9]+$/.test(key)?key:()=>({})});
  const tile={id:'test',verts:3,lngLat:[0,0],box:[-1,-1,1,1],mx:0,my:0,m:1};
  const map={on:(key,fn)=>events.set(key,fn),off:key=>events.delete(key),triggerRepaint:()=>{},
    getZoom:()=>zoom,isMoving:()=>moving,getCenter:()=>({lng:0,lat:0}),getBounds:()=>({toArray:()=>[[-1,-1],[1,1]]})};
  t.mock.method(globalThis,'fetch',(url,{signal})=>new Promise(resolve=>requests.push({url:String(url),signal,resolve})));
  const layer=new SurveyLayer({levels:{200:[tile],1000:[tile]}},()=>{},null,false,[],null,null,false,landmarks,phone);
  layer.onAdd(map,gl);
  const render=()=>layer.render(gl,{defaultProjectionData:{mainMatrix:new Float32Array(16)}});
  const resolve=async(request,bytes)=>{
    const expected=completedReads+1;
    request.resolve(new Response(gzipSync(bytes)));
    await until(()=>completedReads>=expected);
    // Decompression has finished; drain its promise consumers before assertions.
    await tick();
  };
  t.after(()=>layer.onRemove());
  return {layer,requests,render,resolve,tile,buffers,setZoom:value=>{zoom=value;},get textureUploads(){return textureUploads;},get uploads(){return uploads;},get peak(){return peak;},
    move:()=>{moving=true;events.get('movestart')?.();},
    settle:async()=>{moving=false;events.get('moveend')?.();await new Promise(r=>setTimeout(r,170));}};
}

test('native response completing after movestart cannot allocate geometry',async t=>{
  const f=fixture(t);f.render();assert.equal(f.requests.length,2);
  f.move();await f.resolve(f.requests[0],new Uint8Array(72));
  assert.equal(f.uploads,0);
  await f.settle();f.render();assert.equal(f.requests.length,4);
  await f.resolve(f.requests[2],new Uint8Array(72));assert.equal(f.uploads,2);
});

test('native late facade upload waits for a settled camera',async t=>{
  const f=fixture(t);f.render();await f.resolve(f.requests[0],new Uint8Array(72));
  assert.equal(f.uploads,2);f.move();await f.resolve(f.requests[1],new Uint8Array(3));
  assert.equal(f.uploads,2);
  await f.settle();f.render();assert.equal(f.uploads,3);
});

test('removed layer rejects late geometry',async t=>{
  const f=fixture(t);f.render();f.layer.onRemove();
  await f.resolve(f.requests[0],new Uint8Array(72));assert.equal(f.uploads,0);
});


test('desktop still accepts responses during movement',async t=>{
  const f=fixture(t,false);f.render();f.move();
  await f.resolve(f.requests[0],new Uint8Array(72));assert.equal(f.uploads,2);
});

test('late deferred facade is discarded on removal',async t=>{
  const f=fixture(t);f.render();await f.resolve(f.requests[0],new Uint8Array(72));
  f.move();await f.resolve(f.requests[1],new Uint8Array(3));f.layer.onRemove();
  assert.equal(f.uploads,2);assert.equal(f.buffers.size,0);
});

test('actual native GPU admission rejects an extra visible landmark before allocation',async t=>{
  const bytes=12*1024*1024;
  const landmarks=['a','b','c'].map(id=>({id,verts:bytes/24,box:[-1,-1,1,1],mx:0,my:0,m:1}));
  const f=fixture(t,true,landmarks);f.render();assert.equal(f.requests.length,2);
  for(const r of f.requests)await f.resolve(r,new Uint8Array(bytes));
  await until(()=>f.uploads===2);f.render();
  const third=f.requests.find(r=>r.url.includes('/c.bin.gz'));assert(third);
  await f.resolve(third,new Uint8Array(bytes));await until(()=>f.layer.diagnostics.failed===1);
  assert.equal(f.uploads,2);assert.equal(f.peak,24*1024*1024);f.render();
});

test('admission protects drawn buffers, reserves styles, and rejects invalid sizes',()=>{
  const limit=24*1024*1024;
  const entries=new Map([['drawn',{bytes:limit-100,seen:2}],['old',{bytes:90,seen:1}]]);
  assert.deepEqual(phoneTileEvictions(entries,new Set(['drawn']),100),['old']);
  assert.equal(phoneTileEvictions(entries,new Set(['drawn']),101),null);
  for(const bytes of [-1,NaN,Infinity,1.5,limit+1])assert.equal(phoneTileEvictions(entries,new Set(),bytes),null);
  assert.deepEqual(phoneTileEvictions(new Map(),new Set(),limit),[]);
  const small=new Map(Array.from({length:72},(_,i)=>[i,{bytes:1,seen:i}]));
  assert.deepEqual(phoneTileEvictions(small,new Set(),1),[0]);
});

test('generated admission traces preserve byte/count bounds and protected entries',()=>{
  let state=0x812048;const random=n=>{state=(Math.imul(state,1664525)+1013904223)>>>0;return state%n;};
  const entries=new Map();let accepted=0,rejected=0;
  for(let step=0;step<10000;step++){
    const protectedKeys=new Set([...entries.keys()].filter(()=>random(4)===0));
    const incoming=random(27*1024*1024),before=[...entries];
    const evictions=phoneTileEvictions(entries,protectedKeys,incoming);
    assert.deepEqual([...entries],before,'planning must not mutate live buffers');
    if(evictions===null){rejected++;continue;}
    for(const key of evictions){assert(!protectedKeys.has(key));entries.delete(key);}
    entries.set(step,{bytes:incoming,seen:step});accepted++;
    assert(entries.size<=72);
    assert([...entries.values()].reduce((sum,e)=>sum+e.bytes,0)<=24*1024*1024);
    for(const key of protectedKeys)assert(entries.has(key));
  }
  assert(accepted>100&&rejected>100);
});


test('native admission reserves optional facade bytes before geometry upload',async t=>{
  const bytes=24*1024*1024-168;
  const f=fixture(t,true,[{id:'large',verts:bytes/24,box:[-1,-1,1,1],mx:0,my:0,m:1}]);
  f.tile.verts=6;f.render();
  await f.resolve(f.requests[0],new Uint8Array(bytes));await until(()=>f.uploads===1);
  // 144 geometry + 24 directions fits exactly; 6 future facade bytes do not.
  await f.resolve(f.requests[1],new Uint8Array(144));await until(()=>f.layer.diagnostics.failed===1);
  assert.equal(f.uploads,1);assert.equal(f.peak,bytes);
});


function facadeEnvironment(t){
  const images=[];let canvases=0;
  const priorImage=globalThis.Image,priorDocument=globalThis.document;
  globalThis.Image=class {width=1024;height=1536;constructor(){images.push(this);}};
  globalThis.document={createElement:()=>{canvases++;return {getContext:()=>({drawImage:()=>{},getImageData:()=>({width:1024,height:1536,data:new Uint8ClampedArray(1024*1536*4)})})};}};
  t.after(()=>{
    if(priorImage===undefined)delete globalThis.Image;else globalThis.Image=priorImage;
    if(priorDocument===undefined)delete globalThis.document;else globalThis.document=priorDocument;
  });
  return {images,get canvases(){return canvases;}};
}

test('facade atlas loads once only for visible buildings and uploads after native movement settles',async t=>{
  const env=facadeEnvironment(t),f=fixture(t);
  f.setZoom(2);f.render();assert.equal(env.images.length,0);assert.equal(env.canvases,0);
  f.setZoom(17);f.render();assert.equal(env.images.length,0,'no loaded buildings yet');
  f.resolve(f.requests[0],new Uint8Array(72));await until(()=>f.uploads===2);f.render();
  assert.equal(env.images.length,1);assert.equal(env.canvases,0);
  f.move();env.images[0].onload();f.render();assert.equal(env.canvases,0);assert.equal(f.textureUploads,0);
  await f.settle();f.setZoom(2);f.render();assert.equal(env.canvases,0,'offscreen image cannot upload');
  f.setZoom(17);f.render();assert.equal(env.canvases,1);assert.equal(f.textureUploads,1);assert(f.layer.pocketReady);
  assert.equal(f.layer.pocketImage,null);f.render();assert.equal(env.images.length,1);assert.equal(f.textureUploads,1);
});

test('late facade image completion after removal cannot copy or upload',async t=>{
  const env=facadeEnvironment(t),f=fixture(t);f.render();
  f.resolve(f.requests[0],new Uint8Array(72));await until(()=>f.uploads===2);f.render();
  const image=env.images[0],lateLoad=image.onload;assert(image);
  f.layer.onRemove();assert.equal(image.onload,null);assert.equal(image.onerror,null);
  lateLoad();assert.equal(env.canvases,0);assert.equal(f.textureUploads,0);assert.equal(f.layer.pocketImage,null);
});
