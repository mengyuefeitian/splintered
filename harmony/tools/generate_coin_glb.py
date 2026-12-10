"""Build prototype puzzle GLBs from the images supplied in this workspace."""
from io import BytesIO
from pathlib import Path
from PIL import Image, ImageDraw, ImageChops
import json
import math
import random
import struct

ROOT = Path(__file__).resolve().parents[2]
CAMERA_DISTANCE = 3.6
CAMERA_HALF_HEIGHT = 2.65
SHARD_THICKNESS = .018
CAP_SUBDIVISIONS = 10
# Layout budget (see tests/fragment-layout.test.py). Shards are pulled towards z=0
# until they sit inside a sphere of MAX_SHARD_RADIUS around the origin, which keeps
# them on screen for any rotation on a 0.42-aspect phone viewport. It is a soft target:
# a grid corner over transparent pixels can stay a few percent outside (the test
# checks the real on-screen limit, with margin).
OBJECT_RADIUS = .62      # farthest opaque pixel from the artifact centre, solved pose
DEPTH_RANGE = .55        # shard base depth is spread over [-DEPTH_RANGE, DEPTH_RANGE]
SLOPE_RANGE = (.6, 1.5)  # tilt of a shard, in plane units of depth per plane unit
MAX_SHARD_RADIUS = 1.02
MAX_VERTEX_Z = .7
OPAQUE_ALPHA = 96


def plane_transform(source: Image.Image) -> tuple[float, float, float]:
    """Return (centre_x, centre_y, scale): the opaque bbox centre in 0..1 image
    coordinates and the factor that makes the farthest opaque pixel sit at OBJECT_RADIUS."""
    image = source.convert('RGBA')
    image.thumbnail((512, 512))
    width, height = image.size
    size = max(width, height)
    left, top, right, bottom = image.getchannel('A').point(
        lambda value: 255 if value > OPAQUE_ALPHA else 0).getbbox()
    centre_x, centre_y = (left + right) / 2 / width, (top + bottom) / 2 / height
    alpha = image.getchannel('A').load()
    reach = max(math.hypot(((x + .5) / width - centre_x) * 2 * width / size,
                           ((y + .5) / height - centre_y) * 2 * height / size)
                for y in range(0, height, 2) for x in range(0, width, 2) if alpha[x, y] > OPAQUE_ALPHA)
    return centre_x, centre_y, OBJECT_RADIUS / reach

def puzzle_triangles(cells):
    """Tile the solved image with the level 004 triangle layout."""
    for row in range(cells):
        for col in range(cells):
            x0, x1 = col / cells, (col + 1) / cells
            y0, y1 = row / cells, (row + 1) / cells
            a, b, c, d = (x0, y0), (x1, y0), (x0, y1), (x1, y1)
            yield from ((a, b, d), (a, d, c)) if (row + col) % 2 == 0 else ((a, b, c), (b, d, c))


def choose_collection_shards(candidates):
    """Select textured faces spread across the actual puzzle image."""
    selected = []
    while candidates and len(selected) < 36:
        def rank(candidate):
            triangle, coverage, center = candidate
            separation = min((math.dist(center, other[2]) for other in selected), default=0)
            return coverage * (1 + separation * 1.7)

        chosen = max(candidates, key=rank)
        selected.append(chosen)
        candidates.remove(chosen)
    return [[round(value, 3) for vertex in triangle for value in vertex]
            for triangle, _, _ in selected]


