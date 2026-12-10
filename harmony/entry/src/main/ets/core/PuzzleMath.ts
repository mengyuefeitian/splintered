export interface Quat { x: number; y: number; z: number; w: number }
export interface Vec3 { x: number; y: number; z: number }

export function identity(): Quat { return { x:0, y:0, z:0, w:1 }; }
export function normalized(q: Quat): Quat {
  const d = Math.hypot(q.x,q.y,q.z,q.w);
  return { x:q.x/d,y:q.y/d,z:q.z/d,w:q.w/d };
}
export function parsePose(value: string): Quat | null {
  try {
    const q = JSON.parse(value) as Quat;
    if (!Number.isFinite(q.x) || !Number.isFinite(q.y) ||
      !Number.isFinite(q.z) || !Number.isFinite(q.w)) return null;
    if (Math.hypot(q.x,q.y,q.z,q.w) < 1e-8) return null;
    return normalized(q);
  } catch (_) { return null; }
}
export function multiply(a: Quat,b: Quat): Quat {
  return normalized({
    w:a.w*b.w-a.x*b.x-a.y*b.y-a.z*b.z,
    x:a.w*b.x+a.x*b.w+a.y*b.z-a.z*b.y,
    y:a.w*b.y-a.x*b.z+a.y*b.w+a.z*b.x,
    z:a.w*b.z+a.x*b.y-a.y*b.x+a.z*b.w
  });
}
export function axisAngle(x: number,y: number,z: number,angle: number): Quat {
  const d=Math.hypot(x,y,z);
  const s=Math.sin(angle/2)/d;
  return {x:x*s,y:y*s,z:z*s,w:Math.cos(angle/2)};
}
// The tilt away from the camera-facing normal is independent of screen roll.
export function frontTilt(current: Quat): number {
  return 2 * Math.atan2(Math.hypot(current.x, current.y), Math.hypot(current.z, current.w));
}

export function frontPoseWithRoll(current: Quat): Quat {
  const length = Math.hypot(current.z, current.w);
  if (length < 1e-8) return identity();
  return { x: 0, y: 0, z: current.z / length, w: current.w / length };
}

export function angleToTargets(current: Quat, targets: Quat[]): number {
  let best=Math.PI;
  for(const target of targets) {
    const dot=Math.abs(current.x*target.x+current.y*target.y+current.z*target.z+current.w*target.w);
    best=Math.min(best,2*Math.acos(Math.min(1,dot)));
  }
  return best;
}
export function interpolate(from: Quat, to: Quat, progress: number): Quat {
  const t = Math.max(0,Math.min(1,progress));
  let target = to;
  let dot = from.x*to.x+from.y*to.y+from.z*to.z+from.w*to.w;
  if (dot < 0) {
    target = {x:-to.x,y:-to.y,z:-to.z,w:-to.w};
    dot = -dot;
  }
  if (dot > .9995) return normalized({
    x:from.x+(target.x-from.x)*t,y:from.y+(target.y-from.y)*t,
    z:from.z+(target.z-from.z)*t,w:from.w+(target.w-from.w)*t
  });
  const theta = Math.acos(Math.min(1,dot));
  const a = Math.sin((1-t)*theta)/Math.sin(theta);
  const b = Math.sin(t*theta)/Math.sin(theta);
  return normalized({x:from.x*a+target.x*b,y:from.y*a+target.y*b,
    z:from.z*a+target.z*b,w:from.w*a+target.w*b});
}
function sphere(x: number,y: number,radius: number): Vec3 {
  const a=x/radius,b=-y/radius,d=a*a+b*b;
  if(d>1) { const scale=1/Math.sqrt(d); return {x:a*scale,y:b*scale,z:0}; }
  return {x:a,y:b,z:Math.sqrt(1-d)};
}
export function drag(current: Quat,fromX: number,fromY: number,toX: number,toY: number,radius: number): Quat {
  const a=sphere(fromX,fromY,radius),b=sphere(toX,toY,radius);
  const cross={x:a.y*b.z-a.z*b.y,y:a.z*b.x-a.x*b.z,z:a.x*b.y-a.y*b.x};
  const d=Math.hypot(cross.x,cross.y,cross.z);
  const dot=a.x*b.x+a.y*b.y+a.z*b.z;
  if(d<1e-8) {
    if(dot>0) return current;
    const axis=Math.abs(a.x)<.9 ? {x:0,y:-a.z,z:a.y} : {x:-a.y,y:a.x,z:0};
    return multiply(axisAngle(axis.x,axis.y,axis.z,Math.PI),current);
  }
  return multiply(axisAngle(cross.x,cross.y,cross.z,Math.atan2(d,dot)),current);
}
export function screenRollDelta(currentAngle: number, previousAngle: number): number {
  return previousAngle - currentAngle;
}
export function initialRotation(): Quat {
  const direction=Math.random()*Math.PI*2;
  const tilt=1.1+Math.random()*.9;
  const spin=Math.random()*Math.PI*2;
  return multiply(axisAngle(0,0,1,spin),axisAngle(Math.cos(direction),Math.sin(direction),0,tilt));
}
