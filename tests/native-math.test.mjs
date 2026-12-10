import assert from 'node:assert/strict';
import { identity, axisAngle, multiply, drag, screenRollDelta, angleToTargets, normalized, parsePose, interpolate, frontTilt, frontPoseWithRoll } from '../harmony/entry/src/main/ets/core/PuzzleMath.ts';
const almost = (actual, expected) => assert.ok(Math.abs(actual-expected)<1e-7, `${actual} != ${expected}`);
const q = identity();
almost(angleToTargets(q,[q]),0);
const halfTurn = axisAngle(0,0,1,Math.PI);
almost(angleToTargets(halfTurn,[q,halfTurn]),0);
almost(angleToTargets(halfTurn,[q]),Math.PI);
const first = drag(q,0,0,80,0,100);
assert.ok(angleToTargets(first,[q])>0);
const down = drag(q,0,0,0,80,100);
assert.ok(2 * (down.y * down.z - down.w * down.x) < 0,
  'a downward finger movement must move the front shard downward on screen');
const diagonal = drag(q,0,0,60,60,100);
assert.ok(2 * (diagonal.x * diagonal.z + diagonal.w * diagonal.y) > 0);
assert.ok(2 * (diagonal.y * diagonal.z - diagonal.w * diagonal.x) < 0);
assert.ok(screenRollDelta(0.4, 0) < 0, 'clockwise screen roll must map to negative world Z');
const antipodal = drag(q,-100,0,100,0,100);
assert.ok(angleToTargets(antipodal,[q]) > 3);
let turn=q;
for(let i=0;i<100;i++) turn=multiply(axisAngle(0,1,0,.12),turn);
almost(Math.hypot(turn.x,turn.y,turn.z,turn.w),1);
assert.deepEqual(normalized({x:0,y:0,z:0,w:2}),q);
assert.deepEqual(parsePose('{"x":0,"y":0,"z":0,"w":2}'),q);
assert.equal(parsePose('{"x":0,"y":0,"z":0,"w":0}'),null);
assert.equal(parsePose('{"x":1}'),null);
assert.equal(parsePose('broken'),null);
assert.deepEqual(interpolate(axisAngle(1,0,0,Math.PI),q,1),q);
almost(Math.hypot(...Object.values(interpolate(axisAngle(1,0,0,Math.PI),q,.5))),1);
// A front-on projection solves at every screen roll, including upside down.
for (const roll of [0, .31, Math.PI / 2, Math.PI, 4.9]) {
  const front = axisAngle(0, 0, 1, roll);
  almost(frontTilt(front), 0);
  const slightlyPitched = multiply(front, axisAngle(1, 0, 0, .09));
  almost(frontTilt(slightlyPitched), .09);
  almost(angleToTargets(frontPoseWithRoll(slightlyPitched), [front]), 0);
  assert.ok(frontTilt(multiply(front, axisAngle(1, 0, 0, .16))) > .12);
  almost(frontTilt(multiply(front, axisAngle(1, 0, 0, Math.PI / 2))), Math.PI / 2);
  almost(frontTilt(multiply(front, axisAngle(1, 0, 0, Math.PI))), Math.PI);
}
console.log('native math tests passed');
