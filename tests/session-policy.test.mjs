import assert from 'node:assert/strict';
import { startupRoute, backgroundRoute, completionRoute, successExitRoute, GUEST_ACCOUNT_KEY } from '../harmony/entry/src/main/ets/core/SessionPolicy.ts';

assert.equal(startupRoute(false, true, true, true), 'consent');
assert.equal(startupRoute(true, true, true, true), 'guest');
assert.equal(startupRoute(true, true, false, true), 'guest');
assert.equal(startupRoute(true, false, true, true), 'login');
assert.equal(startupRoute(true, false, false, false), 'account');
assert.equal(startupRoute(true, true, false, false), 'login');
assert.notEqual(GUEST_ACCOUNT_KEY, '');
assert.equal(backgroundRoute('success'), 'gallery');
assert.equal(backgroundRoute('puzzle'), 'puzzle');
assert.equal(completionRoute(true, true, false), 'gallery');
assert.equal(completionRoute(true, false, true), 'success');
assert.equal(completionRoute(false, false, true), 'detail');
assert.equal(completionRoute(true, false, false), 'success');
assert.equal(successExitRoute(true), 'gallery');
assert.equal(successExitRoute(false), 'detail');
console.log('session policy tests passed');
