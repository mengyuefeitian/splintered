"""Display-only model of the level 006 bronze ring-pommel exhibit."""
import math

from PIL import Image


def ring_pommel(exhibit):
    vertices, uv, indices = [], [], []
    palette = [
        (105, 97, 77), (145, 135, 111), (193, 178, 143), (79, 75, 65),
        (111, 78, 44), (163, 119, 67), (194, 150, 88), (68, 47, 32),
    ]
    texture = Image.new('RGB', (len(palette) * 4, 4))
    for i, color in enumerate(palette):
        texture.paste(color, (i * 4, 0, (i + 1) * 4, 4))

    def face(points, color):
        k = len(vertices)
        for across, height, depth in points:
            # Lean the exhibit in its broadside plane, then show its bevel in
            # a shallow three-quarter pose on the default camera.
            x = across * .96 + (height - .94) * .28
            y = height * .96 - across * .28 + .008
            vertices.append((x * .92 + depth * .39, max(0, y), depth * .92 - x * .39))
            uv.append(((color + .5) / len(palette), .5))
        for j in range(1, len(points) - 1):
            indices.extend((k, k + j, k + j + 1))

    def connect(rings, colors):
        for first, second in zip(rings, rings[1:]):
            for i, color in enumerate(colors):
                j = (i + 1) % len(first)
                face((first[i], first[j], second[j], second[i]), color)

    blade = []
    for y, width, thickness in ((0, .001, .001), (.24, .069, .027),
                                (.68, .095, .039), (1.19, .091, .043)):
        blade.append(((width, y, 0), (width * .55, y, thickness * .45),
                      (-width * .73, y, thickness), (-width, y, thickness * .55),
                      (-width, y, -thickness * .55), (-width * .73, y, -thickness),
                      (width * .55, y, -thickness * .45)))
    connect(blade, (2, 1, 0, 3, 0, 1, 2))
    face(blade[0], 2)
    face(blade[-1], 0)

    def barrel(sections, colors):
        rings = [
            [(rx * math.cos(i * math.tau / 8), y, rz * math.sin(i * math.tau / 8))
             for i in range(8)] for y, rx, rz in sections
        ]
        connect(rings, colors)
        face(rings[0], colors[0])
        face(rings[-1], colors[-1])

    barrel(((1.16, .112, .064), (1.20, .147, .076), (1.25, .13, .062)), (4, 5, 6, 5, 4, 5, 6, 5))
    barrel(((1.23, .059, .063), (1.31, .065, .060), (1.57, .056, .054), (1.64, .063, .059)),
           (7, 4, 5, 4, 7, 4, 5, 4))
    for y in (1.27, 1.32, 1.38, 1.44, 1.50, 1.56, 1.61):
        barrel(((y, .061, .061), (y + .014, .064, .064)), (4, 5, 5, 4, 4, 5, 5, 4))

    ring = []
    for i in range(19):
        angle = i * math.tau / 18
        ring.append([
            ((.101 + .022 * math.cos(j * math.tau / 6)) * math.cos(angle),
             1.72 + (.101 + .022 * math.cos(j * math.tau / 6)) * math.sin(angle),
             .022 * math.sin(j * math.tau / 6)) for j in range(6)
        ])
    connect(ring, (5, 6, 4, 5, 6, 4))
    exhibit.mesh(vertices, uv, indices, exhibit.material(texture))
    return [(-.24, .10, .11, .10)]
