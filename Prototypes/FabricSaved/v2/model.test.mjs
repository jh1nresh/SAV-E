import {geometry,indices,NX,NY,stepSpring} from './cloth-model.mjs';
import assert from 'node:assert/strict';
for(const [a,b] of [[0,0],[.45,.45],[.5,.2],[1,1]]){
 const m=geometry(a,b,25);
 assert([...m].every(Number.isFinite));
 for(let i=0;i<m.length;i+=8){assert(Math.abs(Math.hypot(m[i+3],m[i+4],m[i+5])-1)<1e-5);assert(m[i+6]>=0&&m[i+6]<=1);assert(m[i+7]>=0&&m[i+7]<=1)}
 for(let j=0;j<NY;j++)for(let i=0;i<=NX;i++){const x=(j*(NX+1)+i)*8,y=x+(NX+1)*8;assert(Math.hypot(m[y]-m[x],m[y+1]-m[x+1],m[y+2]-m[x+2])<10)}
}
assert(Math.max(...indices())<(NX+1)*(NY+1));
const initial=geometry(0,0),flat=geometry(1,1);let changed=0;
for(let i=0;i<flat.length;i+=8){assert.equal(initial[i+6],flat[i+6]);assert.equal(initial[i+7],flat[i+7]);if(Math.abs(initial[i+2]-flat[i+2])>1)changed++}
assert(changed>NX*NY/3,'Actual geometry must deform, not just the container');
const s={x:0,v:0};for(let i=0;i<360;i++)stepSpring(s,i<60?1:i<120?0:1,1/60);
assert.equal(s.x,1);assert.equal(s.v,0);
console.log('PASS: finite mesh, normals, continuous seams, index bounds, UV identity, real deformation, interrupted spring settlement');
