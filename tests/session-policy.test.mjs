import assert from 'node:assert/strict';
import * as policy from '../harmony/entry/src/main/ets/core/SessionPolicy.ts';
const { backgroundRoute, completionRoute, successExitRoute } = policy;

assert.equal(policy.GUEST_ACCOUNT_KEY, undefined, 'guest mode is gone');
assert.equal(policy.startupRoute, undefined, 'startup routing is decided from consent and sign-out only');
assert.equal(backgroundRoute('success'), 'gallery');
assert.equal(backgroundRoute('puzzle'), 'puzzle');
assert.equal(completionRoute(true, true, false), 'gallery');
assert.equal(completionRoute(true, false, true), 'success');
assert.equal(completionRoute(false, false, true), 'detail');
assert.equal(completionRoute(true, false, false), 'success');
assert.equal(successExitRoute(true), 'gallery');
assert.equal(successExitRoute(false), 'detail');
console.log('session policy tests passed');
