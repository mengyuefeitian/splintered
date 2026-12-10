import assert from 'node:assert/strict';
import { fireworkStage, particlePosition } from '../harmony/entry/src/main/ets/core/FireworkMath.ts';

assert.equal(fireworkStage(0), 'launch');
assert.equal(fireworkStage(450), 'form');
assert.equal(fireworkStage(1050), 'hold');
assert.equal(fireworkStage(1450), 'fall');
assert.equal(fireworkStage(2600), 'done');
assert.deepEqual(particlePosition(20, 40, 10, 450, 100, 100), { x: 50, y: 20, alpha: 1 });
assert.deepEqual(particlePosition(20, 40, 10, 1050, 100, 100), { x: 20, y: 40, alpha: 1 });
assert.ok(particlePosition(20, 40, 10, 1950, 100, 100).y > 40);
console.log('firework tests passed');
