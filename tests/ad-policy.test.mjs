import assert from 'node:assert/strict';
import { splashAdId, shouldShowSplash, SPLASH_AD_TYPE, SPLASH_TIMEOUT_MS, TEST_SPLASH_AD_ID } from '../harmony/entry/src/main/ets/core/AdPolicy.ts';

assert.equal(SPLASH_AD_TYPE, 1, 'splash ads use ad type 1');
assert.ok(SPLASH_TIMEOUT_MS >= 1000 && SPLASH_TIMEOUT_MS <= 5000, 'splash waits a bounded time');

assert.equal(splashAdId(true), TEST_SPLASH_AD_ID, 'debug builds use the test slot');
assert.equal(splashAdId(false), '', 'release builds need a real slot before ads are shown');

assert.equal(shouldShowSplash(true, TEST_SPLASH_AD_ID), true);
assert.equal(shouldShowSplash(false, TEST_SPLASH_AD_ID), false, 'no ad request before the privacy consent is saved');
assert.equal(shouldShowSplash(true, ''), false, 'no ad request without an ad slot id');

console.log('ad policy tests passed');
