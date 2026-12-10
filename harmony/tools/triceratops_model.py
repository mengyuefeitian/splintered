"""Reconstruct the level 004 exhibit from photo-mapped anatomical volumes."""

from collections import deque
import math

from PIL import Image, ImageChops, ImageDraw, ImageFilter


# Coordinates follow the tightly cropped source artwork. Multiple overlapping
# volumes separate the limbs, horns, tail, head shield and torso in depth.
PARTS = (
    # Outline, center depth, maximum cross-section radius, reference sole.
    (((.22,.47),(.40,.32),(.61,.19),(.83,.25),(.91,.52),(.90,.65),(.79,.75),(.27,.78)), -.02,.39,None),
    (((.77,.40),(.86,.42),(1,.62),(1,.79),(.94,.81),(.77,.64)), -.20,.13,None),
    (((.29,.62),(.50,.65),(.52,.91),(.47,.96),(.34,.95),(.36,.83)), -.27,.11,.934),
    (((.71,.39),(.85,.38),(.89,.62),(.86,.73),(.91,1),(.70,1),(.72,.78),(.68,.64)), -.12,.16,.95),
    (((.21,.54),(.40,.53),(.39,.69),(.35,.78),(.35,1),(.16,1),(.19,.80)), .11,.12,.982),
    (((.56,.41),(.69,.44),(.70,.64),(.64,.79),(.66,1),(.47,1),(.51,.79),(.49,.58)), .28,.15,1),
    (((.20,0),(.57,0),(.57,.23),(.55,.36),(.49,.48),(.35,.57),(.22,.43),(.17,.26)), .12,.14,None),
    (((.14,.25),(.28,.23),(.40,.36),(.40,.56),(.33,.66),(.11,.71),(.08,.60),(.08,.42)), .19,.20,None),
    (((0,.1),(.05,.1),(.21,.27),(.23,.38),(.16,.42),(0,.18)), -.03,.066,None),
    (((.10,.05),(.19,.09),(.29,.24),(.33,.34),(.23,.37),(.14,.26)), .30,.075,None),
    (((.10,.30),(.15,.31),(.19,.40),(.17,.46),(.10,.46),(.08,.36)), .33,.045,None),
)


def distance_inside(mask):
    """Two-pass chamfer distance to the outline on a padded raster."""
    width, height = mask.size
    stride = width + 2
    values = [[0.0] * stride for _ in range(height + 2)]
    pixels = mask.load()
    diagonal = math.sqrt(2)
    for y in range(1, height + 1):
        for x in range(1, width + 1):
            if pixels[x - 1, y - 1] >= 128:
                above = values[y - 1]
                values[y][x] = min(values[y][x - 1], above[x],
                                   above[x - 1] + diagonal - 1, above[x + 1] + diagonal - 1) + 1
    for y in range(height, 0, -1):
        for x in range(width, 0, -1):
            below = values[y + 1]
            values[y][x] = min(values[y][x], values[y][x + 1] + 1, below[x] + 1,
                               below[x - 1] + diagonal, below[x + 1] + diagonal)
    return values


def extended_skin(source):
    """Pad the photo texture with adjacent skin so cutout pixels cannot bleed."""
    width, height = source.size
    opaque = source.getchannel('A').point(lambda a: 255 if a >= 244 else 0)
    colors = source.convert('RGB')
    color = colors.load()
    visited = opaque.load()
    edge = ImageChops.subtract(opaque, opaque.filter(ImageFilter.MinFilter(3)))
    queue = deque((x, y, 0) for y in range(height) for x in range(width)
                  if edge.getpixel((x, y)))
    while queue:
        x, y, distance = queue.popleft()
        if distance == 8:
            continue
        for u, v in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
            if 0 <= u < width and 0 <= v < height and not visited[u, v]:
                visited[u, v] = 255
                color[u, v] = color[x, y]
                queue.append((u, v, distance + 1))
    return colors


