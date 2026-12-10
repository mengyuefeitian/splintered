import assert from 'node:assert/strict';
import { solvedImageRect, solvedLift, easeOutCubic, VIEW_HALF_HEIGHT, SOLVED_CENTER_Y }
  from '../harmony/entry/src/main/ets/core/SolvedLayout.ts';

const near = (actual, expected, label) =>
  assert.ok(Math.abs(actual - expected) < 1e-6, `${label}: ${actual} vs ${expected}`);

// A centred 2x1 plane image in a 400x800 3D area at (10, 20), no lift.
const area = { x: 10, y: 20, width: 400, height: 800 };
const unit = 800 / (2 * VIEW_HALF_HEIGHT);
let rect = solvedImageRect(area, { width: 2, height: 1, centerX: 0, centerY: 0 }, 0);
near(rect.width, 2 * unit, 'width');
near(rect.height, unit, 'height');
near(rect.x + rect.width / 2, 10 + 200, 'centre x');
near(rect.y + rect.height / 2, 20 + 400, 'centre y');

// Lifting the artifact by one plane unit moves it up the screen by one unit of pixels.
const lifted = solvedImageRect(area, { width: 2, height: 1, centerX: 0, centerY: 0 }, 1);
near(lifted.y, rect.y - unit, 'lift moves up');

// The image centre may be offset from the artifact centre (artifact is not centred in its image).
const offset = solvedImageRect(area, { width: 2, height: 1, centerX: .5, centerY: -.25 }, 0);
near(offset.x + offset.width / 2, 10 + 200 + .5 * unit, 'offset x');
near(offset.y + offset.height / 2, 20 + 400 + .25 * unit, 'offset y (plane y grows upwards)');

// The artifact rests at SOLVED_CENTER_Y of the area once lifted.
const resting = solvedImageRect(area, { width: 2, height: 1, centerX: 0, centerY: 0 }, solvedLift());
near((resting.y + resting.height / 2 - area.y) / area.height, SOLVED_CENTER_Y, 'resting centre');

assert.equal(easeOutCubic(0), 0);
assert.equal(easeOutCubic(1), 1);
assert.ok(easeOutCubic(.5) > .5);
assert.equal(easeOutCubic(-3), 0);
assert.equal(easeOutCubic(9), 1);
console.log('solved layout tests passed');
