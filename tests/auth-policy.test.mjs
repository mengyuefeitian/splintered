import assert from 'node:assert/strict';
import { authorizationFailureText, silentLoginHint, normalizeProfile, profileKeys }
  from '../harmony/entry/src/main/ets/core/AuthPolicy.ts';

assert.equal(authorizationFailureText(1001502003, true),
  '华为账号登录参数无效（1001502003）');
assert.equal(authorizationFailureText(1001502003, false), '华为账号授权失败，请重试');
assert.equal(authorizationFailureText(123, true), '华为账号授权失败（123），请重试');
assert.equal(authorizationFailureText(0, true), '华为账号授权失败，请重试');
assert.match(authorizationFailureText(1001500001, true), /指纹校验失败/);
assert.match(authorizationFailureText(1001502012, true), /已取消/);

// Codes a player can act on are explained in release builds too.
for (const debug of [false, true]) {
  assert.match(authorizationFailureText(1001502001, debug), /系统设置.*登录华为账号|先登录华为账号/);
  assert.match(authorizationFailureText(1001502005, debug), /网络/);
  assert.match(authorizationFailureText(1001600001, debug), /网络/);
  assert.match(authorizationFailureText(1001502009, debug), /重启设备/);
  assert.match(authorizationFailureText(12300001, debug), /重启设备/);
}
assert.equal(authorizationFailureText(1001500002, false), '');
assert.equal(authorizationFailureText(1001500002, true), '');

// A silent sign-in that fails shows a hint only when the player can do something about it.
assert.match(silentLoginHint(1001502001), /登录华为账号/);
assert.match(silentLoginHint(1001502005), /网络/);
assert.equal(silentLoginHint(1001502012), '');
assert.equal(silentLoginHint(1001500002), '');
assert.equal(silentLoginHint(0), '');
assert.equal(silentLoginHint(987654), '');

// Profile data from the server is untrusted: trim, https avatars only, bounded length.
assert.deepEqual(normalizeProfile('  小安 ', 'https://a.example/x.png'), { nickname: '小安', avatar: 'https://a.example/x.png' });
assert.deepEqual(normalizeProfile(undefined, 'http://a.example/x.png'), { nickname: '', avatar: '' });
assert.deepEqual(normalizeProfile('x'.repeat(100), ''), { nickname: 'x'.repeat(40), avatar: '' });
assert.deepEqual(normalizeProfile(' ', ' '), { nickname: '', avatar: '' });

// The cache is keyed per account so two accounts never see each other's profile.
const a = profileKeys('open-a');
const b = profileKeys('open-b');
assert.notEqual(a.nickname, b.nickname);
assert.notEqual(a.avatar, b.avatar);
assert.notEqual(a.nickname, a.avatar);
console.log('auth policy tests passed');
