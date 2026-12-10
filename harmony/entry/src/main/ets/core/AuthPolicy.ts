export function authorizationFailureText(code: number, debug: boolean): string {
  if (code === 1001502012) return '已取消华为账号授权，可再次登录';
  if (!debug || !Number.isSafeInteger(code) || code <= 0) return '华为账号授权失败，请重试';
  if (code === 1001502003) return '华为账号登录参数无效（1001502003）';
  if (code === 1001500001) return '华为账号应用指纹校验失败（1001500001），请检查当前签名和 AGC 证书指纹';
  if (code === 1001502002) return '华为账号尚未授权本应用（1001502002）';
  if (code === 1001502005) return '华为账号服务连接失败（1001502005），请检查网络';
  return `华为账号授权失败（${code}），请重试`;
}
