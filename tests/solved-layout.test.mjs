import assert from 'node:assert/strict';
import { solvedImageRect, solvedLift, solvedFootY, solvedPlatformRect, easeOutCubic, fitZoom,
  VIEW_HALF_HEIGHT, SOLVED_FOOT_Y, CAMERA_DISTANCE, CLOUD_RADIUS, PLATFORM_WIDTH, PLATFORM_CONTACT }
  from '../harmony/entry/src/main/ets/core/SolvedLayout.ts';

const near = (actual, expected, label) =>
  assert.ok(Math.abs(actual - expected) < 1e-6, `${label}: ${actual} vs ${expected}`);

// A centred 2x1 plane image in a 400x800 3D area at (10, 20), no lift.
const area = { x: 10, y: 20, width: 400, height: 800 };
const unit = 800 / (2 * VIEW_HALF_HEIGHT);
let rect = solvedImageRect(area, { width: 2, height: 1, centerX: 0, centerY: 0 }, 0, 1);
near(rect.width, 2 * unit, 'width');
near(rect.height, unit, 'height');
near(rect.x + rect.width / 2, 10 + 200, 'centre x');
near(rect.y + rect.height / 2, 20 + 400, 'centre y');

// Lifting the artifact by one plane unit moves it up the screen by one unit of pixels.
const lifted = solvedImageRect(area, { width: 2, height: 1, centerX: 0, centerY: 0 }, 1, 1);
near(lifted.y, rect.y - unit, 'lift moves up');

// The image centre may be offset from the artifact centre (artifact is not centred in its image).
const offset = solvedImageRect(area, { width: 2, height: 1, centerX: .5, centerY: -.25 }, 0, 1);
near(offset.x + offset.width / 2, 10 + 200 + .5 * unit, 'offset x');
near(offset.y + offset.height / 2, 20 + 400 + .25 * unit, 'offset y (plane y grows upwards)');

// The artifact rests at SOLVED_CENTER_Y of the area once lifted.
// The artifact's feet rest at SOLVED_FOOT_Y of the area once lifted, at any zoom and foot height.
for (const zoom of [1, 1.3, 1.5]) {
  for (const anchorY of [-.62, -.3, 0]) {
    const lift = solvedLift(zoom, anchorY);
    near(solvedFootY(area, anchorY, lift, zoom), area.y + SOLVED_FOOT_Y * area.height,
      `foot at zoom ${zoom}, anchor ${anchorY}`);
    const resting = solvedImageRect(area, { width: 2, height: 1, centerX: 0, centerY: 0 }, lift, zoom);
    near(resting.width, 2 * unit * zoom, `zoom ${zoom} enlarges the picture`);
  }
}

// The gold platform sits under the feet: its contact line is the artifact's foot line,
// and it is centred below the foot, not below the picture centre.
{
  const zoom = 1.4, stage = { anchorX: .2, anchorY: -.5 };
  const lift = solvedLift(zoom, stage.anchorY);
  const platform = solvedPlatformRect(area, stage, lift, zoom);
  near(platform.width, PLATFORM_WIDTH * area.width, 'platform width');
  near(platform.height, platform.width / 2, 'platform keeps its 2:1 artwork');
  near(platform.y + PLATFORM_CONTACT * platform.height, solvedFootY(area, stage.anchorY, lift, zoom), 'contact line');
  const unitZoomed = zoom * 800 / (2 * VIEW_HALF_HEIGHT);
  near(platform.x + platform.width / 2, 10 + 200 + stage.anchorX * unitZoomed, 'platform follows the foot x');
}

assert.equal(easeOutCubic(0), 0);
assert.equal(easeOutCubic(1), 1);
assert.ok(easeOutCubic(.5) > .5);
assert.equal(easeOutCubic(-3), 0);
assert.equal(easeOutCubic(9), 1);

// --- default zoom: as large as possible while the whole shard cloud still fits the view width
const offsetOf = (radius) => radius / Math.sqrt(1 - (radius / CAMERA_DISTANCE) ** 2);
for (const aspect of [.38, .42, .46, .5, .556, .62, .75]) {
  const zoom = fitZoom(aspect);
  assert.ok(zoom >= .9 && zoom <= 1.5, `zoom ${zoom} within bounds for aspect ${aspect}`);
  const halfWidth = VIEW_HALF_HEIGHT * aspect;
  if (zoom > .9 + 1e-9) {
    assert.ok(zoom * offsetOf(CLOUD_RADIUS) <= halfWidth, `cloud fits at aspect ${aspect}`);
  }
  if (zoom < 1.5 - 1e-9 && zoom > .9 + 1e-9) {
    assert.ok(zoom * offsetOf(CLOUD_RADIUS) >= halfWidth * .95, `zoom is not needlessly small at aspect ${aspect}`);
  }
}
assert.ok(fitZoom(.556) > fitZoom(.46), 'wider screens zoom in more');
assert.ok(fitZoom(.556) > 1.4, 'a typical tall phone shows the cloud about 1.45x larger than at zoom 1');
assert.equal(CLOUD_RADIUS, .94);
assert.equal(fitZoom(0), 1, 'unknown size falls back to 1');
console.log('solved layout tests passed');
