import {NX,NY,geometry,indices,project,stepSpring,clamp} from './cloth-model.mjs';
const canvas=document.querySelector('#cloth'), shadow=document.querySelector('#shadow'), stage=document.querySelector('#stage');
const toggle=document.querySelector('#toggle'), label=document.querySelector('#toggle-label'), hint=document.querySelector('#hint'), list=document.querySelector('#places');
const reduceBox=document.querySelector('#reduce'), media=matchMedia('(prefers-reduced-motion: reduce)');
const places=[{name:'胡饕米粉湯・台北市府店',area:'信義區 · 米粉湯、黑白切',photo:'../shop.jpg'},{name:'福州世祖胡椒餅',area:'松山區 · 饒河夜市'},{name:'十一香牛肉麵・景美店',area:'文山區 · 牛肉麵'}];
let reduced=media.matches;reduceBox.checked=reduced;
let gl,program,buffer,indexBuffer,texture,mesh,frame=0,last=0,target=0,drag=null,grabU=.8,grabV=.85,lost=false,disposed=false;
const a={x:0,v:0},b={x:0,v:0},lift={x:0,v:0};let liftTarget=0;const pose=document.querySelector('#pose');
const DPR=Math.min(devicePixelRatio||1,2), CW=360,CH=620;
canvas.width=CW*DPR;canvas.height=CH*DPR;shadow.width=CW*DPR;shadow.height=CH*DPR;
const ctx=shadow.getContext('2d');ctx.scale(DPR,DPR);
const vertex=`attribute vec3 position;attribute vec3 normal;attribute vec2 uv;varying vec3 n;varying vec2 vUv;varying float z;
void main(){vec2 p=vec2(180.0+position.x,32.0+position.y*.94-position.z*.34);gl_Position=vec4(p.x/180.0-1.0,1.0-p.y/310.0,-position.z/500.0,1.0);n=normal;vUv=uv;z=position.z;}`;
const fragment=`precision mediump float;uniform sampler2D clothTex;varying vec3 n;varying vec2 vUv;varying float z;
void main(){vec4 tex=texture2D(clothTex,vUv);vec3 N=normalize(n);if(!gl_FrontFacing)N=-N;
float diffuse=max(dot(N,normalize(vec3(-.35,-.4,1.0))),0.0);
float weave=sin(vUv.x*1250.0)*sin(vUv.y*2200.0)*.024;
float rim=pow(1.0-abs(N.z),3.0)*.08;
vec3 c=tex.rgb*(.48+.55*diffuse+weave)+vec3(rim);
if(!gl_FrontFacing)c=mix(c,vec3(.30,.23,.61),.66);
gl_FragColor=vec4(c,1.0);}`;
function shader(type,source){const s=gl.createShader(type);gl.shaderSource(s,source);gl.compileShader(s);if(!gl.getShaderParameter(s,gl.COMPILE_STATUS))throw Error(gl.getShaderInfoLog(s));return s}
const texCanvas=document.createElement('canvas');texCanvas.width=768;texCanvas.height=1320;
const t=texCanvas.getContext('2d');let image=null;
function paintTexture(){
 t.fillStyle='#4F43B9';t.fillRect(0,0,768,1320);
 // Fine woven threads, locked to material UV rather than a screen-space overlay.
 for(let y=0;y<1320;y+=3){t.fillStyle=y%6?'#ffffff09':'#150a3c15';t.fillRect(0,y,768,1)}
 for(let x=0;x<768;x+=3){t.fillStyle=x%6?'#ffffff07':'#13082412';t.fillRect(x,0,1,1320)}
 t.strokeStyle='#FCDDEA88';t.lineWidth=1.6;t.setLineDash([5,6]);t.strokeRect(17,17,734,1286);t.setLineDash([]);
 // Cover artwork, intentionally schematic rather than claiming geographic accuracy.
 t.save();t.globalAlpha=.26;t.strokeStyle='#FCDDEA';t.lineWidth=2;t.beginPath();
 [[430,0,385,110,464,220,407,310,510,440],[590,0,545,100,625,220,560,320,655,440],[290,80,768,200],[320,230,768,360]].forEach(p=>{t.moveTo(p[0],p[1]);for(let k=2;k<p.length;k+=2)t.lineTo(p[k],p[k+1])});t.stroke();t.restore();
 t.fillStyle='#FCDDEA';t.font='500 22px -apple-system, sans-serif';t.fillText('TAIPEI / FOOD',57,80);
 t.font='600 59px -apple-system, sans-serif';t.fillText('台北想吃',53,174);
 t.font='400 25px -apple-system, sans-serif';t.fillText('下一餐，從這裡開始。',57,234);
 t.font='400 22px -apple-system, sans-serif';t.fillText('3 個地點',57,365);t.fillText('SAVVY',605,365);
 t.strokeStyle='#FCDDEA55';t.lineWidth=1;t.beginPath();t.moveTo(50,431);t.lineTo(718,431);t.stroke();
 t.font='500 20px -apple-system, sans-serif';t.fillText('想吃的口袋清單',55,488);
 places.forEach((p,i)=>{const y=545+i*229;
  t.fillStyle='#FCDDEA16';t.fillRect(55,y,118,118);
  if(i===0&&image){const side=Math.min(image.width,image.height);t.drawImage(image,(image.width-side)/2,(image.height-side)/2,side,side,55,y,118,118)}
  else{t.strokeStyle='#FCDDEA';t.lineWidth=4;t.lineCap='round';t.beginPath();t.moveTo(91,y+32);t.lineTo(91,y+83);t.moveTo(81,y+32);t.lineTo(81,y+48);t.quadraticCurveTo(91,y+63,101,y+48);t.lineTo(101,y+32);t.moveTo(132,y+32);t.lineTo(132,y+84);t.moveTo(132,y+32);t.quadraticCurveTo(111,y+66,132,y+64);t.stroke()}
  t.fillStyle='#FCDDEA';t.font='600 36px -apple-system, sans-serif';
  if(i===0){t.fillText('胡饕米粉湯',205,y+35);t.font='400 28px -apple-system, sans-serif';t.fillText('台北市府店',205,y+73)}else t.fillText(p.name,205,y+40);
  t.fillStyle='#e5d2f2';t.font='400 28px -apple-system, sans-serif';t.fillText(p.area,205,y+112);
  t.strokeStyle='#FCDDEA';t.lineWidth=2;t.beginPath();t.moveTo(690,y+48);t.lineTo(699,y+57);t.lineTo(690,y+66);t.stroke();
  if(i<2){t.strokeStyle='#FCDDEA3a';t.beginPath();t.moveTo(55,y+179);t.lineTo(713,y+179);t.stroke()}
 });
 if(gl&&!lost){gl.bindTexture(gl.TEXTURE_2D,texture);gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,gl.RGBA,gl.UNSIGNED_BYTE,texCanvas)}
}
function fallback(){document.body.classList.add('fallback');document.querySelector('#fallback').hidden=false;list.hidden=false;list.inert=false;[...list.children].forEach(x=>x.disabled=false);if(frame)cancelAnimationFrame(frame);frame=0}
function init(){try{
 gl=canvas.getContext('webgl',{alpha:true,antialias:true,premultipliedAlpha:false,powerPreference:'low-power'});if(!gl)throw Error('WebGL unavailable');
 program=gl.createProgram();const vs=shader(gl.VERTEX_SHADER,vertex),fs=shader(gl.FRAGMENT_SHADER,fragment);gl.attachShader(program,vs);gl.attachShader(program,fs);gl.linkProgram(program);gl.deleteShader(vs);gl.deleteShader(fs);if(!gl.getProgramParameter(program,gl.LINK_STATUS))throw Error(gl.getProgramInfoLog(program));gl.useProgram(program);
 buffer=gl.createBuffer();gl.bindBuffer(gl.ARRAY_BUFFER,buffer);
 for(const [name,size,offset] of [['position',3,0],['normal',3,3],['uv',2,6]]){const loc=gl.getAttribLocation(program,name);gl.enableVertexAttribArray(loc);gl.vertexAttribPointer(loc,size,gl.FLOAT,false,32,offset*4)}
 indexBuffer=gl.createBuffer();gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER,indexBuffer);gl.bufferData(gl.ELEMENT_ARRAY_BUFFER,indices(),gl.STATIC_DRAW);
 texture=gl.createTexture();gl.bindTexture(gl.TEXTURE_2D,texture);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.LINEAR);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE);gl.uniform1i(gl.getUniformLocation(program,'clothTex'),0);gl.enable(gl.DEPTH_TEST);gl.frontFace(gl.CW);gl.depthFunc(gl.LEQUAL);paintTexture();document.body.classList.remove('fallback');document.querySelector('#fallback').hidden=true;sync();draw();
 }catch(error){console.error(error);fallback()}}
