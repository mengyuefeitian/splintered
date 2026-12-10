import type { ImagePlane } from './LevelCatalog';

// The puzzle camera sits 3.6 units away and sees 2.65 units above and below the
// z=0 plane at zoom 1 (see Index.openPuzzle / updatePuzzleZoom).
export const VIEW_HALF_HEIGHT: number = 2.65;
// Where the solved artifact rests, as a fraction of the 3D area height from its top.
export const SOLVED_CENTER_Y: number = .3;

export interface ScreenRect {
  x: number;
  y: number;
  width: number;
  height: number;
}

// How far the artifact is moved up (plane units) to make room for the result panel.
export function solvedLift(): number {
  return (.5 - SOLVED_CENTER_Y) * 2 * VIEW_HALF_HEIGHT;
}

// Screen rectangle of the whole solved picture inside the 3D area, given the
// artifact has been lifted by `lift` plane units. The artifact is flat at z=0 then,
// so this is exactly where the pixels are.
export function solvedImageRect(area: ScreenRect, plane: ImagePlane, lift: number): ScreenRect {
  const unit = area.height / (2 * VIEW_HALF_HEIGHT);
  const centerX = area.x + area.width / 2 + plane.centerX * unit;
  const centerY = area.y + area.height / 2 - (plane.centerY + lift) * unit;
  const width = plane.width * unit;
  const height = plane.height * unit;
  return { x: centerX - width / 2, y: centerY - height / 2, width, height };
}

export function easeOutCubic(t: number): number {
  const clamped = Math.max(0, Math.min(1, t));
  return 1 - Math.pow(1 - clamped, 3);
}
