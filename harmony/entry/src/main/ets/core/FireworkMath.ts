export interface FireworkPoint { x: number; y: number; alpha: number }

export function fireworkStage(elapsed: number): string {
  if (elapsed < 450) return 'launch';
  if (elapsed < 1050) return 'form';
  if (elapsed < 1450) return 'hold';
  if (elapsed < 2600) return 'fall';
  return 'done';
}

export function particlePosition(targetX: number, targetY: number, driftX: number,
  elapsed: number, width: number, height: number): FireworkPoint {
  const startX = width / 2;
  const startY = height * .2;
  const stage = fireworkStage(elapsed);
  if (stage === 'launch') return { x: startX, y: startY, alpha: 0 };
  if (stage === 'form') {
    const t = (elapsed - 450) / 600;
    const eased = 1 - (1 - t) * (1 - t) * (1 - t);
    return { x: startX + (targetX - startX) * eased,
      y: startY + (targetY - startY) * eased, alpha: 1 };
  }
  if (stage === 'hold') return { x: targetX, y: targetY, alpha: 1 };
  const fall = (elapsed - 1450) / 1000;
  return { x: targetX + driftX * fall,
    y: targetY - 20 * fall + 220 * fall * fall,
    alpha: Math.max(0, 1 - fall / 1.5) };
}