function point(i,j){const k=(j*(NX+1)+i)*8;return project(mesh[k],mesh[k+1],mesh[k+2])}
function draw(){if(lost||disposed||!gl||document.body.classList.contains('fallback'))return;
 mesh=geometry(a.x,b.x,lift.x,grabU,grabV);
 gl.viewport(0,0,canvas.width,canvas.height);gl.clearColor(0,0,0,0);gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT);gl.bindBuffer(gl.ARRAY_BUFFER,buffer);gl.bufferData(gl.ARRAY_BUFFER,mesh,gl.DYNAMIC_DRAW);gl.drawElements(gl.TRIANGLES,NX*NY*6,gl.UNSIGNED_SHORT,0);
 ctx.clearRect(0,0,CW,CH);ctx.save();ctx.fillStyle='#23183519';ctx.shadowColor='#23183540';ctx.shadowBlur=14;ctx.shadowOffsetX=4;ctx.shadowOffsetY=9;ctx.beginPath();
 const edge=[];for(let i=0;i<=NX;i++)edge.push(point(i,0));for(let j=1;j<=NY;j++)edge.push(point(NX,j));for(let i=NX-1;i>=0;i--)edge.push(point(i,NY));for(let j=NY-1;j>0;j--)edge.push(point(0,j));
 edge.forEach(([x,y],i)=>i?ctx.lineTo(x+3,y+4):ctx.moveTo(x+3,y+4));ctx.closePath();ctx.fill();ctx.restore();
 let maxY=0;for(let k=0;k<mesh.length;k+=8)maxY=Math.max(maxY,project(mesh[k],mesh[k+1],mesh[k+2])[1]);
 stage.style.height=((maxY+24)*stage.clientWidth/CW)+'px';
 const ready=target===1&&Math.abs(a.x-1)<.006&&Math.abs(b.x-1)<.006&&!drag;
 list.hidden=!ready;list.inert=!ready;
 if(ready){const scale=stage.clientWidth/CW;[...list.children].forEach((button,i)=>{const top=point(3,Math.round((530+i*229)/1320*NY));const bottom=point(NX-3,Math.round((690+i*229)/1320*NY));button.style.left=top[0]*scale+'px';button.style.top=top[1]*scale+'px';button.style.width=(bottom[0]-top[0])*scale+'px';button.style.height=(bottom[1]-top[1])*scale+'px'})}
 stage.dataset.state=ready?'open':target===0&&a.x===0&&b.x===0?'closed':'moving';
}
function sync(){pose.value=Math.round(target*100);toggle.setAttribute('aria-expanded',String(target===1));label.textContent=target===1?'收好清單':'攤開清單';hint.textContent=target===1?'點店家看詳情，拖動上方布面感受彎曲。':'點一下攤開，也可以向下拖開布面。'}
function animate(time){frame=0;if(disposed||lost||document.hidden)return;const dt=last?Math.min((time-last)/1000,1/30):1/60;last=time;
 if(reduced){a.x=b.x=target;a.v=b.v=0;lift.x=lift.v=0}
 else{stepSpring(a,target,dt);stepSpring(b,a.x,dt,180,26);stepSpring(lift,liftTarget,dt,150,23)}
 draw();if(a.x!==target||b.x!==target||lift.x!==liftTarget||a.v||b.v||lift.v)frame=requestAnimationFrame(animate);else last=0;
}
function wake(){if(!frame&&!document.hidden&&!lost&&!disposed&&!document.body.classList.contains('fallback'))frame=requestAnimationFrame(animate)}
function setTarget(value){target=value;sync();wake()}
toggle.addEventListener('click',()=>setTarget(target===1?0:1));
pose.addEventListener('input',()=>{target=Number(pose.value)/100;if(frame)cancelAnimationFrame(frame);frame=0;last=0;a.x=target;b.x=target;a.v=b.v=0;lift.x=lift.v=0;liftTarget=0;sync();draw()});
function updateReduced(){reduced=reduceBox.checked;if(reduced){drag=null;liftTarget=0}wake()}
reduceBox.addEventListener('change',updateReduced);media.addEventListener('change',e=>{reduceBox.checked=e.matches;updateReduced()});
canvas.addEventListener('pointerdown',e=>{if(e.button!==0||reduced)return;const r=canvas.getBoundingClientRect();drag={id:e.pointerId,x:e.clientX,y:e.clientY,start:target,moved:false};grabU=clamp((e.clientX-r.left)/r.width);grabV=clamp((e.clientY-r.top)/(stage.clientHeight||1));canvas.setPointerCapture(e.pointerId);list.inert=true;list.hidden=true;liftTarget=14;wake()});
canvas.addEventListener('pointermove',e=>{if(!drag||drag.id!==e.pointerId)return;const dy=e.clientY-drag.y,dx=e.clientX-drag.x;if(Math.hypot(dx,dy)>7)drag.moved=true;if(!drag.moved)return;liftTarget=clamp(Math.hypot(dx,dy)*.3,8,48);if(drag.start<1){target=clamp(drag.start+dy/230);sync()}wake()});
function endDrag(e,cancel=false){if(!drag||drag.id!==e.pointerId)return;const old=drag;drag=null;liftTarget=0;if(canvas.hasPointerCapture(e.pointerId))canvas.releasePointerCapture(e.pointerId);target=cancel?old.start:old.moved?(old.start===1?1:target>.28?1:0):old.start===1?0:1;sync();wake()}
canvas.addEventListener('pointerup',e=>endDrag(e));canvas.addEventListener('pointercancel',e=>endDrag(e,true));canvas.addEventListener('lostpointercapture',e=>{if(drag)endDrag(e,true)});
// Reduced motion still supports the same tap action, without mesh travel.
canvas.addEventListener('click',()=>{if(reduced)setTarget(target===1?0:1)});
const dialog=document.querySelector('dialog');let from=null;
[...list.children].forEach((button,i)=>button.addEventListener('click',()=>{from=button;const p=places[i];document.querySelector('#detail').innerHTML=`${p.photo?`<img src="${p.photo}" alt="胡饕米粉湯台北市府店門面">`:''}<h2 id="detail-title">${p.name}</h2><p>${p.area}</p><p class="note">${p.photo?'使用這家分店的門面照片。':'此範例沒有附照片，不使用其他店家照片。'}<br>本地互動示範，未連接 App 資料。</p>`;dialog.showModal()}));
document.querySelector('#close').onclick=()=>dialog.close();dialog.addEventListener('close',()=>from?.focus());
let observedWidth=0;const resize=new ResizeObserver(()=>{const width=stage.clientWidth;if(width!==observedWidth){observedWidth=width;draw()}});resize.observe(stage);
canvas.addEventListener('webglcontextlost',e=>{e.preventDefault();lost=true;fallback()});canvas.addEventListener('webglcontextrestored',()=>{lost=false;init();wake()});
document.addEventListener('visibilitychange',()=>{if(document.hidden){if(frame)cancelAnimationFrame(frame);frame=0;last=0;drag=null;liftTarget=0;target=target>.5?1:0}else{sync();wake()}});
window.addEventListener('pagehide',()=>{disposed=true;if(frame)cancelAnimationFrame(frame);frame=0;resize.disconnect();if(gl&&!lost){gl.deleteBuffer(buffer);gl.deleteBuffer(indexBuffer);gl.deleteTexture(texture);gl.deleteProgram(program)}});
window.addEventListener('pageshow',e=>{if(e.persisted){disposed=false;resize.observe(stage);init();wake()}});
init();const photo=new Image();photo.onload=()=>{image=photo;paintTexture();draw()};photo.src='../shop.jpg';
