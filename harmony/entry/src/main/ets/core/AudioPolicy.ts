export function clampVolume(value: number): number {
  if (!Number.isFinite(value)) return 0.5;
  return Math.min(1, Math.max(0, value));
}

export function nextTrack(previous: number, random: number, count: number): number {
  if (count <= 1) return 0;
  if (previous < 0) return Math.min(count - 1, Math.floor(Math.max(0, random) * count));
  const choice = Math.min(count - 2, Math.floor(Math.max(0, random) * (count - 1)));
  return choice >= previous && previous >= 0 ? choice + 1 : choice;
}

export function shouldPlayMusic(enabled: boolean, volume: number, visible: boolean): boolean {
  return enabled && volume > 0 && visible;
}

export function shouldPlayEffect(enabled: boolean, volume: number): boolean {
  return enabled && volume > 0;
}
