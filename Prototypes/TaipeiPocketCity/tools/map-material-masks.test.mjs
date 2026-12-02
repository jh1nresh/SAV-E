import assert from 'node:assert/strict';
import test from 'node:test';
import {loadMapMaterialMasks} from '../map-material-masks.js';

test('all mask success/failure combinations preserve priority without decoding unused images',async()=>{
  const paths=['./data/city170-material.png','./data/city-streets/material-mask.png'];
  for(const hasCity of [false,true])for(const hybrid of [false,true])for(let failures=0;failures<8;failures++){
    const order=[...(hasCity?paths:[]),hybrid?'./data/street-hybrid-material-mask.png':'./data/street-atlas-material-mask.png'];
    const seen=[];const images=new Map(order.map(path=>[path,{path}]));
    const load=async path=>{seen.push(path);const i=order.indexOf(path);if(failures&(1<<i))throw Error('fixture unavailable');return images.get(path);};
    const result=await loadMapMaterialMasks(load,hasCity,hybrid);
    const winner=order.find((_,i)=>!(failures&(1<<i)));
    assert.deepEqual(seen,winner?order.slice(0,order.indexOf(winner)+1):order);
    assert.equal(result.cityMask,hasCity&&paths.includes(winner)?images.get(winner):null);
    assert.equal(result.sharedMask,winner&&(!hasCity||!paths.includes(winner))?images.get(winner):null);
  }
});
