import assert from 'node:assert/strict';
import { clampVolume, nextTrack, shouldPlayMusic, shouldPlayEffect } from '../harmony/entry/src/main/ets/core/AudioPolicy.ts';

assert.equal(clampVolume(-3), 0);
assert.equal(clampVolume(2), 1);
assert.equal(clampVolume(Number.NaN), 0.5);
assert.equal(clampVolume(0.37), 0.37);
assert.equal(nextTrack(-1, 0, 2), 0);
assert.equal(nextTrack(-1, 0.99, 2), 1);
assert.equal(nextTrack(0, 0, 2), 1);
assert.equal(nextTrack(1, 0.99, 2), 0);
assert.equal(shouldPlayMusic(true, 0.5, true), true);
assert.equal(shouldPlayMusic(true, 0.5, false), false);
assert.equal(shouldPlayMusic(false, 0.5, true), false);
assert.equal(shouldPlayEffect(true, 0), false);
console.log('audio policy tests passed');
