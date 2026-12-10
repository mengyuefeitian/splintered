export function turntableYaw(start: number, horizontalOffset: number, stageWidth: number): number {
  const revolution = 2 * Math.PI;
  return (start + horizontalOffset / Math.max(1, stageWidth) * revolution) % revolution;
}
