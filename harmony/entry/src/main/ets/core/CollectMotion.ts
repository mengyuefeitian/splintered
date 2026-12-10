export interface CollectTarget { x: number; y: number }

export interface CollectPoint {
  x: number;
  y: number;
  depth: number;
  pitch: number;
  yaw: number;
  angle: number;
  size: number;
}

export const COLLECT_DURATION_MS: number = 1850;
export const COLLECT_LANDING_MS: number = COLLECT_DURATION_MS * .82;

function clamp(value: number): number {
  return Math.max(0, Math.min(1, value));
}

export function collectOrigin(width: number, height: number): CollectTarget {
  return { x: width / 2, y: height * .43 };
}

export function collectShard(elapsed: number, index: number, width: number,
  height: number, target: CollectTarget, offset: CollectTarget): CollectPoint {
  const origin = collectOrigin(width, height);
  const radial = Math.min(1.3, Math.hypot(offset.x, offset.y) / (width * .36));
  const delay = Math.max(0, Math.min(.18, (1.1 - radial) * .14 + (index % 7) * .012));
  const t = clamp((elapsed / COLLECT_DURATION_MS - delay) / (.84 - delay));
  const peel = 1 - Math.pow(1 - clamp(t / .26), 2.5);
  const dive = clamp((t - .26) / .74);
  const approach = dive < .5 ? 4 * dive * dive * dive : 1 - Math.pow(-2 * dive + 2, 3) / 2;
  const expansion = 1 + peel * (.68 - approach * .55);
  const radius = Math.sin(dive * Math.PI) * width * (.189 + radial * .144) * (1 - dive * .65);
  const phase = Math.atan2(offset.y, offset.x) + dive * Math.PI * 2 * (2.2 + (index % 4) * .35);
  const depth = Math.sin(dive * Math.PI) * Math.sin(phase) * .8;
  const spread = 1 - approach;
  return {
    x: (origin.x + offset.x * expansion) * spread + target.x * approach + Math.cos(phase) * radius,
    y: (origin.y + offset.y * expansion) * spread + target.y * approach + Math.sin(phase) * radius * .82,
    depth,
    pitch: Math.cos(index * 1.7 + .3) * t * 3.2,
    yaw: Math.sin(index * 2.1 + .5) * t * 3.8,
    angle: Math.sin(index * 3.3 + .35) * t * 1.5,
    size: width * .144 * (1 - approach * .76) * (1 + depth * .16)
  };
}
