import assert from 'node:assert/strict';
import { makeTriangles, project, alignmentError, isSolved, chooseInitialAngles, uprightAngle } from '../prototype/geometry.mjs';

const triangles = makeTriangles(120, 120, 6, () => true);
assert.equal(triangles.length, 72);
assert.ok(triangles.every(t => t.length === 3));
const p = { x: 30, y: 40, z: 55 };
assert.deepEqual(project(p, 0, 0, 120, 120), { x: 30, y: 40 });
assert.ok(project(p, 0.4, 0, 120, 120).x !== 30);
assert.equal(alignmentError(0, 0), 0);
assert.ok(alignmentError(0.3, 0.2) > alignmentError(0.1, 0.1));
assert.ok(alignmentError(Math.PI * 2, 0) < 1e-10);
assert.ok(alignmentError(Math.PI * 2 - .05, 0) < .06);
assert.ok(alignmentError(0, -Math.PI * 2) < 1e-10);
assert.equal(isSolved(0.04, 200), false);
assert.equal(isSolved(0.04, 550), true);
assert.equal(isSolved(0.08, 350), true);
assert.equal(isSolved(0.08, 200), false);
assert.equal(isSolved(0.09, 550), false);
for (const value of [0, .25, .5, .75, .999]) {
  const angles = chooseInitialAngles(() => value);
  assert.ok(alignmentError(angles.yaw, angles.pitch) > 1.8);
  assert.ok(Math.abs(angles.yaw) < Math.PI);
  assert.ok(Math.abs(angles.pitch) < Math.PI / 2);
}
assert.notDeepEqual(chooseInitialAngles(() => .2), chooseInitialAngles(() => .8));
const tilted = project({ x: 60, y: 20, z: 0 }, 0, 0, 120, 120, Math.PI);
assert.ok(Math.abs(tilted.x - 60) < 1e-8 && Math.abs(tilted.y - 100) < 1e-8);
for (const roll of [Math.PI / 4, Math.PI, -Math.PI / 2]) {
  const front = project({ x: 25, y: 40, z: 200 }, 0, 0, 120, 120, roll);
  const back = project({ x: 25, y: 40, z: -200 }, 0, 0, 120, 120, roll);
  assert.ok(Math.abs(front.x - back.x) < 1e-8 && Math.abs(front.y - back.y) < 1e-8);
}
assert.equal(uprightAngle(Math.PI / 2, 0), Math.PI / 2);
assert.ok(Math.abs(uprightAngle(Math.PI / 2, 1)) < 1e-8);
assert.ok(Math.abs(uprightAngle(-Math.PI, 1)) < 1e-8);
console.log('geometry tests passed');
