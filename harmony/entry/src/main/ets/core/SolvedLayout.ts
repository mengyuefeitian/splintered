import type { ImagePlane, StagePlacement } from './LevelCatalog';

// The puzzle camera sits 3.6 units away and sees 2.65 units above and below the
// z=0 plane at zoom 1 (see Index.openPuzzle / updatePuzzleZoom).
export const VIEW_HALF_HEIGHT: number = 2.65;
export const CAMERA_DISTANCE: number = 3.6;
// Radius that holds 98% of all shard vertices on every level (checked by
// tests/fragment-layout.test.py). The default zoom fits this, so only the rare
// outermost shards can graze the screen edge at extreme rotations.
export const CLOUD_RADIUS: number = .94;
// Where the solved artifact's feet rest, as a fraction of the 3D area height from its top.
export const SOLVED_FOOT_Y: number = .46;
// The gold platform: its width as a share of the 3D area width, and how far down its
// artwork (as a share of its height) the surface the artifact stands on lies.
export const PLATFORM_WIDTH: number = .8;
export const PLATFORM_CONTACT: number = .58;
const MIN_ZOOM: number = .9;
const MAX_ZOOM: number = 1.5;
// Share of the view width the shard cloud may use at its widest, whatever the rotation.
const WIDTH_USE: number = .97;

export interface ScreenRect {
  x: number;
  y: number;
  width: number;
  height: number;
}

// The default zoom of the puzzle view: the largest one at which the whole shard cloud
// still fits the view width for every rotation, so the artifact is as big as the
// screen allows without any fragment leaving it. `aspect` is view width / height.
export function fitZoom(aspect: number): number {
  if (!(aspect > 0)) return 1;
  const worstOffset = CLOUD_RADIUS / Math.sqrt(1 - Math.pow(CLOUD_RADIUS / CAMERA_DISTANCE, 2));
  return Math.max(MIN_ZOOM, Math.min(MAX_ZOOM, VIEW_HALF_HEIGHT * aspect * WIDTH_USE / worstOffset));
}

// How far the artifact is moved up (plane units) so its feet reach SOLVED_FOOT_Y.
// `anchorY` is the foot height relative to the artifact centre (negative = below).
export function solvedLift(zoom: number, anchorY: number): number {
  return (.5 - SOLVED_FOOT_Y) * 2 * VIEW_HALF_HEIGHT / zoom - anchorY;
}

// Screen y of the artifact's feet inside the 3D area, once lifted by `lift`.
export function solvedFootY(area: ScreenRect, anchorY: number, lift: number, zoom: number): number {
  const unit = zoom * area.height / (2 * VIEW_HALF_HEIGHT);
  return area.y + area.height / 2 - (anchorY + lift) * unit;
}

// Where the gold platform goes: centred under the feet, its surface on the foot line.
export function solvedPlatformRect(area: ScreenRect, stage: StagePlacement | { anchorX: number; anchorY: number },
  lift: number, zoom: number): ScreenRect {
  const unit = zoom * area.height / (2 * VIEW_HALF_HEIGHT);
  const width = PLATFORM_WIDTH * area.width;
  const height = width / 2;
  const footY = solvedFootY(area, stage.anchorY, lift, zoom);
  return {
    x: area.x + area.width / 2 + stage.anchorX * unit - width / 2,
    y: footY - PLATFORM_CONTACT * height,
    width,
    height
  };
}

// Screen rectangle of the whole solved picture inside the 3D area, given the
// artifact has been lifted by `lift` plane units. The artifact is flat at z=0 then,
// so this is exactly where the pixels are.
export function solvedImageRect(area: ScreenRect, plane: ImagePlane, lift: number, zoom: number): ScreenRect {
  const unit = zoom * area.height / (2 * VIEW_HALF_HEIGHT);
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
