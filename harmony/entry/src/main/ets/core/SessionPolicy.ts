export const GUEST_ACCOUNT_KEY: string = 'local-guest:space-odyssey';

export function startupRoute(consentValid: boolean, guestActive: boolean,
  signedOut: boolean, guestEnabled: boolean): string {
  if (!consentValid) return 'consent';
  if (guestActive && guestEnabled) return 'guest';
  if (signedOut || guestActive) return 'login';
  return 'account';
}

export function backgroundRoute(screen: string): string {
  return screen === 'success' ? 'gallery' : screen;
}

export function completionRoute(first: boolean, interrupted: boolean, reducedMotion: boolean): string {
  if (interrupted) return 'gallery';
  if (!first && reducedMotion) return 'detail';
  return 'success';
}

export function successExitRoute(first: boolean): string {
  return first ? 'gallery' : 'detail';
}