def triceratops(exhibit, path):
    with Image.open(path) as image:
        source = image.convert('RGBA')
    solid = source.getchannel('A').point(lambda a: 255 if a >= 110 else 0)
    source = source.crop(solid.getbbox())
    source.thumbnail((960, 960), Image.Resampling.LANCZOS)
    alpha = source.getchannel('A').point(lambda a: 255 if a >= 110 else 0)
    front_material = exhibit.material(extended_skin(source))
    rear_material = exhibit.texture_material(0, tint=[.85, .82, .78, 1])
    cols = 144
    rows = round(cols * source.height / source.width)
    height = 2.02 * source.height / source.width
    occupancy = alpha.resize((cols + 1, rows + 1), Image.Resampling.LANCZOS)
    part_masks = []
    for outline, _, _, _ in PARTS:
        mask = Image.new('L', occupancy.size)
        ImageDraw.Draw(mask).polygon([(x * cols, y * rows) for x, y in outline], fill=255)
        part_masks.append(ImageChops.multiply(mask, occupancy))

    # Preserve stray silhouette pixels such as the head shield spikes. Assign
    # them to the nearest existing part rather than adding a flat image layer.
    labels = Image.new('L', occupancy.size)
    for i, mask in enumerate(part_masks, 1):
        labels.paste(i, mask=mask.point(lambda a: 255 if a >= 128 else 0))
    owner = labels.load()
    boundary = deque((x, y) for y in range(rows + 1) for x in range(cols + 1) if owner[x, y])
    while boundary:
        x, y = boundary.popleft()
        for u, v in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
            if 0 <= u <= cols and 0 <= v <= rows and not owner[u, v] and occupancy.getpixel((u, v)) >= 128:
                owner[u, v] = owner[x, y]
                part_masks[owner[x, y] - 1].putpixel((u, v), 255)
                boundary.append((u, v))

    # Each cap is rounded to a shared zero-thickness contour. The two caps
    # close the part using the same boundary points, with distinct UV materials.
    for mask, (_, center, thickness, sole) in zip(part_masks, PARTS):
        distances = distance_inside(mask)
        maximum = max(map(max, distances))
        if maximum == 0:
            continue
        cells = []
        for y in range(-1, rows + 1):
            for x in range(-1, cols + 1):
                corners = ((x, y), (x+1, y), (x+1, y+1), (x, y+1))
                weights = [mask.getpixel((a, b)) - 127.5 if 0 <= a <= cols and 0 <= b <= rows
                           else -127.5 for a, b in corners]
                for ids in ((0,1,2), (0,2,3)):
                    polygon = []
                    for i, j in zip(ids, ids[1:] + ids[:1]):
                        a, b = corners[i]
                        if weights[i] > 0:
                            polygon.append((a, b, distances[b+1][a+1] - .65))
                        if (weights[i] > 0) != (weights[j] > 0):
                            c, d = corners[j]
                            share = weights[i] / (weights[i] - weights[j])
                            polygon.append((a + (c-a)*share, b + (d-b)*share, 0))
                    if len(polygon) >= 3:
                        cells.append(polygon)
        for sign, material in ((1, front_material), (-1, rear_material)):
            vertices, uvs, triangles, seen = [], [], [], {}
            for polygon in cells:
                indices = []
                for point in polygon:
                    if point not in seen:
                        x, y, distance = point
                        fx, fy = x / cols, y / rows
                        radius = math.sqrt(max(0, distance / maximum))
                        floor_correction = min(1, max(0, (fy - .62) / .3)) * (1 - sole) if sole else 0
                        seen[point] = len(vertices)
                        vertices.append(((fx - .5) * 2.02, max(0, (1 - fy - floor_correction) * height),
                                         center + sign * thickness * radius))
                        uvs.append((min(1, max(0, fx)), min(1, max(0, fy))))
                    indices.append(seen[point])
                for i in range(1, len(indices) - 1):
                    a, b, c = indices[0], indices[i], indices[i+1]
                    triangles.extend((a, c, b) if sign > 0 else (a, b, c))
            exhibit.mesh(vertices, uvs, triangles, material)

    return [((x - .5) * 2.02, z, .14, .12)
            for x, z in ((.26,.11), (.42,-.27), (.56,.28), (.80,-.12))]
