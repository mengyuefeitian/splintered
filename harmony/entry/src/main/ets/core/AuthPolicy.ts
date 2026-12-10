const CANCELLED = 1001502012;
const DUPLICATE_REQUEST = 1001500002;
const NOT_SIGNED_IN = 1001502001;
const NETWORK_CODES: number[] = [1001502005, 1001600001];
const SERVICE_CODES: number[] = [1001502009, 12300001];
const MAX_NICKNAME_LENGTH = 40;

const NOT_SIGNED_IN_TEXT = '尚未登录华为账号，请先在系统设置中登录华为账号';
const NETWORK_TEXT = '网络不可用，请检查网络连接后重试';
const SERVICE_TEXT = '华为账号服务暂时异常，请重启设备后重试';

// Text for codes a player can act on, whatever the build type; '' when there is none.
function actionableText(code: number): string {
  if (code === NOT_SIGNED_IN) return NOT_SIGNED_IN_TEXT;
  if (NETWORK_CODES.includes(code)) return NETWORK_TEXT;
  if (SERVICE_CODES.includes(code)) return SERVICE_TEXT;
  return '';
}

export function authorizationFailureText(code: number, debug: boolean): string {
  if (code === DUPLICATE_REQUEST) return '';
  if (code === CANCELLED) return '已取消华为账号授权，可再次登录';
  const hint = actionableText(code);
  if (hint) return hint;
  if (!debug || !Number.isSafeInteger(code) || code <= 0) return '华为账号授权失败，请重试';
  if (code === 1001502003) return '华为账号登录参数无效（1001502003）';
  if (code === 1001500001) return '华为账号应用指纹校验失败（1001500001），请检查当前签名和 AGC 证书指纹';
  if (code === 1001502002) return '华为账号尚未授权本应用（1001502002）';
  return `华为账号授权失败（${code}），请重试`;
}

// Hint shown after a silent (no UI) sign-in fails at launch; empty unless the player can act on it.
export function silentLoginHint(code: number): string {
  return actionableText(code);
}

export interface AccountProfile {
  nickname: string;
  avatar: string;
}

// Profile fields come from the server: keep a bounded trimmed nickname and https avatars only.
export function normalizeProfile(nickName: string | undefined, avatarUri: string | undefined): AccountProfile {
  const avatar = (avatarUri ?? '').trim();
  return {
    nickname: (nickName ?? '').trim().slice(0, MAX_NICKNAME_LENGTH),
    avatar: avatar.startsWith('https://') ? avatar : ''
  };
}

export interface ProfileKeys {
  nickname: string;
  avatar: string;
}

// Preference keys for the cached profile, one pair per account.
export function profileKeys(openID: string): ProfileKeys {
  return { nickname: `nickname:${openID}`, avatar: `avatar:${openID}` };
}
