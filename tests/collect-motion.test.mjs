import assert from 'node:assert/strict';
import {
  puzzleTriangles, containRect, shardPose, shardCentroid,
  COLLECT_HOLD, COLLECT_LAND, COLLECT_DURATION_MS
} from '../harmony/entry/src/main/ets/core/CollectMotion.ts';

const near = (actual, expected, label, tolerance = 1e-6) =>
  assert.ok(Math.abs(actual - expected) <= tolerance, `${label}: ${actual} vs ${expected}`);

// --- triangulation mirrors tools/generate_coin_glb.py puzzle_triangles
const five = puzzleTriangles(5);
assert.equal(five.length, 50);
const area = (t) => Math.abs((t[2] - t[0]) * (t[5] - t[1]) - (t[4] - t[0]) * (t[3] - t[1])) / 2;
near(five.reduce((sum, t) => sum + area(t), 0), 1, 'triangles tile the unit square');
assert.deepEqual(five[0], [0, 0, .2, 0, .2, .2]);       // even cell: (a,b,d)
assert.deepEqual(five[1], [0, 0, .2, .2, 0, .2]);       // even cell: (a,d,c)
assert.deepEqual(five[2].map(v => Math.round(v * 10) / 10), [.2, 0, .4, 0, .2, .2]); // odd cell: (a,b,c)

// --- contain fit
assert.deepEqual(containRect({ x: 10, y: 20, width: 100, height: 200 }, 1), { x: 10, y: 70, width: 100, height: 100 });
assert.deepEqual(containRect({ x: 0, y: 0, width: 100, height: 50 }, 4), { x: 0, y: 12.5, width: 100, height: 25 });
assert.deepEqual(containRect({ x: 0, y: 0, width: 100, height: 50 }, 2), { x: 0, y: 0, width: 100, height: 50 });

// --- shard motion: the solved picture shrinks into the card and ends as the card picture
const source = { x: 40, y: 300, width: 280, height: 280 };
const card = { x: 200, y: 700, width: 70, height: 70 };
const endScale = card.width / source.width;
assert.equal(COLLECT_DURATION_MS, 1500);
assert.ok(COLLECT_HOLD > 0 && COLLECT_LAND < 1 && COLLECT_LAND > COLLECT_HOLD + .3);

const lowX = Math.min(source.x, card.x) - source.width * .35;
const highX = Math.max(source.x + source.width, card.x + card.width) + source.width * .35;
const lowY = Math.min(source.y, card.y) - source.height * .35;
const highY = Math.max(source.y + source.height, card.y + card.height) + source.height * .35;

for (const cells of [5, 7]) {
  const triangles = puzzleTriangles(cells);
  triangles.forEach((triangle, index) => {
    const [u, v] = shardCentroid(triangle);
    const start = shardPose(0, index, triangle, source, card);
    near(start.x, source.x + u * source.width, `start x #${index}`);
    near(start.y, source.y + v * source.height, `start y #${index}`);
    near(start.scale, 1, 'start scale');
    near(start.angle, 0, 'start angle');
    near(start.squeeze, 1, 'start squeeze');

    const end = shardPose(COLLECT_LAND, index, triangle, source, card);
    near(end.x, card.x + u * card.width, `end x #${index}`);
    near(end.y, card.y + v * card.height, `end y #${index}`);
    near(end.scale, endScale, 'end scale');
    near(end.angle, 0, 'end angle');
    near(end.squeeze, 1, 'end squeeze');

    let previous = 1;
    for (let t = 0; t <= 1.0001; t += .01) {
      const pose = shardPose(t, index, triangle, source, card);
      assert.ok(pose.x >= lowX && pose.x <= highX && pose.y >= lowY && pose.y <= highY,
        `shard #${index} left the stage at t=${t.toFixed(2)}: ${pose.x},${pose.y}`);
      assert.ok(pose.scale <= previous + 1e-9 && pose.scale >= endScale - 1e-9, 'scale shrinks monotonically');
      assert.ok(pose.squeeze > 0, 'a shard never mirrors');
      previous = pose.scale;
    }
  });
}

// The break-up starts right after the hold and ripples across the whole picture.
const triangles = puzzleTriangles(5);
const movedAt = (offset) => triangles.filter((triangle, index) => {
  const pose = shardPose(COLLECT_HOLD + offset, index, triangle, source, card);
  const [u, v] = shardCentroid(triangle);
  return Math.hypot(pose.x - (source.x + u * source.width), pose.y - (source.y + v * source.height)) > 4;
}).length;
assert.ok(movedAt(.08) >= 1, 'the first shards crack away almost immediately');
assert.ok(movedAt(.25) >= triangles.length * .9, 'the ripple has reached nearly every shard soon after');

// Nothing moves while the picture is still whole.
triangles.forEach((triangle, index) => {
  const held = shardPose(COLLECT_HOLD * .9, index, triangle, source, card);
  const [u, v] = shardCentroid(triangle);
  near(held.x, source.x + u * source.width, 'held x');
  near(held.y, source.y + v * source.height, 'held y');
});
console.log('collect motion tests passed');
