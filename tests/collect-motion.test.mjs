import assert from 'node:assert/strict';
import {
  collectOrigin, collectShard, COLLECT_LANDING_MS, COLLECT_DURATION_MS
} from '../harmony/entry/src/main/ets/core/CollectMotion.ts';

const width = 360, height = 720;
const origin = collectOrigin(width, height);
const offset = { x: 37, y: -26 };
assert.equal(COLLECT_DURATION_MS, 1850);
assert.equal(COLLECT_LANDING_MS, COLLECT_DURATION_MS * .82);
for (const target of [{ x: 90, y: 180 }, { x: 270, y: 296 }, { x: 90, y: 655 }]) {
  const start = collectShard(0, 5, width, height, target, offset);
  assert.deepEqual({ x: start.x, y: start.y }, { x: origin.x + offset.x, y: origin.y + offset.y });
  const spread = collectShard(530, 5, width, height, target, offset);
  assert.ok(Math.hypot(spread.x - start.x, spread.y - start.y) > 15);
  const flight = collectShard(990, 5, width, height, target, offset);
  assert.ok(Math.abs(flight.pitch) > .1 && Math.abs(flight.yaw) > .1);
  const end = collectShard(COLLECT_DURATION_MS * .84, 5, width, height, target, offset);
  assert.ok(Math.hypot(end.x - target.x, end.y - target.y) < 3);
  assert.ok(start.size > end.size * 4);
}
console.log('collect motion tests passed');