def build(source_path: Path, level: int, cells: int = 5) -> list[list[float]]:
    source = Image.open(source_path).convert('RGBA')
    source.thumbnail((512, 512))
    texture = BytesIO()
    source.save(texture, format='PNG', optimize=True)
    width, height = source.size
    alpha = source.getchannel('A')
    positions, uvs = [], []
    size = max(width, height)
    candidates = []
    # A reproducible shuffle places neighboring image pieces at unrelated depths.
    rng = random.Random(level)
    for triangle in puzzle_triangles(cells):
        left = max(0, math.floor(min(x for x, _ in triangle) * width) - 1)
        top = max(0, math.floor(min(y for _, y in triangle) * height) - 1)
        right = min(width, math.ceil(max(x for x, _ in triangle) * width) + 1)
        bottom = min(height, math.ceil(max(y for _, y in triangle) * height) + 1)
        mask = Image.new('L', (right - left, bottom - top))
        ImageDraw.Draw(mask).polygon([(x * width - left, y * height - top)
                                      for x, y in triangle], fill=255)
        visible = ImageChops.multiply(alpha.crop((left, top, right, bottom)), mask)
        if visible.getbbox() is None:
            continue
        coverage = sum(visible.tobytes())
        center = tuple(sum(vertex[axis] for vertex in triangle) / 3 for axis in (0, 1))
        candidates.append((triangle, coverage, center))
    centre_x, centre_y, scale = plane_transform(source)

    def plane(x, y):
        return ((x - centre_x) * 2 * width / size * scale,
                (centre_y - y) * 2 * height / size * scale)

    def shard_radius(vertices):
        return max(math.hypot(math.hypot(px, py) * (CAMERA_DISTANCE - z) / CAMERA_DISTANCE, z)
                   for px, py, z in vertices)

    depths = [-DEPTH_RANGE + 2 * DEPTH_RANGE * (i + rng.random()) / len(candidates)
              for i in range(len(candidates))]
    rng.shuffle(depths)
    for (triangle, _, _), depth in zip(candidates, depths):
        direction = rng.uniform(0, math.tau)
        slope = rng.uniform(*SLOPE_RANGE)
        slope_x = slope * math.cos(direction)
        slope_y = slope * math.sin(direction)
        flat = [plane(x, y) for x, y in triangle]
        middle = tuple(sum(point[axis] for point in flat) / 3 for axis in (0, 1))
        # Pull the shard towards z=0 until it fits inside the on-screen sphere.
        for _ in range(60):
            vertices = [(px, py, depth + slope_x * (px - middle[0]) + slope_y * (py - middle[1]))
                        for px, py in flat]
            if shard_radius(vertices) <= MAX_SHARD_RADIUS and all(abs(z) <= MAX_VERTEX_Z for _, _, z in vertices):
                break
            depth, slope_x, slope_y = depth * .93, slope_x * .93, slope_y * .93
        for (x, y), (_, _, z) in zip(triangle, vertices):
            positions.extend((*plane(x, y), z))
            uvs.extend((x, y))

    # Both caps follow the same rays from the solve camera. The image meets
    # at the front; from behind, each shard's different depth shifts its image.
    solid = []
    cap_indices = []
    rim_indices = []
    (left, top), (right, bottom) = plane(0, 0), plane(1, 1)
    display = [left, top, 0, right, top, 0, left, bottom, 0, right, bottom, 0]
    solid_uvs = []
    n = CAP_SUBDIVISIONS
    corners = [(0, 0), (n, 0), (0, n)]
    grid = corners + [(i, j) for i in range(n + 1) for j in range(n + 1 - i)
                      if (i, j) not in corners]
    grid_index = {point: index for index, point in enumerate(grid)}
    for i in range(0, len(positions), 9):
        vertices = [positions[i + j:i + j + 3] for j in (0, 3, 6)]
        texture_corners = [uvs[2 * (i // 3 + j):2 * (i // 3 + j) + 2] for j in range(3)]
        front = len(solid) // 3
        back = front + len(grid)
        for thickness in (0, SHARD_THICKNESS):
            # Reciprocal depth is affine on a projected plane. The subdivided
            # cap is planar and reduces perspective UV drift across every seam.
            inverse_depths = [1 / (CAMERA_DISTANCE - z + thickness) for _, _, z in vertices]
            for a, b in grid:
                weights = ((n - a - b) / n, a / n, b / n)
                x, y = (sum(w * vertex[axis] for w, vertex in zip(weights, vertices)) for axis in (0, 1))
                depth = 1 / sum(w * inv for w, inv in zip(weights, inverse_depths))
                solid.extend((x * depth / CAMERA_DISTANCE, y * depth / CAMERA_DISTANCE, CAMERA_DISTANCE - depth))
                solid_uvs.extend(sum(w * uv[axis] for w, uv in zip(weights, texture_corners)) for axis in (0, 1))
        for a in range(n):
            for b in range(n - a):
                p, q, r = (grid_index[point] for point in ((a, b), (a + 1, b), (a, b + 1)))
                cap_indices.extend((front + p, front + r, front + q, back + p, back + q, back + r))
                if a + b < n - 1:
                    t = grid_index[(a + 1, b + 1)]
                    cap_indices.extend((front + q, front + r, front + t, back + q, back + t, back + r))
        for j in range(3):
            k = (j + 1) % 3
            rim_indices.extend((front + j, front + k, back + k,
                                front + j, back + k, back + j))

    binary = bytearray()
    views = []

    def add(payload, target=None):
        while len(binary) % 4:
            binary.append(0)
        offset = len(binary)
        binary.extend(payload)
        view = {'buffer': 0, 'byteOffset': offset, 'byteLength': len(payload)}
        if target:
            view['target'] = target
        views.append(view)
        return len(views) - 1

    accessors = []

    def add_positions(values):
        payload = struct.pack('<%sf' % len(values), *values)
        packed = struct.unpack('<%sf' % len(values), payload)
        accessors.append({'bufferView': add(payload, 34962), 'componentType': 5126,
                          'count': len(values) // 3, 'type': 'VEC3',
                          'min': [min(packed[i::3]) for i in range(3)],
                          'max': [max(packed[i::3]) for i in range(3)]})
        return len(accessors) - 1

    def add_uv(values):
        accessors.append({'bufferView': add(struct.pack('<%sf' % len(values), *values), 34962),
                          'componentType': 5126, 'count': len(values) // 2, 'type': 'VEC2'})
        return len(accessors) - 1

    def add_indices(values):
        accessors.append({'bufferView': add(struct.pack('<%sI' % len(values), *values), 34963),
                          'componentType': 5125, 'count': len(values), 'type': 'SCALAR'})
        return len(accessors) - 1

    solid_attrs = {'POSITION': add_positions(solid), 'TEXCOORD_0': add_uv(solid_uvs)}
    display_attrs = {'POSITION': add_positions(display), 'TEXCOORD_0': add_uv([0, 0, 1, 0, 0, 1, 1, 1])}
    cap = {'attributes': solid_attrs, 'indices': add_indices(cap_indices), 'material': 0}
    rim = {'attributes': solid_attrs, 'indices': add_indices(rim_indices), 'material': 1}
    flat = {'attributes': display_attrs, 'indices': add_indices([0, 2, 1, 1, 2, 3]), 'material': 2}
    img_view = add(texture.getvalue())

    def material(name, tint, double_sided, alpha_mode):
        return {'name': name, 'pbrMetallicRoughness': {
            'baseColorTexture': {'index': 0}, 'baseColorFactor': [tint, tint, tint, 1],
            'metallicFactor': 0, 'roughnessFactor': 1},
            'alphaMode': alpha_mode, 'doubleSided': double_sided, 'extensions': {'KHR_materials_unlit': {}}}

    gltf = {
        'asset': {'version': '2.0', 'generator': 'SpaceOdyssey puzzle generator'},
        'buffers': [{'byteLength': len(binary)}], 'bufferViews': views, 'accessors': accessors,
        'images': [{'bufferView': img_view, 'mimeType': 'image/png'}],
        'textures': [{'source': 0}], 'extensionsUsed': ['KHR_materials_unlit'],
        'materials': [material('shard_caps', 1, False, 'MASK'), material('shard_rims', .56, False, 'MASK'),
                      material('display', 1, True, 'BLEND')],
        'meshes': [{'name': 'solid_shards', 'primitives': [cap, rim]},
                   {'name': 'flat_display', 'primitives': [flat]}],
        'cameras': [{'type': 'perspective', 'perspective': {
            'yfov': 2 * math.atan(CAMERA_HALF_HEIGHT / CAMERA_DISTANCE), 'znear': .1, 'zfar': 10}}],
        'nodes': [{'name': 'puzzle_root', 'children': [2, 3]},
                  {'name': 'Camera', 'camera': 0, 'translation': [0, 0, CAMERA_DISTANCE]},
                  {'name': 'puzzle_shards', 'mesh': 0},
                  {'name': 'puzzle_display', 'mesh': 1}],
        'scenes': [{'nodes': [0, 1]}], 'scene': 0,
    }
    json_bytes = json.dumps(gltf, separators=(',', ':')).encode()
    json_bytes += b' ' * ((-len(json_bytes)) % 4)
    binary += b'\x00' * (-len(binary) % 4)
    header = struct.pack('<4sII', b'glTF', 2, 12 + 8 + len(json_bytes) + 8 + len(binary))
    output = ROOT / f'harmony/entry/src/main/resources/rawfile/level_{level:03d}.glb'
    output.write_bytes(header + struct.pack('<I4s', len(json_bytes), b'JSON') + json_bytes +
                       struct.pack('<I4s', len(binary), b'BIN\x00') + binary)
    print(output.name, len(cap_indices) // 3, 'triangles')
    return choose_collection_shards(candidates)

