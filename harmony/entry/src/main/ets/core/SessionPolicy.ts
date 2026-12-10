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
