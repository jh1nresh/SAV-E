import {test} from 'node:test';
import assert from 'node:assert/strict';
import {nativeMapPixelRatio,installNativeMapResolution,nativePixelBudget} from '../native-map-resolution.js';

test('native phone rendering is bounded before recovery and recovery stays at 1x',()=>{
  assert.equal(nativeMapPixelRatio(390,844,3),1.5);
  assert.equal(nativeMapPixelRatio(390,844,3,true),1);
  assert.equal(nativeMapPixelRatio(390,844,1),1);
  assert.equal(nativeMapPixelRatio(390,844,.75),.75);
  for(const [width,height] of [[320,568],[390,844],[440,956],[844,390],[1024,1366],[3840,2160]]){
    for(const dpr of [.75,1,2,3,4])for(const light of [false,true]){
      const ratio=nativeMapPixelRatio(width,height,dpr,light);
      assert(ratio>0 && ratio<=dpr && ratio<=(light?1:1.5));
      assert(width*height*ratio**2<=nativePixelBudget+1e-6);
    }
  }
});

test('unmeasured containers use conservative finite startup values',()=>{
  for(const size of [0,-1,NaN,Infinity]){
    assert.equal(nativeMapPixelRatio(size,844,3),1.5);
    assert.equal(nativeMapPixelRatio(390,size,3,true),1);
  }
  for(const dpr of [0,-1,NaN,Infinity])assert.equal(nativeMapPixelRatio(390,844,dpr),1);
});

test('only viewport resize changes resolution, without recursive resize or gesture churn',()=>{
  const stage={clientWidth:390,clientHeight:844},events=new Map();
  let dpr=3,ratio=nativeMapPixelRatio(390,844,3),updates=0;
  const emit=type=>events.get(type)?.();
  const map={on:(type,fn)=>events.set(type,fn),once:(type,fn)=>events.set(type,fn),off:type=>events.delete(type),
    getPixelRatio:()=>ratio,setPixelRatio:value=>{ratio=value;updates++;assert(updates<10);emit('resize');}};
  installNativeMapResolution(map,stage,()=>dpr,false);
  emit('resize');emit('move');emit('zoom');assert.equal(updates,0);
  stage.clientWidth=1024;stage.clientHeight=1366;emit('resize');
  assert.equal(updates,1);assert(stage.clientWidth*stage.clientHeight*ratio**2<=nativePixelBudget+1e-6);
  emit('resize');assert.equal(updates,1);
  stage.clientWidth=390;stage.clientHeight=844;emit('resize');assert.equal(ratio,1.5);assert.equal(updates,2);
  dpr=1;emit('resize');assert.equal(ratio,1);assert.equal(updates,3);
  emit('remove');dpr=3;emit('resize');assert.equal(updates,3);
});


test('generated viewport and DPR values preserve raster budgets in both modes',()=>{
  let seed=204;const random=()=>{seed=(Math.imul(seed,1664525)+1013904223)>>>0;return seed/2**32;};
  for(let i=0;i<10000;i++){
    const width=1+random()*10000,height=1+random()*10000,dpr=.5+random()*5;
    const normal=nativeMapPixelRatio(width,height,dpr),light=nativeMapPixelRatio(width,height,dpr,true);
    assert(Number.isFinite(normal)&&normal>0&&normal<=1.5&&normal<=dpr);
    assert(light>0&&light<=normal&&light<=1);
    assert(width*height*normal**2<=nativePixelBudget+1e-6);
  }
});
