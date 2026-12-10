const palette = ['#ffe78d', '#ffbb65', '#ff7188', '#73d8cf', '#c9a6ff'];

export function makeTextParticles(points, width, height, random = Math.random) {
  return points.map((point, index) => ({
    targetX: point.x,
    targetY: point.y,
    driftX: (random() - .5) * 90,
    fallSpeed: -20 - random() * 35,
    radius: 1.7 + random() * 1.2,
    color: palette[index % palette.length],
  }));
}

export function rocketPosition(elapsedMs, width, height) {
  const progress = Math.min(1, Math.max(0, elapsedMs / 450));
  const eased = 1 - (1 - progress) ** 3;
  return { x: width / 2, y: height * .82 + (height * .2 - height * .82) * eased };
}

export function fireworkPosition(particle, elapsedMs, width, burstY) {
  if (elapsedMs < 450) return { x: width / 2, y: burstY, alpha: 0 };
  if (elapsedMs < 1050) {
    const progress = (elapsedMs - 450) / 600;
    const eased = 1 - (1 - progress) ** 3;
    return {
      x: width / 2 + (particle.targetX - width / 2) * eased,
      y: burstY + (particle.targetY - burstY) * eased,
      alpha: 1,
    };
  }
  if (elapsedMs < 1450) return { x: particle.targetX, y: particle.targetY, alpha: 1 };
  const fall = (elapsedMs - 1450) / 1000;
  return {
    x: particle.targetX + particle.driftX * fall,
    y: particle.targetY + particle.fallSpeed * fall + 220 * fall * fall,
    alpha: Math.max(0, 1 - fall / 1.5),
  };
}
