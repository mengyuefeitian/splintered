export function makeTriangles(width, height, cells, include) {
  const triangles = [];
  const stepX = width / cells;
  const stepY = height / cells;
  const point = (x, y) => ({ x, y, z: 0 });
  for (let row = 0; row < cells; row++) {
    for (let col = 0; col < cells; col++) {
      const x = col * stepX;
      const y = row * stepY;
      const a = point(x, y);
      const b = point(x + stepX, y);
      const c = point(x, y + stepY);
      const d = point(x + stepX, y + stepY);
      const pair = (row + col) % 2 ? [[a, b, c], [b, d, c]] : [[a, b, d], [a, d, c]];
      for (const triangle of pair) {
        if (include(triangle)) triangles.push(triangle);
      }
    }
  }
  return triangles;
}

export function project(point, yaw, pitch, width, height, roll = 0) {
  const x = point.x - width / 2;
  const y = point.y - height / 2;
  const cy = Math.cos(yaw), sy = Math.sin(yaw);
  const cp = Math.cos(pitch), sp = Math.sin(pitch);
  const rotatedX = x * cy + point.z * sy;
  const rotatedZ = -x * sy + point.z * cy;
  const rotatedY = y * cp - rotatedZ * sp;
  const cr = Math.cos(roll), sr = Math.sin(roll);
  return { x: rotatedX * cr - rotatedY * sr + width / 2,
    y: rotatedX * sr + rotatedY * cr + height / 2 };
}

export function uprightAngle(angle, progress) {
  const shortest = Math.atan2(Math.sin(angle), Math.cos(angle));
  return shortest * (1 - Math.min(1, Math.max(0, progress)));
}

export function alignmentError(yaw, pitch) {
  const wrapped = angle => Math.atan2(Math.sin(angle), Math.cos(angle));
  return Math.hypot(wrapped(yaw), wrapped(pitch));
}

export function isSolved(error, millisecondsInPosition) {
  return error < 0.085 && millisecondsInPosition >= 300;
}

export function chooseInitialAngles(random = Math.random) {
  const yaw = 1.6 + random() * 0.65;
  const pitch = 0.9 + random() * 0.4;
  return {
    yaw: yaw * (random() < 0.5 ? -1 : 1),
    pitch: pitch * (random() < 0.5 ? -1 : 1),
    roll: (random() * 2 - 1) * Math.PI,
  };
}

export function identityRotation() { return { w: 1, x: 0, y: 0, z: 0 }; }

function normalized(q) {
  const length = Math.hypot(q.w, q.x, q.y, q.z);
  return { w: q.w / length, x: q.x / length, y: q.y / length, z: q.z / length };
}

export function axisRotation(axis, angle) {
  const length = Math.hypot(axis.x, axis.y, axis.z);
  const scale = Math.sin(angle / 2) / length;
  return { w: Math.cos(angle / 2), x: axis.x * scale, y: axis.y * scale, z: axis.z * scale };
}

export function multiplyRotation(a, b) {
  return normalized({
    w: a.w*b.w-a.x*b.x-a.y*b.y-a.z*b.z,
    x: a.w*b.x+a.x*b.w+a.y*b.z-a.z*b.y,
    y: a.w*b.y-a.x*b.z+a.y*b.w+a.z*b.x,
    z: a.w*b.z+a.x*b.y-a.y*b.x+a.z*b.w,
  });
}

export function rotateVector(q, v) {
  const tx = 2 * (q.y*v.z-q.z*v.y);
  const ty = 2 * (q.z*v.x-q.x*v.z);
  const tz = 2 * (q.x*v.y-q.y*v.x);
  return {
    x: v.x + q.w*tx + q.y*tz - q.z*ty,
    y: v.y + q.w*ty + q.z*tx - q.x*tz,
    z: v.z + q.w*tz + q.x*ty - q.y*tx,
  };
}

export function projectOrientation(point, q, width, height) {
  const rotated = rotateVector(q, { x: point.x-width/2, y: point.y-height/2, z: point.z });
  return { x: rotated.x + width/2, y: rotated.y + height/2 };
}

export function orientationError(q) {
  const normal = rotateVector(q, { x: 0, y: 0, z: 1 });
  return Math.acos(Math.min(1, Math.max(0, Math.abs(normal.z))));
}

function spherePoint(point, center) {
  let x = (point.x-center.x) / center.radius;
  let y = (point.y-center.y) / center.radius;
  const distance = x*x+y*y;
  if (distance > 1) {
    const inverse = 1 / Math.sqrt(distance);
    x *= inverse; y *= inverse;
    return { x, y, z: 0 };
  }
  return { x, y, z: Math.sqrt(1-distance) };
}

export function dragRotation(current, from, to, center) {
  const a = spherePoint(from, center), b = spherePoint(to, center);
  const cross = { x: a.y*b.z-a.z*b.y, y: a.z*b.x-a.x*b.z, z: a.x*b.y-a.y*b.x };
  const length = Math.hypot(cross.x,cross.y,cross.z);
  if (length < 1e-8) {
    if (a.x*b.x+a.y*b.y+a.z*b.z > 0) return current;
    const axis = Math.abs(a.x) < .9 ? { x: 0, y: -a.z, z: a.y } : { x: -a.y, y: a.x, z: 0 };
    return multiplyRotation(axisRotation(axis, Math.PI), current);
  }
  const angle = Math.atan2(length, a.x*b.x+a.y*b.y+a.z*b.z);
  return multiplyRotation(axisRotation(cross, angle), current);
}

export function interpolateRotation(from, to, progress) {
  const t = Math.min(1, Math.max(0, progress));
  let target = to;
  let dot = from.w*to.w+from.x*to.x+from.y*to.y+from.z*to.z;
  if (dot < 0) {
    target = { w: -to.w, x: -to.x, y: -to.y, z: -to.z };
    dot = -dot;
  }
  if (dot > .9995) return normalized({ w: from.w+(target.w-from.w)*t,
    x: from.x+(target.x-from.x)*t, y: from.y+(target.y-from.y)*t, z: from.z+(target.z-from.z)*t });
  const theta = Math.acos(Math.min(1,dot));
  const left = Math.sin((1-t)*theta)/Math.sin(theta);
  const right = Math.sin(t*theta)/Math.sin(theta);
  return normalized({ w: from.w*left+target.w*right, x: from.x*left+target.x*right,
    y: from.y*left+target.y*right, z: from.z*left+target.z*right });
}

export function initialOrientation(random = Math.random) {
  const azimuth = random() * Math.PI * 2;
  const tilt = 1.15 + random() * .85;
  const roll = random() * Math.PI * 2;
  return multiplyRotation(
    axisRotation({ x: 0, y: 0, z: 1 }, roll),
    axisRotation({ x: Math.cos(azimuth), y: Math.sin(azimuth), z: 0 }, tilt)
  );
}
