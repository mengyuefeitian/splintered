import assert from 'node:assert/strict';
import { identityRotation, axisRotation, multiplyRotation, rotateVector, dragRotation,
  orientationError, initialOrientation, interpolateRotation, projectOrientation } from '../prototype/geometry.mjs';
const near = (a, b, tolerance = 1e-8) => assert.ok(Math.abs(a - b) < tolerance, `${a} != ${b}`);
const roll = axisRotation({ x: 0, y: 0, z: 1 }, Math.PI);
near(orientationError(roll), 0);
const backView = axisRotation({ x: 1, y: 0, z: 0 }, Math.PI);
const backA = projectOrientation({ x: 35, y: 45, z: 200 }, backView, 120, 120);
const backB = projectOrientation({ x: 35, y: 45, z: -200 }, backView, 120, 120);
near(backA.x, backB.x); near(backA.y, backB.y);
near(orientationError(backView), 0);
const upsideDown = projectOrientation({ x: 60, y: 20, z: 0 }, roll, 120, 120);
near(upsideDown.y, 100);
const firstDrag = dragRotation(identityRotation(), { x: 200, y: 200 }, { x: 250, y: 200 }, { x: 200, y: 200, radius: 100 });
assert.ok(rotateVector(firstDrag, { x: 0, y: 0, z: 1 }).x > 0);
const edgeDrag = dragRotation(identityRotation(), { x: 200, y: 100 }, { x: 300, y: 200 }, { x: 200, y: 200, radius: 100 });
near(orientationError(edgeDrag), 0);
let repeated = identityRotation();
for (let i = 0; i < 200; i++) repeated = multiplyRotation(axisRotation({ x: 0, y: 1, z: 0 }, .08), repeated);
near(Math.hypot(repeated.w, repeated.x, repeated.y, repeated.z), 1);
for (const value of [0, .25, .5, .75, .999]) {
  const q = initialOrientation(() => value);
  assert.ok(orientationError(q) > 1.1);
  near(orientationError(interpolateRotation(q, identityRotation(), 1)), 0);
}
const tilted = multiplyRotation(axisRotation({ x: 0, y: 0, z: 1 }, .8), axisRotation({ x: 1, y: 0, z: 0 }, .04));
assert.ok(orientationError(tilted) < .065);
const a = projectOrientation({ x: 20, y: 40, z: 200 }, roll, 120, 120);
const b = projectOrientation({ x: 20, y: 40, z: -200 }, roll, 120, 120);
near(a.x, b.x); near(a.y, b.y);
console.log('trackball tests passed');
