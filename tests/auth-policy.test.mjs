import assert from 'node:assert/strict';
import { authorizationFailureText } from '../harmony/entry/src/main/ets/core/AuthPolicy.ts';

assert.equal(authorizationFailureText(1001502003, true),
  '华为账号登录参数无效（1001502003）');
assert.equal(authorizationFailureText(1001502003, false), '华为账号授权失败，请重试');
assert.equal(authorizationFailureText(123, true), '华为账号授权失败（123），请重试');
assert.equal(authorizationFailureText(0, true), '华为账号授权失败，请重试');
assert.match(authorizationFailureText(1001500001, true), /指纹校验失败/);
assert.match(authorizationFailureText(1001502012, true), /已取消/);
console.log('auth policy tests passed');
