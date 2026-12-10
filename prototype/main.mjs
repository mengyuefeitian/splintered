import { makeTriangles, projectOrientation, orientationError, isSolved,
  initialOrientation, identityRotation, interpolateRotation, dragRotation,
  multiplyRotation, axisRotation, rotateVector } from './geometry.mjs';
import { makeTextParticles, fireworkPosition, rocketPosition } from './fireworks.mjs';
const play = document.querySelector('#play');
const canvas = document.querySelector('#canvas');
const context = canvas.getContext('2d', { alpha: true });
const effects = document.querySelector('#effects');
const effectsContext = effects.getContext('2d');
const message = document.querySelector('#message');
const reveal = document.querySelector('#reveal');
const image = new Image();
image.src = '../assets/kaiyuan-tongbao.png';
const size = 640;
let source, triangles = [];
let orientation = initialOrientation();
let solved = false;
let completionStart = null;
let celebrationId = 0;
let uprightId = 0;
let pointer = null;
let renderQueued = false;
const hash = n => { const x = Math.sin(n * 127.1 + 4.7) * 43758.5453; return x - Math.floor(x); };
image.onload = () => {
  source = document.createElement('canvas'); source.width = source.height = size;
  const sx = source.getContext('2d', { willReadFrequently: true });
  sx.drawImage(image, 0, 0, size, size);
  const alpha = sx.getImageData(0, 0, size, size).data;
  const visible = (x, y) => alpha[(Math.min(639, Math.floor(y)) * size + Math.min(639, Math.floor(x))) * 4 + 3] > 25;
  triangles = makeTriangles(size, size, 21, triangle => {
    const cx = triangle.reduce((sum, v) => sum + v.x, 0) / 3;
    const cy = triangle.reduce((sum, v) => sum + v.y, 0) / 3;
    return visible(cx, cy) || triangle.some(v => visible(v.x, v.y));
  }).map((vertices, i) => ({ vertices: vertices.map(v => ({ ...v, z: (hash(i + 1) - .5) * 620 })), order: i }));
  requestRender();
};
function requestRender() { if (!renderQueued) { renderQueued = true; requestAnimationFrame(render); } }
function render() {
  renderQueued = false;
  const rect = play.getBoundingClientRect();
  const dpr = Math.min(devicePixelRatio || 1, 2);
  const w = Math.round(rect.width * dpr), h = Math.round(rect.height * dpr);
  if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
  context.clearRect(0, 0, w, h);
  if (!source) return;
  const scale = Math.min(w, h) * .78 / size;
  const offsetX = (w - size * scale) / 2, offsetY = (h - size * scale) / 2;
  context.setTransform(scale, 0, 0, scale, offsetX, offsetY);
  const sorted = triangles.map(t => {
    const center = t.vertices.reduce((sum, v) => ({ x:sum.x+v.x-size/2,
      y:sum.y+v.y-size/2, z:sum.z+v.z }), { x:0,y:0,z:0 });
    return { ...t, depth: rotateVector(orientation, center).z };
  }).sort((a,b) => a.depth - b.depth);
  for (const triangle of sorted) drawTriangle(triangle.vertices);
  context.setTransform(1,0,0,1,0,0);
  const error = orientationError(orientation);
  if (error >= .085) completionStart = null;
  else if (completionStart === null) completionStart = performance.now();
  if (!solved && completionStart !== null && isSolved(error, performance.now() - completionStart)) {
    solved = true;
    message.textContent = '拼合成功，正在展示…';
    animateUpright();
  } else if (!solved && completionStart !== null) {
    requestRender();
  }
}
function animateUpright() {
  const id = ++uprightId;
  const starting = orientation;
  const started = performance.now();
  const duration = window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 0 : 1700;
  function frame(now) {
    if (id !== uprightId) return;
    const progress = duration ? Math.min(1, (now - started) / duration) : 1;
    const eased = progress * progress * (3 - 2 * progress);
    orientation = interpolateRotation(starting, identityRotation(), eased);
    requestRender();
    if (progress < 1) requestAnimationFrame(frame);
    else {
      message.hidden = true;
      reveal.hidden = false;
      launchFireworks();
    }
  }
  requestAnimationFrame(frame);
}
function launchFireworks() {
  const id = ++celebrationId;
  if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  const rect = play.getBoundingClientRect();
  const dpr = Math.min(devicePixelRatio || 1, 2);
  effects.width = Math.round(rect.width * dpr);
  effects.height = Math.round(rect.height * dpr);
  const mask = document.createElement('canvas');
  const fontSize = Math.min(86, rect.width * .3);
  mask.width = Math.ceil(fontSize * 2.5);
  mask.height = Math.ceil(fontSize * 1.3);
  const maskContext = mask.getContext('2d', { willReadFrequently: true });
  maskContext.fillStyle = '#fff';
  maskContext.font = `bold ${fontSize}px "PingFang SC", system-ui, sans-serif`;
  maskContext.textAlign = 'center';
  maskContext.textBaseline = 'middle';
  maskContext.fillText('成功', mask.width / 2, mask.height / 2);
  const pixels = maskContext.getImageData(0, 0, mask.width, mask.height).data;
  const points = [];
  for (let y = 0; y < mask.height; y += 4) {
    for (let x = 0; x < mask.width; x += 4) {
      if (pixels[(y * mask.width + x) * 4 + 3] > 120) {
        points.push({ x: (rect.width - mask.width) / 2 + x, y: rect.height * .07 + y });
      }
    }
  }
  const particles = makeTextParticles(points, rect.width, rect.height);
  const burstY = rect.height * .2;
  const started = performance.now();
  function animate(now) {
    if (id !== celebrationId) return;
    const elapsed = now - started;
    effectsContext.clearRect(0, 0, effects.width, effects.height);
    effectsContext.setTransform(dpr, 0, 0, dpr, 0, 0);
    if (elapsed < 450) {
      const rocket = rocketPosition(elapsed, rect.width, rect.height);
      effectsContext.strokeStyle = '#ffca70';
      effectsContext.lineWidth = 3;
      effectsContext.shadowColor = '#ffe7a2';
      effectsContext.shadowBlur = 14;
      effectsContext.beginPath();
      effectsContext.moveTo(rocket.x, rocket.y + 42);
      effectsContext.lineTo(rocket.x, rocket.y);
      effectsContext.stroke();
      effectsContext.fillStyle = '#fff4c9';
      effectsContext.beginPath();
      effectsContext.arc(rocket.x, rocket.y, 4, 0, Math.PI * 2);
      effectsContext.fill();
    }
    for (const particle of particles) {
      const position = fireworkPosition(particle, elapsed, rect.width, burstY);
      if (position.alpha <= 0) continue;
      effectsContext.globalAlpha = position.alpha;
      effectsContext.fillStyle = particle.color;
      effectsContext.shadowColor = particle.color;
      effectsContext.shadowBlur = 9;
      effectsContext.beginPath();
      effectsContext.arc(position.x, position.y, particle.radius, 0, Math.PI * 2);
      effectsContext.fill();
    }
    effectsContext.globalAlpha = 1;
    effectsContext.shadowBlur = 0;
    if (elapsed < 3000) requestAnimationFrame(animate);
    else effectsContext.clearRect(0, 0, effects.width, effects.height);
  }
  requestAnimationFrame(animate);
}
function drawTriangle(vertices) {
  const [a,b,c] = vertices;
  const [p,q,r] = vertices.map(v => projectOrientation(solved ? { ...v, z:0 } : v,
    orientation,size,size));
  const denominator = (a.x - c.x) * (b.y - c.y) - (b.x - c.x) * (a.y - c.y);
  if (Math.abs(denominator) < 1e-8) return;
  const m11 = ((p.x-r.x)*(b.y-c.y)-(q.x-r.x)*(a.y-c.y))/denominator;
  const m21 = ((q.x-r.x)*(a.x-c.x)-(p.x-r.x)*(b.x-c.x))/denominator;
  const m12 = ((p.y-r.y)*(b.y-c.y)-(q.y-r.y)*(a.y-c.y))/denominator;
  const m22 = ((q.y-r.y)*(a.x-c.x)-(p.y-r.y)*(b.x-c.x))/denominator;
  const tx = r.x-m11*c.x-m21*c.y, ty = r.y-m12*c.x-m22*c.y;
  const minX=Math.max(0,Math.floor(Math.min(a.x,b.x,c.x))-1), minY=Math.max(0,Math.floor(Math.min(a.y,b.y,c.y))-1);
  const maxX=Math.min(size,Math.ceil(Math.max(a.x,b.x,c.x))+1), maxY=Math.min(size,Math.ceil(Math.max(a.y,b.y,c.y))+1);
  context.save();
  context.beginPath(); context.moveTo(p.x,p.y); context.lineTo(q.x,q.y); context.lineTo(r.x,r.y); context.closePath(); context.clip();
  context.transform(m11,m12,m21,m22,tx,ty);
  context.drawImage(source,minX,minY,maxX-minX,maxY-minY,minX,minY,maxX-minX,maxY-minY);
  context.restore();
}
play.addEventListener('pointerdown', e => { if (pointer || solved) return;
  play.setPointerCapture(e.pointerId); pointer = { id:e.pointerId, x:e.clientX,y:e.clientY }; });
