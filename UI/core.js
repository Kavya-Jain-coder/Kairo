'use strict';
/* The core: ~15k particles that morph between four shapes, plus an instrument bezel.
   Shape says what Kairo is doing, colour says who has the floor (amber = you, ice = Kairo).
   Every gauge on the bezel shows a real reading. */
const Core = (() => {
  const COUNT = 15000, HALO = 1500, BANDS = 32;

  const NOISE = `
  vec3 m3(vec3 x){return x-floor(x*(1./289.))*289.;} vec4 m4(vec4 x){return x-floor(x*(1./289.))*289.;}
  vec4 pm(vec4 x){return m4(((x*34.)+1.)*x);}
  float sn(vec3 v){const vec2 C=vec2(1./6.,1./3.);vec3 i=floor(v+dot(v,C.yyy));vec3 x0=v-i+dot(i,C.xxx);
    vec3 g=step(x0.yzx,x0.xyz);vec3 l=1.-g;vec3 i1=min(g,l.zxy);vec3 i2=max(g,l.zxy);
    vec3 x1=x0-i1+C.xxx;vec3 x2=x0-i2+C.yyy;vec3 x3=x0-.5;i=m3(i);
    vec4 p=pm(pm(pm(i.z+vec4(0.,i1.z,i2.z,1.))+i.y+vec4(0.,i1.y,i2.y,1.))+i.x+vec4(0.,i1.x,i2.x,1.));
    vec4 j=p-49.*floor(p*(1./49.));vec4 x_=floor(j*(1./7.));vec4 y_=floor(j-7.*x_);
    vec4 x=x_*(2./7.)+(.5/7.)-1.;vec4 y=y_*(2./7.)+(.5/7.)-1.;vec4 h=1.-abs(x)-abs(y);
    vec4 b0=vec4(x.xy,y.xy);vec4 b1=vec4(x.zw,y.zw);vec4 s0=floor(b0)*2.+1.;vec4 s1=floor(b1)*2.+1.;
    vec4 sh=-step(h,vec4(0.));vec4 a0=b0.xzyw+s0.xzyw*sh.xxyy;vec4 a1=b1.xzyw+s1.xzyw*sh.zzww;
    vec3 p0=vec3(a0.xy,h.x);vec3 p1=vec3(a0.zw,h.y);vec3 p2=vec3(a1.xy,h.z);vec3 p3=vec3(a1.zw,h.w);
    vec4 n=1.79284291400159-.85373472095314*vec4(dot(p0,p0),dot(p1,p1),dot(p2,p2),dot(p3,p3));
    p0*=n.x;p1*=n.y;p2*=n.z;p3*=n.w;
    vec4 m=max(.6-vec4(dot(x0,x0),dot(x1,x1),dot(x2,x2),dot(x3,x3)),0.);m=m*m;
    return 42.*dot(m*m,vec4(dot(p0,x0),dot(p1,x1),dot(p2,x2),dot(p3,x3)));}`;

  const PALETTE = `
  vec3 tint(float h,float warm,float red){
    vec3 ice=mix(vec3(.22,.34,.91),mix(vec3(.36,.82,1.),vec3(.81,.98,1.),smoothstep(.55,1.,h)),smoothstep(0.,.62,h));
    vec3 amb=mix(vec3(.84,.27,.04),mix(vec3(1.,.58,.18),vec3(1.,.83,.52),smoothstep(.55,1.,h)),smoothstep(0.,.62,h));
    vec3 al=mix(vec3(.60,.07,.05),vec3(1.,.46,.36),h);
    return mix(mix(ice,amb,warm),al,red);}`;

  const VS = `#version 300 es
  precision highp float;
  layout(location=0) in vec4 s;
  uniform float T,DPR,LVL,WARM,RED,HOT,BOOT,N,GLOW,SPIN,R,SZ; uniform vec4 W; uniform vec2 RES,C,TILT; uniform float B[${BANDS}];
  out vec4 col; ${NOISE} ${PALETTE}
  const float PI=3.14159265;
  mat2 rot(float a){float c=cos(a),d=sin(a);return mat2(c,-d,d,c);}
  void main(){
    float id=float(gl_VertexID);
    // idle / speaking: a breathing sphere whose latitudes carry the voice spectrum
    float y=1.-2.*(id+.5)/N, rr=sqrt(max(0.,1.-y*y)), a=2.39996323*id;
    vec3 d=vec3(rr*cos(a),y,rr*sin(a));
    d.xz=rot(SPIN)*d.xz;
    float n1=sn(d*1.35+vec3(0.,T*.16,0.)), n2=sn(d*3.6-vec3(T*.32,0.,T*.1));
    float v=B[int(abs(y)*22.)];
    float dust=step(.90,s.w);
    float r1=.84+n1*.085+n2*.028+v*.34*(.55+.45*n2)+sin(y*15.-T*9.)*LVL*.035;
    r1=mix(r1,.92+s.x*.42+n1*.05,dust);
    vec3 p1=d*r1; float h1=.34+n1*.38+v*.9+n2*.14; float a1=mix(1.,.45,dust);
    // listening: an iris. Your voice pushes the rim out and is drawn into the centre
    float th=s.x*2.*PI, k=abs(fract(s.x+.25)*2.-1.);
    float v2=B[int(k*float(${BANDS-1}))];
    float inflow=step(.78,s.w), f2=fract(s.z-T*.26);
    float rim=.90+(s.y-.5)*(s.y-.5)*(s.y-.5)*.55+v2*.50*s.y*s.y;
    float r2=mix(rim,mix(.10,1.20,f2),inflow);
    vec3 p2=vec3(cos(th+inflow*(1.-f2)*.9)*r2,sin(th+inflow*(1.-f2)*.9)*r2,(s.z-.5)*.10*(1.-inflow));
    float h2=mix(.42+v2*.9+s.y*.18,.36+.5*(1.-f2),inflow);
    float a2=mix(1.,smoothstep(1.,.75,f2)*smoothstep(0.,.3,f2)*(.35+LVL*1.4),inflow);
    // thinking: matter spiralling into an accretion disk
    float f3=fract(s.x-T*.075), r3=.13+1.02*f3;
    float arm=floor(s.y*3.)*2.0944+(s.z-.5)*(s.z-.5)*(s.z>.5?1.:-1.)*4.6*(1.25-r3*.7);
    float a3=arm+2.5*log(r3)-T*1.7;
    vec3 p3=vec3(cos(a3)*r3,(s.w-.5)*.13*(.35+r3)*(1.-smoothstep(.0,1.,abs(s.w-.5))),sin(a3)*r3);
    p3.yz=rot(-1.02)*p3.yz; p3.xy=rot(.22)*p3.xy;
    float h3=1.02-r3*.72, al3=smoothstep(0.,.08,f3)*smoothstep(1.,.72,f3)*1.15;
    // working: a surveyed globe on Earth's own 23.4 degree tilt
    float lat,lon;
    if(s.y<.40){lat=((floor(s.x*9.)+.5)/9.-.5)*PI;lon=s.z*2.*PI;}
    else if(s.y<.82){lon=floor(s.x*18.)/18.*2.*PI;lat=asin(s.z*2.-1.);}
    else{lat=asin(s.z*2.-1.);lon=s.x*2.*PI;}
    lon+=T*.55; vec3 p4=.90*vec3(cos(lat)*cos(lon),sin(lat),cos(lat)*sin(lon));
    float sweep=exp(-pow((p4.y-.95*sin(T*1.7))*7.,2.)); p4*=1.+sweep*.035; p4.xy=rot(.409)*p4.xy;
    float h4=.36+sweep*.75; float a4=s.y<.82?.95:.35;
    // each particle leaves and arrives on its own schedule, so shapes dissolve into each other
    vec4 w=pow(W+1e-4,vec4(mix(.65,2.7,s.z))); w/=w.x+w.y+w.z+w.w;
    vec3 p=p1*w.x+p2*w.y+p3*w.z+p4*w.w; float h=h1*w.x+h2*w.y+h3*w.z+h4*w.w; float al=a1*w.x+a2*w.y+al3*w.z+a4*w.w;
    float b=smoothstep(s.w*.45,s.w*.45+.55,BOOT); p*=b*(1.+(1.-b)*.8*s.x);
    p.xz=rot(TILT.x)*p.xz; p.yz=rot(TILT.y)*p.yz;
    float q=3.5/(3.5-p.z);
    vec2 px=C+vec2(p.x,p.y)*q*R;
    gl_Position=vec4(px/RES*2.-1.,0.,1.);
    float dep=smoothstep(-1.05,1.05,p.z);
    float face=mix(mix(.13,1.,dep),.85,w.y);
    float size=(.95+1.65*s.y*s.y)*q*SZ*(1.+LVL*.35);
    gl_PointSize=DPR*mix(size,size*15.,GLOW);
    // A cool rim follows the sphere's actual surface. Keep listening amber and errors red.
    float crest=smoothstep(.16,.79,p.y-.38*p.x+n1*.5);
    vec3 colour=tint(clamp(h*HOT+dep*.14,0.,1.),WARM,RED);
    vec3 rimColour=mix(vec3(.56,.36,1.),vec3(.35,1.,.98),crest);
    colour=mix(colour,rimColour,(1.-WARM)*(1.-RED)*W.x*(.38+.45*abs(p.x)));
    col=vec4(colour,al*face*b*mix(1.05+.30*smoothstep(.5,1.,h),.047,GLOW));
  }`;
  const FS = `#version 300 es
  precision highp float; in vec4 col; out vec4 o;
  void main(){float d=length(gl_PointCoord-.5)*2.;float a=smoothstep(1.,.12,d);a*=a;o=vec4(col.rgb*col.a*a,col.a*a);}`;

  const VQ = `#version 300 es
  precision highp float; uniform vec2 RES,C; uniform float R; out vec2 u;
  void main(){vec2 q=vec2(float(gl_VertexID&1),float(gl_VertexID>>1))*2.-1.;u=q*1.9;gl_Position=vec4((C+u*R)/RES*2.-1.,0.,1.);}`;
  const FQ = `#version 300 es
  precision highp float; in vec2 u; out vec4 o; uniform float T,LVL,WARM,RED,BOOT,HOT; uniform vec4 W; ${NOISE} ${PALETTE}
  void main(){
    float r=length(u); if(r>1.88) discard;
    float quiet=W.y*.55+W.w*.6;                                  // iris and globe keep an open centre
    float heart=exp(-r*r*mix(34.,70.,W.z))*(.62+LVL*1.1+W.z*.9)*(1.-quiet*.7);
    float air=exp(-r*r*2.6)*(.105+LVL*.10+W.z*.05);
    float n=sn(vec3(u*2.6,T*.28))+.5*sn(vec3(u*5.4+3.,T*.42));
    float fil=pow(max(0.,1.-abs(n)),10.)*smoothstep(.66,.08,r)*(.30+LVL*.55)*(1.-quiet)*(1.-W.z*.85);
    float ring=smoothstep(.010,0.,abs(r-.285-LVL*.05))*.34*(1.-W.z)*(1.-W.w);
    float ridge=exp(-abs(r-.79-n*.064)*24.)*.24*W.x;
    float i=(heart+air+fil+ring*.45+ridge)*BOOT;
    vec3 c=mix(tint(clamp(.30+heart*1.2+fil*.55+ring*.8,0.,1.),WARM,RED),vec3(1.),smoothstep(.55,1.5,heart)*.8);
    vec3 sky=mix(vec3(.48,.27,1.),vec3(.12,.93,1.),smoothstep(-.78,.78,u.y-u.x*.48+n*.27));
    c=mix(c,sky,smoothstep(.05,.60,r)*W.x*(1.-WARM)*(1.-RED)*.90);
    vec3 e=1.-exp(-c*i*1.25); o=vec4(e,max(e.r,max(e.g,e.b))*.55);
  }`;

  const VA = `#version 300 es
  void main(){vec2 q=vec2(float((gl_VertexID<<1)&2),float(gl_VertexID&2));gl_Position=vec4(q*2.-1.,0.,1.);}`;
  const FA = `#version 300 es
  precision highp float; out vec4 o; uniform vec2 RES,C; uniform float R,WARM,RED,BOOT,LVL; ${PALETTE}
  float hash(vec2 p){vec3 q=fract(vec3(p.xyx)*.1031);q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);}
  void main(){float d=length((gl_FragCoord.xy-C)/vec2(1.25,1.))/R;
    float g=(exp(-d*d*.34)*.075+exp(-d*d*.06)*.048)*(1.+LVL*.5)*BOOT; vec3 c=tint(.42,WARM,RED)*g;
    vec2 pos=(gl_FragCoord.xy-C)/R;
    c+=vec3(.038,.014,.076)*exp(-dot(pos-vec2(.82,-.9),pos-vec2(.82,-.9))*.34);
    c+=vec3(.006,.038,.05)*exp(-dot(pos+vec2(.6,-1.),pos+vec2(.6,-1.))*.41);
    c+=(hash(gl_FragCoord.xy)+hash(gl_FragCoord.xy+71.7)-1.)/255.; o=vec4(max(vec3(.027,.037,.072)+c,0.),1.);}`;

  const MODES = { // sphere, iris, disk, globe
    idle:      { w: [1, 0, 0, 0], warm: 0,   spin: .10, hot: .80, turn: .12 },
    listening: { w: [0, 1, 0, 0], warm: 1,   spin: .10, hot: .95, turn: .30 },
    thinking:  { w: [0, 0, 1, 0], warm: 0,   spin: .30, hot: 1.0, turn: 1.5 },
    working:   { w: [0, 0, 0, 1], warm: 0,   spin: .30, hot: 1.0, turn: .80 },
    speaking:  { w: [1, 0, 0, 0], warm: 0,   spin: .26, hot: 1.05, turn: .35 },
    waiting:   { w: [0, 1, 0, 0], warm: 1,   spin: .10, hot: .80, turn: .10 },
    error:     { w: [1, 0, 0, 0], warm: 0,   spin: .05, hot: .75, turn: .05, red: 1 }
  };

  let gl, cv, bz, bx, pP, pQ, pA, uP, uQ, uA, vao, dpr = 1, vw = 0, vh = 0, mode = 'idle', away = false;
  const cur = { w: [1, 0, 0, 0], warm: 0, red: 0, spin: 0, spinV: .1, hot: .8, turn: 0, turnV: .1, lvl: 0, boot: 0 };
  const at = { x: 0, y: 0, r: 100, init: false }, to = { x: 0, y: 0, r: 100 };
  const bands = new Float32Array(BANDS), bandT = new Float32Array(BANDS); let lvlT = 0;
  const tilt = { x: 0, y: 0, tx: 0, ty: 0 };
  const gauge = { cpu: 0, mem: 0, pwr: 0 }, gaugeT = { cpu: 0, mem: 0, pwr: 0 }; let charging = false;
  let lead = null, leadK = 0, t0 = performance.now(), last = t0, booting = false, calm = false, saving = false, running = false, failed = false, slowUntil = 0;

  function prog(v, f) {
    const p = gl.createProgram();
    for (const [t, s] of [[gl.VERTEX_SHADER, v], [gl.FRAGMENT_SHADER, f]]) {
      const o = gl.createShader(t); gl.shaderSource(o, s); gl.compileShader(o);
      if (!gl.getShaderParameter(o, gl.COMPILE_STATUS)) throw new Error('shader: ' + gl.getShaderInfoLog(o));
      gl.attachShader(p, o);
    }
    gl.linkProgram(p);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error('link: ' + gl.getProgramInfoLog(p));
    const u = {}; for (let i = 0, n = gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS); i < n; i++) { const a = gl.getActiveUniform(p, i); u[a.name.replace('[0]', '')] = gl.getUniformLocation(p, a.name); }
    return [p, u];
  }

  function init(canvas, bezel) {
    cv = canvas; bz = bezel; bx = bz.getContext('2d');
    try {
      gl = cv.getContext('webgl2', { alpha: false, antialias: false, powerPreference: 'low-power' });
      if (!gl) throw new Error('WebGL2 unavailable');
      [pP, uP] = prog(VS, FS); [pQ, uQ] = prog(VQ, FQ); [pA, uA] = prog(VA, FA);
      const seed = new Float32Array(COUNT * 4); let x = 88172645; // fixed seed: same core every launch
      for (let i = 0; i < seed.length; i++) { x ^= x << 13; x ^= x >>> 17; x ^= x << 5; seed[i] = (x >>> 0) / 4294967296; }
      vao = gl.createVertexArray(); gl.bindVertexArray(vao);
      gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer()); gl.bufferData(gl.ARRAY_BUFFER, seed, gl.STATIC_DRAW);
      gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 4, gl.FLOAT, false, 0, 0);
      gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE);
      cv.onwebglcontextlost = e => {
        e.preventDefault();
        failed = true;
        document.body.classList.add('no-webgl');
      };
      cv.onwebglcontextrestored = () => { failed = false; init(cv, bz); };
    } catch (e) { failed = true; console.error(e.message); }
    document.body.classList.toggle('no-webgl', failed);
    calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
    if (!running) addEventListener('pointermove', e => { tilt.tx = (e.clientX / innerWidth - .5) * .34; tilt.ty = (e.clientY / innerHeight - .5) * .26; });
    size();
    if (!running) { running = true; again(); }
  }

  function size() {
    dpr = Math.min(devicePixelRatio || 1, 2); vw = innerWidth; vh = innerHeight;
    for (const c of [cv, bz]) { c.width = Math.round(vw * dpr); c.height = Math.round(vh * dpr); }
  }

  const ease = (a, b, k, dt) => a + (b - a) * (1 - Math.exp(-k * dt));

  // Throttle only settled, idle frames. Commands wake the frame loop immediately.
  function idleDelay() {
    if (calm) return 980;
    if (saving) return away ? 480 : 180;
    return away ? 110 : 20;
  }
  let raf = 0, nap = 0;
  const again = () => { nap = 0; raf = requestAnimationFrame(frame); };
  const wake = () => { if (nap) { clearTimeout(nap); again(); } };

  function frame(now) {
    raf = 0; if (!running) return;
    if (mode === 'idle' && now > slowUntil) nap = setTimeout(again, idleDelay()); else again();
    const dt = Math.min(.05, (now - last) / 1000); last = now;
    const T = (now - t0) / 1000 * (calm ? .25 : 1), m = MODES[mode] || MODES.idle;
    if (cv.width !== Math.round(innerWidth * dpr) || cv.height !== Math.round(innerHeight * dpr)) size();
    if (booting) cur.boot = Math.min(1, cur.boot + dt / 1.5);
    for (let i = 0; i < 4; i++) cur.w[i] = ease(cur.w[i], m.w[i], 3.6, dt);
    // Your words stay warm while they are being thought about, then cool into the answer.
    cur.warm = ease(cur.warm, m.warm, mode === 'thinking' ? 1.1 : 4.5, dt);
    cur.red = ease(cur.red, m.red || 0, 4, dt); cur.hot = ease(cur.hot, m.hot, 3, dt);
    cur.spinV = ease(cur.spinV, m.spin, 2, dt); cur.spin += cur.spinV * dt * (calm ? .3 : 1);
    cur.turnV = ease(cur.turnV, m.turn, 2, dt); cur.turn += cur.turnV * dt * (calm ? .2 : 1);
    cur.lvl = ease(cur.lvl, lvlT, lvlT > cur.lvl ? 26 : 9, dt);
    for (let i = 0; i < BANDS; i++) bands[i] = ease(bands[i], bandT[i], bandT[i] > bands[i] ? 30 : 10, dt);
    lvlT *= Math.exp(-6 * dt); for (let i = 0; i < BANDS; i++) bandT[i] *= Math.exp(-6 * dt); // no signal, no motion
    tilt.x = ease(tilt.x, tilt.tx, 3, dt); tilt.y = ease(tilt.y, tilt.ty, 3, dt);
    for (const k in gauge) gauge[k] = ease(gauge[k], gaugeT[k], 3, dt);
    if (!at.init) { Object.assign(at, to, { init: true }); } else { at.x = ease(at.x, to.x, 5.2, dt); at.y = ease(at.y, to.y, 5.2, dt); at.r = ease(at.r, to.r, 5.2, dt); }
    leadK = ease(leadK, lead ? 1 : 0, lead ? 4 : 10, dt);
    if (!failed) draw(T);
    drawBezel();
  }

  function draw(T) {
    const W = cv.width, H = cv.height, cx = at.x * dpr, cy = H - at.y * dpr, R = at.r * dpr;
    gl.viewport(0, 0, W, H); gl.clearColor(0, 0, 0, 1); gl.clear(gl.COLOR_BUFFER_BIT); gl.bindVertexArray(vao);
    const common = (u) => {
      gl.uniform1f(u.T, T); gl.uniform1f(u.LVL, cur.lvl); gl.uniform1f(u.WARM, cur.warm); gl.uniform1f(u.RED, cur.red); gl.uniform1f(u.HOT, cur.hot);
      gl.uniform1f(u.BOOT, cur.boot); gl.uniform1f(u.R, R); gl.uniform2f(u.RES, W, H); gl.uniform2f(u.C, cx, cy); gl.uniform4fv(u.W, cur.w);
    };
    gl.useProgram(pA); common(uA); gl.drawArrays(gl.TRIANGLES, 0, 3);
    gl.useProgram(pQ); common(uQ); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    gl.useProgram(pP); common(uP); gl.uniform1f(uP.DPR, dpr); gl.uniform1f(uP.SPIN, cur.spin); gl.uniform2f(uP.TILT, tilt.x, tilt.y); gl.uniform1fv(uP.B, bands);
    gl.uniform1f(uP.SZ, Math.max(.62, Math.min(1.12, at.r / 170)));
    gl.uniform1f(uP.GLOW, 1); gl.uniform1f(uP.N, HALO); gl.drawArrays(gl.POINTS, 0, HALO);
    gl.uniform1f(uP.GLOW, 0); gl.uniform1f(uP.N, COUNT); gl.drawArrays(gl.POINTS, 0, COUNT);
  }

  const TAU = Math.PI * 2, rad = d => d * Math.PI / 180;
  function live(a) { // same blend as the shader, for the 2D layer
    const mix = (p, q, k) => p + (q - p) * k, w = cur.warm, r = cur.red;
    const channel = (cool, warm, alert) => Math.trunc(mix(mix(cool, warm, w), alert, r));
    return `rgba(${channel(150, 255, 255)},${channel(214, 190, 110)},${channel(255, 118, 90)},${a})`;
  }
  function arc(r, a, b, w, style) { bx.beginPath(); bx.arc(at.x, at.y, r, a, b); bx.lineWidth = w; bx.strokeStyle = style; bx.stroke(); }
  function curved(txt, r, mid, flip, style) {
    bx.fillStyle = style; const step = 7.1 / r, n = txt.length; let a = mid - (flip ? -1 : 1) * step * (n - 1) / 2;
    for (const ch of txt) { bx.save(); bx.translate(at.x + Math.cos(a) * r, at.y + Math.sin(a) * r); bx.rotate(a + (flip ? -Math.PI / 2 : Math.PI / 2)); bx.fillText(ch, 0, 0); bx.restore(); a += flip ? -step : step; }
  }

  function drawBezel() {
    bx.setTransform(dpr, 0, 0, dpr, 0, 0); bx.clearRect(0, 0, vw, vh);
    const R = at.r, b = cur.boot, small = R < 92; if (b <= .02) return;
    const sweep = Math.min(1, b * 1.25);
    bx.lineCap = 'butt';
    // seconds: the current minute fills the ring clockwise from the top
    const d = new Date(), sec = d.getSeconds() + d.getMilliseconds() / 1000;
    if (!small) for (let i = 0; i < 60; i++) {
      if (i / 60 > sweep) break;
      const a = i / 60 * TAU - Math.PI / 2, five = i % 5 === 0, r0 = R * 1.50, r1 = r0 + (five ? 8 : 4.5), age = sec - i;
      const lit = age >= 0 ? .34 + .56 * Math.exp(-age * .55) : .13;
      bx.beginPath(); bx.moveTo(at.x + Math.cos(a) * r0, at.y + Math.sin(a) * r0); bx.lineTo(at.x + Math.cos(a) * r1, at.y + Math.sin(a) * r1);
      bx.lineWidth = five ? 1.4 : 1; bx.strokeStyle = live(lit); bx.stroke();
    }
    // three gauges: processor left, memory right, battery below
    const g = [['cpu', 152, 208, 'CPU', false], ['mem', 28, -28, 'MEM', false], ['pwr', 118, 62, charging ? 'PWR +' : 'PWR', true]], gr = R * 1.355;
    bx.font = '500 9.5px ui-monospace, "SF Mono", Menlo, monospace'; bx.textAlign = 'center'; bx.textBaseline = 'middle';
    for (const [k, from, end, name, flip] of g) {
      const A = rad(from), Z = rad(end), v = Math.max(0, Math.min(1, gauge[k])) * sweep, mid = A + (Z - A) * v, ccw = Z < A;
      const hot = k === 'pwr' ? v < .15 && !charging : v > .88;
      const seg = (p, q, w, s) => { bx.beginPath(); bx.arc(at.x, at.y, gr, p, q, ccw); bx.lineWidth = w; bx.strokeStyle = s; bx.stroke(); };
      seg(A, A + (Z - A) * sweep, 1, live(.18)); seg(A, mid, small ? 1.5 : 2.5, hot ? 'rgba(255,150,92,.95)' : live(.82));
      if (!small && b > .7) curved(`${name} ${Math.round(gauge[k] * 100)}`, gr + 13, (A + Z) / 2, flip, hot ? 'rgba(255,170,115,.95)' : live(.68 * (b - .7) / .3));
    }
    // two counter-rotating brackets: the busier Kairo is, the faster they turn
    const t = cur.turn;
    arc(R * 1.235, t, t + rad(64) * sweep, 1, live(.44)); arc(R * 1.235, t + Math.PI, t + Math.PI + rad(64) * sweep, 1, live(.44));
    arc(R * 1.19, -t * .7, -t * .7 + rad(22) * sweep, 2.2, live(.56)); arc(R * 1.19, -t * .7 + TAU / 3, -t * .7 + TAU / 3 + rad(22) * sweep, 2.2, live(.30)); arc(R * 1.19, -t * .7 + TAU / 1.5, -t * .7 + TAU / 1.5 + rad(22) * sweep, 2.2, live(.30));
    // leader line that ties an on-screen answer back to the core
    if (lead && leadK > .01) {
      const a = rad(-38), x0 = at.x + Math.cos(a) * R * 1.60, y0 = at.y + Math.sin(a) * R * 1.60, x2 = lead.x, y2 = lead.y, x1 = Math.max(x0 + 6, Math.min(x2 - 24, x0 + Math.abs(y0 - y2)));
      const L1 = Math.hypot(x1 - x0, y2 - y0), L2 = Math.max(0, x2 - x1), go = (L1 + L2) * leadK;
      bx.beginPath(); bx.moveTo(x0, y0); const k1 = Math.min(1, go / L1); bx.lineTo(x0 + (x1 - x0) * k1, y0 + (y2 - y0) * k1);
      if (go > L1) bx.lineTo(x1 + (go - L1), y2);
      bx.lineWidth = 1; bx.strokeStyle = live(.42 * leadK); bx.stroke();
      bx.beginPath(); bx.arc(x0, y0, 2, 0, TAU); bx.fillStyle = live(.9 * leadK); bx.fill();
    }
  }

  return {
    init, MODES,
    boot() { booting = true; slowUntil = performance.now() + 4000; wake(); },
    place(x, y, r, snap) { to.x = x; to.y = y; to.r = r; if (snap) at.init = false; slowUntil = performance.now() + 2500; wake(); },
    leader(p) { lead = p; if (!p) leadK = Math.min(leadK, .6); },
    mode(m) { if (MODES[m]) { mode = m; slowUntil = performance.now() + 2500; wake(); } },
    audio(l, b) { lvlT = l; if (b) for (let i = 0; i < BANDS; i++) bandT[i] = b[i] || 0; },
    gauges(g) { Object.assign(gaugeT, { cpu: g.cpu, mem: g.mem, pwr: g.pwr }); charging = g.charging; },
    power(on) { saving = on; wake(); },
    rest(on) { away = on; if (!on) wake(); },
    pause(p) { cancelAnimationFrame(raf); clearTimeout(nap); raf = nap = 0; running = !p; if (running) { last = performance.now(); again(); } },
    get ok() { return !failed; }
  };
})();
