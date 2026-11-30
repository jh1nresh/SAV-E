// One connected sheet. Fold angles are integrated along its material length;
// the UV coordinates never move independently of the surface.
export const NX=36, NY=96, WIDTH=320, LENGTH=550;
export const clamp=(v,a=0,b=1)=>Math.max(a,Math.min(b,v));
const smooth=(a,b,t)=>{const x=clamp((t-a)/(b-a));return x*x*(3-2*x)};
export function geometry(openA,openB,lift=0,grabU=.8,grabV=.85){
 const out=new Float32Array((NX+1)*(NY+1)*8);
 let y=0,z=0;const rows=[];
 for(let j=0;j<=NY;j++){
  const v=j/NY;
  const angle=-3.02*(1-clamp(openA))*smooth(.308,.358,v)+3.02*(1-clamp(openB))*smooth(.642,.692,v);
  if(j){y+=Math.cos(angle)*LENGTH/NY;z+=Math.sin(angle)*LENGTH/NY}
  rows.push([y,z]);
  for(let i=0;i<=NX;i++){
   const u=i/NX, edge=Math.pow(Math.abs(u-.5)*2,3);
   const wave=Math.sin(u*13+v*9)*3.4+Math.sin(v*23-u*5)*1.6+edge*Math.sin(v*17)*3.2;
   const bulge=lift*Math.exp(-((u-grabU)**2*16+(v-grabV)**2*26));
   const p=(j*(NX+1)+i)*8;
   out[p]=(u-.5)*WIDTH;
   out[p+1]=y+Math.sin(u*Math.PI)*Math.sin(v*Math.PI*2)*1.2;
   out[p+2]=z+wave-edge*4.5+bulge;
   out[p+6]=u;out[p+7]=v;
  }
 }
 // Normals from actual deformed neighbors: shading follows both hinges and lift.
 for(let j=0;j<=NY;j++)for(let i=0;i<=NX;i++){
  const p=(j*(NX+1)+i)*8;
  const l=(j*(NX+1)+Math.max(0,i-1))*8,r=(j*(NX+1)+Math.min(NX,i+1))*8;
  const t=(Math.max(0,j-1)*(NX+1)+i)*8,b=(Math.min(NY,j+1)*(NX+1)+i)*8;
  const ax=out[r]-out[l],ay=out[r+1]-out[l+1],az=out[r+2]-out[l+2];
  const bx=out[b]-out[t],by=out[b+1]-out[t+1],bz=out[b+2]-out[t+2];
  const n=[ay*bz-az*by,az*bx-ax*bz,ax*by-ay*bx],len=Math.hypot(...n)||1;
  out[p+3]=n[0]/len;out[p+4]=n[1]/len;out[p+5]=n[2]/len;
 }
 return out;
}
export function indices(){const a=[];for(let j=0;j<NY;j++)for(let i=0;i<NX;i++){const p=j*(NX+1)+i;a.push(p,p+1,p+NX+1,p+1,p+NX+2,p+NX+1)}return new Uint16Array(a)}
export const project=(x,y,z)=>[180+x,32+y*.94-z*.34];
export function stepSpring(s,target,dt,stiffness=150,damping=23){dt=Math.min(dt,1/30);s.v+=(stiffness*(target-s.x)-damping*s.v)*dt;s.x+=s.v*dt;if(Math.abs(s.x-target)<.0003&&Math.abs(s.v)<.003){s.x=target;s.v=0}return s;}