play.addEventListener('pointermove', e => {
  if (!pointer || pointer.id !== e.pointerId || solved) return;
  const rect = play.getBoundingClientRect();
  orientation = dragRotation(orientation, pointer, { x:e.clientX,y:e.clientY },
    { x:rect.left+rect.width/2, y:rect.top+rect.height/2,
      radius:Math.hypot(rect.width,rect.height)/2 });
  pointer={id:e.pointerId,x:e.clientX,y:e.clientY}; requestRender();
});
play.addEventListener('pointerup', e => { if (pointer?.id === e.pointerId) pointer=null; });
play.addEventListener('pointercancel', e => { if (pointer?.id === e.pointerId) pointer=null; });
document.querySelector('#reset').addEventListener('click', () => { ++celebrationId; ++uprightId; effectsContext.clearRect(0,0,effects.width,effects.height); orientation=initialOrientation(); solved=false; completionStart=null; message.textContent='拖动画面，寻找完整的形状'; message.hidden=false; reveal.hidden=true; requestRender(); });
window.addEventListener('resize',requestRender);
window.addEventListener('keydown', e => { if (solved) return; const step=.045; let axis;
  if(e.key==='ArrowLeft')axis={x:0,y:-1,z:0}; else if(e.key==='ArrowRight')axis={x:0,y:1,z:0};
  else if(e.key==='ArrowUp')axis={x:-1,y:0,z:0}; else if(e.key==='ArrowDown')axis={x:1,y:0,z:0}; else return;
  orientation=multiplyRotation(axisRotation(axis,step),orientation); requestRender(); });
