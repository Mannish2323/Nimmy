// A continuous animated surface. Touch coordinates live in the same orthographic
// space as the mesh. Re-evaluate the tangent frame after displacement so the
// specular reflections bend around dents, including during spring recovery.
import * as THREE from './three.module.js';

const stage = document.getElementById('stage');
const post = type => {
  stage.dataset.status = type;
  window.NimmyCompanionBridge?.postMessage(JSON.stringify({type}));
};
const vertexShader = `
uniform float time, pressure, energy, thinking, speech;
uniform vec2 hand, lean;
varying vec3 rest, nrm;
vec3 shape(vec3 v) {
  float r = sin(time*2.1)*.025 + pressure*.20 + energy*.06;
  float base = (1.-smoothstep(-.88,.15,v.y));
  float sway = sin(time*2.3 + v.x*3. + v.z*1.5);
  float wave = sin(v.y*4. + time*3.3) * v.x;
  float radius = (1.01 + base*.18 + .64*r + sway*.019 + .027*wave);
  vec3 p = vec3(v.x*radius, v.y*(.94-r), v.z*radius*.91);
  p.y += .17*base*base + .027*wave + .035*speech*cos(time*11. + v.x*4.);
  p.x += lean.x*(v.y+.9)*.21;
  p.y += lean.y*(v.y+.9)*.16 + lean.x*v.x*.095;
  p.y += thinking*.04*sin(time*3.6+v.x*3.);
  vec2 d = p.xy - hand;
  float dent = exp(-dot(d,d)*5.) * pressure * smoothstep(-.4,.4,v.z);
  p -= v*(.18*dent);
  p.z -= .25*dent;
  p.xy += lean*.16*dent;
  return p;
}
void main() {
  rest = position;
  vec3 a = normalize(cross(abs(position.y)<.95 ? vec3(0.,1.,0.) : vec3(1.,0.,0.),position));
  vec3 b = cross(position,a);
  vec3 p = shape(position);
  vec3 t = shape(normalize(position+.004*a))-shape(normalize(position-.004*a));
  vec3 s = shape(normalize(position+.004*b))-shape(normalize(position-.004*b));
  nrm = normalMatrix*normalize(cross(t,s));
  gl_Position = projectionMatrix * modelViewMatrix * vec4(p,1.);
}`;

const fragmentShader = `
varying vec3 rest, nrm;
uniform float blink, speech, listening, thinking, time, energy, pressure;
uniform vec2 gaze;
float disk(vec2 d,vec2 scale) { float f=length(d/scale); return 1.-smoothstep(.93,1.04,f); }
float gleam(vec3 n, vec3 origin, float power) { return pow(max(0.,dot(n,normalize(origin))),power); }
void main() {
  vec3 n = normalize(nrm);
  vec3 v = normalize(rest);
  float edge = 1.-max(n.z,0.);
  float horizon = smoothstep(-.7,.9,n.y);
  vec3 violet = vec3(.41,.25,.86), sky = vec3(.37,.81,1.);
  vec3 base = mix(violet,vec3(.80,.69,1.),horizon);
  base = mix(base,sky, .25*listening + .32*smoothstep(.3,.95,n.x-.36*n.y));
  base = mix(base,vec3(.95,.53,.94),(.26+thinking*.20)*smoothstep(.06,.97,-n.x-n.y*.36));
  base = mix(base,vec3(.23,.96,.90),energy*.15);
  vec3 c = base + .17*vec3(.5,.45,1.)*gleam(n,vec3(0.,-.45,1.),12.);
  c += vec3(.08,.01,.18)*exp(-pow(abs((n.y+.65)*5.),2.));
  // A pair of coloured bounce lights refracted around the lower meniscus.
  float arc = exp(-pow(abs(11.*(n.z-.46-.08*n.x)),2.));
  c += arc * (1.-smoothstep(-.7,.33,n.y)) * mix(vec3(.48,.26,.36),vec3(.04,.55,.5),.5+.5*n.x);
  c += .36*pow(edge,1.3) * mix(vec3(1.,.56,1.),vec3(.37,1.,1.),.5+.5*n.x);
  c *= 1.-.20*exp(-pow(abs((edge-.65)*8.),2.));
  c = mix(c, vec3(.94,.94,1.),smoothstep(.73,1.,edge));
  if (v.z > .15) {
    vec2 q = v.xy - vec2(gaze.x*.095,.030+gaze.y*.068);
    float side = sign(q.x);
    q.x = abs(q.x);
    float blush = exp(-dot((q-vec2(.48,-.116))*vec2(7.,14.),(q-vec2(.48,-.116))*vec2(7.,14.)));
    c = mix(c,vec3(1.,.46,.71),blush*.84);
    vec2 e = q-vec2(.303,.02+thinking*.09);
    float h = max(.014,(.125+.026*listening-.035*pressure)*blink);
    float eye = disk(e,vec2(.078,h));
    vec3 ink = mix(vec3(.065,.034,.19),vec3(.25,.095,.48),(1.-smoothstep(-.12,.015,e.y)));
    c = mix(c,ink,eye);
    vec2 light = vec2(e.x*side,e.y);
    c += eye*blink*(disk(light-vec2(-.021,.045),vec2(.024,.03))+.45*disk(light-vec2(.030,-.05),vec2(.012)));
    float width = .103+.04*pressure;
    float smile = length(vec2(q.x-min(q.x,width),q.y+.132-3.8*pow(min(q.x,width),2.)));
    float mouth = 1.-smoothstep(.016,.026,smile);
    float oh = disk(q-vec2(0.,-.132),vec2(.079,.042+.055*energy+.028*sin(time*12.)));
    c = mix(c,ink,mix(mouth,oh,speech));
    c += vec3(.78,.36,.48)*speech*oh*disk(q-vec2(0.,-.185),vec2(.064,.03));
  }
  // Strip softboxes in reflection space, with a compact hard specular core.
  vec2 spec = n.xy-vec2(-.395,.695);
  spec = mat2(.82,-.572,.572,.82)*spec;
  float strip = length(spec*vec2(3.7,13.));
  c += vec3(.27,.29,.32)*exp(-strip*strip*.54);
  c = mix(c,vec3(1.),.84*(1.-smoothstep(.50,1.1,strip))*smoothstep(.1,.4,n.z));
  c += .96*gleam(n,vec3(-.96,.61,.86),420.);
  c += .48*gleam(n,vec3(.90,.39,.42),90.);
  c += .38*gleam(n,vec3(.69,-.61,.47),58.);
  c += .17*gleam(n,vec3(-.35,.79,.59),18.);
  gl_FragColor = vec4(c,1.);
}`;

