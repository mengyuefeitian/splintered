import type { ScreenRect } from './SolvedLayout';

export interface CollectTarget { x: number; y: number }

// Pose of one triangular shard. `x`,`y` is where the shard's centre is on screen;
// the shard is the piece of the solved picture drawn at `scale` (1 = the size of
// the solved picture on the result page), turned by `angle` and foreshortened
// horizontally by `squeeze` (1 = facing the viewer) to read as turning in space.
export interface CollectPose {
  x: number;
  y: number;
  scale: number;
  angle: number;
  squeeze: number;
}

export const COLLECT_DURATION_MS: number = 1500;
// Fractions of the duration: the picture stays whole until HOLD, every shard has
// landed in the card picture by LAND, the rest is the card lighting up.
export const COLLECT_HOLD: number = .1;
export const COLLECT_LAND: number = .86;
export const COLLECT_LANDING_MS: number = COLLECT_DURATION_MS * COLLECT_LAND;
const MAX_STAGGER: number = .2;
// How far (as a fraction of the picture width) a shard cracks away from its
// neighbours as soon as it lets go, before it starts travelling.
const CRACK_DISTANCE: number = .03;

function clamp(value: number): number {
  return Math.max(0, Math.min(1, value));
}

function easeInOutCubic(t: number): number {
  return t < .5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;
}

// Deterministic per-shard randomness in [0, 1).
function noise(index: number, salt: number): number {
  const value = Math.sin(index * 12.9898 + salt * 78.233) * 43758.5453;
  return value - Math.floor(value);
}

// The triangulation of the solved picture, in 0..1 picture coordinates, exactly as
// the puzzle model is cut (tools/generate_coin_glb.py puzzle_triangles).
export function puzzleTriangles(cells: number): number[][] {
  const triangles: number[][] = [];
  for (let row = 0; row < cells; row++) {
    for (let col = 0; col < cells; col++) {
      const x0 = col / cells, x1 = (col + 1) / cells;
      const y0 = row / cells, y1 = (row + 1) / cells;
      if ((row + col) % 2 === 0) {
        triangles.push([x0, y0, x1, y0, x1, y1], [x0, y0, x1, y1, x0, y1]);
      } else {
        triangles.push([x0, y0, x1, y0, x0, y1], [x1, y0, x1, y1, x0, y1]);
      }
    }
  }
  return triangles;
}

export function shardCentroid(triangle: number[]): number[] {
  return [(triangle[0] + triangle[2] + triangle[4]) / 3, (triangle[1] + triangle[3] + triangle[5]) / 3];
}

// Where an image of the given aspect (width / height) lands when it is fitted
// inside `area` and centred, like ImageFit.Contain.
export function containRect(area: ScreenRect, aspect: number): ScreenRect {
  const width = Math.min(area.width, area.height * aspect);
  const height = width / aspect;
  return { x: area.x + (area.width - width) / 2, y: area.y + (area.height - height) / 2, width, height };
}

// Where a shard is at progress `t` (0..1 of COLLECT_DURATION_MS): the whole
// picture first holds on the result page, then cracks along its triangles, the
// shards swing out and shrink along curved paths, and each one settles exactly
// where it belongs inside the card picture, so the last frame IS the card.
export function shardPose(t: number, index: number, triangle: number[],
  source: ScreenRect, card: ScreenRect): CollectPose {
  const centroid = shardCentroid(triangle);
  const startX = source.x + centroid[0] * source.width;
  const startY = source.y + centroid[1] * source.height;
  const endX = card.x + centroid[0] * card.width;
  const endY = card.y + centroid[1] * card.height;
  const radial = clamp(Math.hypot(centroid[0] - .5, centroid[1] - .5) / .7071);
  const delay = MAX_STAGGER * (.55 * (1 - radial) + .45 * noise(index, 1));
  const progress = clamp((t - COLLECT_HOLD - delay) / (COLLECT_LAND - COLLECT_HOLD - MAX_STAGGER));
  const eased = easeInOutCubic(progress);

  const centerX = source.x + source.width / 2;
  const centerY = source.y + source.height / 2;
  let outX = startX - centerX;
  let outY = startY - centerY;
  const outLength = Math.hypot(outX, outY);
  if (outLength < 1e-6) { outX = 0; outY = -1; } else { outX /= outLength; outY /= outLength; }
  const travelX = endX - startX;
  const travelY = endY - startY;
  const burst = (.1 + .14 * noise(index, 2)) * source.width;
  const swirl = (noise(index, 3) - .5) * .35;
  const controlX = (startX + endX) / 2 + outX * burst - travelY * swirl;
  const controlY = (startY + endY) / 2 + outY * burst + travelX * swirl;
  const inverse = 1 - eased;
  const fly = Math.sin(Math.PI * eased);
  const crack = CRACK_DISTANCE * source.width * clamp(progress / .12) * inverse;
  return {
    x: inverse * inverse * startX + 2 * inverse * eased * controlX + eased * eased * endX + outX * crack,
    y: inverse * inverse * startY + 2 * inverse * eased * controlY + eased * eased * endY + outY * crack,
    scale: 1 + (card.width / source.width - 1) * eased,
    angle: (noise(index, 4) - .5) * 1.8 * fly,
    squeeze: Math.max(.2, Math.cos((.3 + 1.2 * noise(index, 5)) * fly * 1.3))
  };
}
