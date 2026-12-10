import assert from 'node:assert/strict';
import { LEVELS } from '../harmony/entry/src/main/ets/core/LevelCatalog.ts';

assert.equal(LEVELS.length, 58);
assert.equal(new Set(LEVELS.map(level => level.id)).size, 58);
assert.ok(LEVELS.every(level => level.era.length > 0 && level.category.length > 0));
assert.deepEqual(LEVELS.map(level => level.id), Array.from({ length: 58 }, (_, i) => String(i + 1).padStart(3, '0')));
console.log('level catalog tests passed');

const { readFileSync } = await import('node:fs');
const manifest = JSON.parse(readFileSync(new URL('../design/SpaceOdyssey/LEVEL_MANIFEST.json', import.meta.url)));
assert.deepEqual(manifest.map(entry => entry.id), LEVELS.map(entry => entry.id));
assert.deepEqual(manifest.slice(0, 6).map(entry => entry.source), [
  '古代钱币/古韵开元通宝铜钱.png',
  '古代钱币/秦代半两古钱特写-1.png',
  '古代武器/古韵青钢剑与龙纹剑鞘-3.png',
  '恐龙系列/逼真三角龙全身咆哮图-4.png',
  '古代钱币/古代五铢铜钱特写-5.png',
  '古代武器/古朴青铜环首刀-5.png',
]);
const assetMap = readFileSync(new URL('../harmony/entry/src/main/ets/core/LevelAssets.ets', import.meta.url), 'utf8');
for (const { id, source } of manifest) {
  assert.ok(readFileSync(new URL('../design/' + source, import.meta.url)).length);
  assert.ok(assetMap.includes("case '" + id + "': return $rawfile('level_" + id + ".glb');"));
  const thumbnail = id === '001' ? 'coin' : 'level_' + id;
  assert.ok(assetMap.includes("case '" + id + "': return $r('app.media." + thumbnail + "');"));
  assert.ok(readFileSync(new URL('../harmony/entry/src/main/resources/base/media/' + thumbnail + '.png', import.meta.url)).length);
}

const { frameArtifact, STAGE_CAMERA_DISTANCE, STAGE_CAMERA_FOV } =
  await import('../harmony/entry/src/main/ets/core/StageFraming.ts');
const unitHeight = 2 * STAGE_CAMERA_DISTANCE * Math.tan(STAGE_CAMERA_FOV / 2) / .74;
for (const { stage } of LEVELS) {
  for (const success of [false, true]) {
    const frame = frameArtifact(stage, success);
    assert.ok(frame.size > 0 && Number.isFinite(frame.cameraY));
    assert.ok(Math.abs(frame.cameraX - stage.anchorX * frame.size) < 1e-8);
    const grounded = stage.depthSpan > 0;
    const previous = Math.min((grounded ? .46 : .58) / stage.width,
      (grounded ? .41 : .55) / stage.height,
      grounded ? .058 / stage.depthSpan : Number.POSITIVE_INFINITY) * unitHeight;
    assert.ok(Math.abs(frame.size / previous - 1.2) < 1e-8);
    if (grounded) assert.ok(stage.depthSpan * frame.size / unitHeight <= .0696001);
  }
}

const { turntableYaw } = await import('../harmony/entry/src/main/ets/core/TurntableMotion.ts');
const quarter = Math.PI / 2;
assert.equal(turntableYaw(0, 90, 360), quarter);
assert.equal(turntableYaw(0, -90, 360), -quarter);
assert.ok(Math.abs(turntableYaw(quarter, 360 * 20, 360) - quarter) < 1e-10);
assert.notEqual(turntableYaw(turntableYaw(0, 180, 360), 30, 360), Math.PI);