function createScene() {
  const renderer = new THREE.WebGLRenderer({alpha:true, antialias:true, powerPreference:'low-power'});
  const canvas = renderer.domElement;
  stage.appendChild(canvas);
  const scene = new THREE.Scene();
  const camera = new THREE.OrthographicCamera(-2,2,1.5,-1.5,.01,30);
  camera.position.z = 6;
  const u = {};
  for (const name of ['time','pressure','energy','listening','thinking','speech','blink']) u[name]={value:0};
  for (const name of ['hand','lean','gaze']) u[name]={value:new THREE.Vector2()};
  const body = new THREE.Mesh(new THREE.IcosahedronGeometry(1,24),
    new THREE.ShaderMaterial({uniforms:u, vertexShader, fragmentShader}));
  scene.add(body);
  const shadow = new THREE.Mesh(new THREE.PlaneGeometry(3.5,.58),new THREE.ShaderMaterial({
    transparent:true, depthWrite:false, uniforms:{pulse:u.energy},
    vertexShader:`varying vec2 p; void main(){ p=uv*2.-1.;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.); }`,
    fragmentShader:`varying vec2 p; uniform float pulse;
      void main(){ float d=length(p);float a=pow(max(0.,1.-d),2.);
      gl_FragColor=vec4(.39,.31+.31*pulse,.98,.78*a+.22*exp(-pow(abs((d-.56)*20.),2.))); }`
  }));
  shadow.position.set(0,-1.08,-1.5);
  scene.add(shadow);
  const glass = new THREE.ShaderMaterial({
    transparent:true,depthWrite:false,
    vertexShader:`varying vec3 n;void main(){n=normalMatrix*normal;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}`,
    fragmentShader:`varying vec3 n;void main(){vec3 m=normalize(n);float f=1.-max(0.,m.z);
      float d=pow(max(0.,dot(m, normalize(vec3(-.5,.6,.8)))),36.);
      gl_FragColor=vec4(mix(vec3(.71,.5,1.),vec3(.49,1.,1.),.5-.5*m.y)+d,.18+f+d);}`
  });
  const ball = new THREE.SphereGeometry(1,22,14);
  const drops = [[-1.26,.45,.13],[1.18,.78,.082],[1.43,-.39,.115],[-1.43,-.35,.054],[1.39,.48,.036],[-.95,.9,.041]]
    .map(([x,y,r]) => {
      const bead=new THREE.Mesh(ball,glass);
      bead.scale.setScalar(r);
      scene.add(bead);
      return {x,y,bead};
    });
  const settings = {state:'idle', audioLevel:0, active:!window.NimmyCompanionBridge, motionEnabled:true, powerSave:false};
  let disposed=false, raf=0, previous=0, t=0, press=0, speed=0, pointer=null, last=0, target=0;
  const aim = new THREE.Vector2(), origin = new THREE.Vector2(), drag = new THREE.Vector2();
  let halfH=1.5, halfW=2;
  const spring = (name,value,rate) => {u[name].value += (value-u[name].value)*rate;};
  function draw(ms,force=false) {
    if(disposed) return;
    const moving = settings.motionEnabled && !settings.powerSave;
    const dt = Math.min(.042,Math.max(.001,(ms-previous)/1000));
    if(!force && ms-previous < (pointer==null ? 31 : 15)) return;
    previous=ms;
    if(moving)t+=dt;
    const rate = 1-Math.exp(-dt*13);
    if(moving) {
      speed+= (target-press)*340*dt;
      speed*= Math.exp(-dt*12);
      press+=speed*dt;
    } else {press=target*.45;speed=0;}
    u.pressure.value=THREE.MathUtils.clamp(press,-.38,1.22);
    u.lean.value.lerp(drag,moving ? rate : 1);
    u.gaze.value.lerp(aim,moving ? rate : 1);
    u.time.value=t;
    const listen=settings.state==='listening', think=settings.state==='thinking', speak=settings.state==='speaking';
    spring('energy',moving ? settings.audioLevel : 0,rate);
    spring('speech',Number(speak),moving ? rate : 1);
    spring('listening',Number(listen),moving ? rate : 1);
    spring('thinking',Number(think),moving ? rate : 1);
    u.blink.value = moving ? Math.min(1,Math.abs((t+1.8)%4.9-2.45)*10) : 1;
    body.rotation.y=.125*u.gaze.value.x+.056*Math.sin(t*1.12);
    body.rotation.z=.028*Math.sin(t*1.56)-.13*u.lean.value.x;
    body.position.y=-.10+.047*Math.sin(t*2.1)-.13*press+.058*u.energy.value;
    shadow.scale.x=1-.06*Math.sin(t*2.1)+.16*press;
    drops.forEach(({x,y,bead},i)=>{
      bead.position.set((x+.06*Math.sin(t*1.7+i)+.12*press*Math.sign(x))*Math.min(1,halfW/1.72),
        y+.078*Math.sin(t*(1.18+i*.18)+i)+.07*u.energy.value,Math.cos(i)*.7);
    });
    renderer.render(scene,camera);
  }
  function tick(ms) {
    raf=0;
    if(disposed || !settings.active || document.hidden) return;
    draw(ms);
    if(settings.motionEnabled && !settings.powerSave) raf=requestAnimationFrame(tick);
  }
  function refresh() {
    if(disposed || !settings.active || document.hidden) return;
    draw(performance.now(),true);
    if(!raf && settings.motionEnabled && !settings.powerSave) raf=requestAnimationFrame(tick);
  }
  function resize() {
    const w=Math.max(stage.clientWidth,1), h=Math.max(stage.clientHeight,1);
    halfH=Math.max(1.35,1.46*h/w);halfW=halfH*w/h;
    Object.assign(camera,{left:-halfW,right:halfW,top:halfH,bottom:-halfH});
    camera.updateProjectionMatrix();
    renderer.setPixelRatio(Math.min(window.devicePixelRatio||1,settings.powerSave ? 1 : 2,900/Math.max(w,h)));
    renderer.setSize(w,h,false);
    refresh();
  }
  function point(e) {
    const r=canvas.getBoundingClientRect();
    const p=new THREE.Vector2((2*(e.clientX-r.left)/r.width-1)*halfW,(1-2*(e.clientY-r.top)/r.height)*halfH-body.position.y);
    return p.clampLength(0,1.15);
  }
  function move(e) {
    if(e.pointerId!==pointer) return;
    const p=point(e);
    aim.copy(p);
    u.hand.value.copy(p);
    drag.copy(p).sub(origin).clampLength(0,1.2);
    if(!raf)refresh();
  }
  function release() {
    if(pointer!==null && performance.now()-last<130) speed+=8;
    pointer=null;target=0;drag.set(0,0);aim.set(0,0);
    if(!raf)refresh();
  }
  canvas.addEventListener('pointerdown',e=>{
    if(pointer!==null || !settings.active) return;
    canvas.setPointerCapture(e.pointerId);pointer=e.pointerId;last=performance.now();
    origin.copy(point(e));target=1;speed=3;move(e);
  });
  canvas.addEventListener('pointermove',move);
  for(const type of ['pointerup','pointercancel','lostpointercapture'])
    canvas.addEventListener(type,e=>{if(e.pointerId===pointer)release();});
  const observer=new ResizeObserver(resize);
  observer.observe(stage);
  document.addEventListener('visibilitychange',refresh);
  function dispose(){
    disposed=true;cancelAnimationFrame(raf);observer.disconnect();
    document.removeEventListener('visibilitychange',refresh);
    for(const m of [body,shadow]){m.geometry.dispose();m.material.dispose();}
    ball.dispose();glass.dispose();renderer.dispose();canvas.remove();
  }
  canvas.addEventListener('webglcontextlost',e=>{e.preventDefault();dispose();post('error');});
  renderer.debug.onShaderError=()=>{throw new Error('Unsupported shader');};
  window.NimmyCompanion={
    update(next) {
      const oldPower=settings.powerSave;
      Object.assign(settings,next);
      if(!settings.active){ cancelAnimationFrame(raf);raf=0;release();return; }
      if(oldPower!==settings.powerSave)resize();else refresh();
    },dispose
  };
  window.addEventListener('pagehide',dispose,{once:true});
  resize();
  draw(performance.now(),true);
  post('ready');
}

try { createScene(); } catch { post('error'); }
