import type { StagePlacement } from './LevelCatalog';

export interface StageFrame {
  size: number;
  cameraX: number;
  cameraY: number;
}

export const STAGE_CAMERA_DISTANCE: number = 4.5;
export const STAGE_CAMERA_FOV: number = 0.58;
const VIEW_HEIGHT: number = .74;

export function frameArtifact(placement: StagePlacement, success: boolean): StageFrame {
  const halfHeight = STAGE_CAMERA_DISTANCE * Math.tan(STAGE_CAMERA_FOV / 2);
  const unitsPerStage = 2 * halfHeight / VIEW_HEIGHT;
  const grounded = placement.depthSpan > 0;
  const widthLimit = grounded ? .552 : .696;
  const heightLimit = grounded ? .492 : .66;
  const footprintLimit = grounded ? .0696 * unitsPerStage / placement.depthSpan : Number.POSITIVE_INFINITY;
  const size = Math.min(widthLimit * unitsPerStage / placement.width,
    heightLimit * unitsPerStage / placement.height, footprintLimit);
  const viewportTop = success ? .08 : .04;
  const contactY = success ? (grounded ? .784 : .79) : (grounded ? .742 : .759);
  const viewportContact = (contactY - viewportTop) / VIEW_HEIGHT;
  return {
    size,
    cameraX: placement.anchorX * size,
    cameraY: placement.anchorY * size + (2 * viewportContact - 1) * halfHeight
  };
}
