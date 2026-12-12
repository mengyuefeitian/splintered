import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { ADS_ENABLED, splashAdId, shouldShowSplash, SPLASH_AD_TYPE, SPLASH_TIMEOUT_MS, TEST_SPLASH_AD_ID } from '../harmony/entry/src/main/ets/core/AdPolicy.ts';

const read = (path) => readFileSync(new URL(`../${path}`, import.meta.url), 'utf8');

assert.equal(SPLASH_AD_TYPE, 1, 'splash ads use ad type 1');
assert.ok(SPLASH_TIMEOUT_MS >= 1000 && SPLASH_TIMEOUT_MS <= 5000, 'splash waits a bounded time');

assert.equal(splashAdId(true, false), '', 'switched off: no slot, even in debug builds');
assert.equal(splashAdId(false, false), '', 'switched off: no slot in release builds');
assert.equal(splashAdId(true, true), TEST_SPLASH_AD_ID, 'debug builds use the test slot');
assert.equal(splashAdId(false, true), '', 'release builds need a real slot before ads are shown');
assert.equal(splashAdId(true), splashAdId(true, ADS_ENABLED), 'the app follows the switch');

assert.equal(shouldShowSplash(true, TEST_SPLASH_AD_ID), true);
assert.equal(shouldShowSplash(false, TEST_SPLASH_AD_ID), false, 'no ad request before the privacy consent is saved');
assert.equal(shouldShowSplash(true, ''), false, 'no ad request without an ad slot id');

// The permission and the legal texts are static files, so keep them in step with the switch.
assert.equal(ADS_ENABLED, false, 'ads stay off until an ad slot has been granted');
const moduleConfig = read('harmony/entry/src/main/module.json5').replace(/^\s*\/\/.*$/gm, '');
assert.equal(moduleConfig.includes('APP_TRACKING_CONSENT'), ADS_ENABLED, 'tracking permission follows the switch');
for (const path of ['doc/隐私政策.md', 'doc/用户协议.md', 'doc/上架介绍.md', 'docs/index.html',
  'docs/privacy.html', 'docs/terms.html', 'harmony/entry/src/main/ets/core/LegalText.ts', 'README.md']) {
  assert.equal(/广告|OAID|跨应用关联|APP_TRACKING/.test(read(path)), ADS_ENABLED, `${path} mentions ads only when they are on`);
}

console.log('ad policy tests passed');
