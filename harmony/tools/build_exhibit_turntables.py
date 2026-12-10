"""Build detail-only turntables from the supplied single-view artwork.

The rear reuses the supplied front texture. A shallow silhouette shell supplies a
visible side profile. The puzzle GLBs are independent assets.
"""

from bisect import bisect_right
from io import BytesIO
import json
import math
from pathlib import Path
import struct

from PIL import Image

from triceratops_model import triceratops
from ring_pommel_model import ring_pommel

ROOT = Path(__file__).resolve().parents[2]
ENTRY = ROOT / 'harmony/entry/src/main'
DESIGN = ROOT / 'design'
MANIFEST = DESIGN / 'SpaceOdyssey/LEVEL_MANIFEST.json'

# Horizontal sole samples in the tight, front-facing artwork. Their silhouettes
# give the sole heights; these are artwork coordinates, not anatomical 3D data.
SOLE_COLUMNS = {
    '004': (.238, .436, .554, .805),
    '027': (.182, .335, .469, .656),
    '028': (.273, .659),
    '031': (.137, .268, .39, .64),
}


class Exhibit:
    def __init__(self):
        self.binary = bytearray()
        self.views = []
        self.accessors = []
        self.images = []
        self.primitives = []
        self.materials = []

    def view(self, data, target=None):
        self.binary.extend(b'\0' * (-len(self.binary) % 4))
        item = {'buffer': 0, 'byteOffset': len(self.binary), 'byteLength': len(data)}
        if target:
            item['target'] = target
        self.binary.extend(data)
        self.views.append(item)
        return len(self.views) - 1

    def material(self, image, opacity='OPAQUE', tint=None):
        texture = BytesIO()
        image.save(texture, 'PNG', optimize=True)
        self.images.append({'bufferView': self.view(texture.getvalue()), 'mimeType': 'image/png'})
        return self.texture_material(len(self.images) - 1, opacity, tint)

    def texture_material(self, texture, opacity='OPAQUE', tint=None):
        self.materials.append({
            'extensions': {'KHR_materials_unlit': {}}, 'doubleSided': True,
            'alphaMode': opacity, 'alphaCutoff': .32,
            'pbrMetallicRoughness': {
                'baseColorTexture': {'index': texture},
                'baseColorFactor': tint or [1, 1, 1, 1],
                'metallicFactor': 0, 'roughnessFactor': 1
            },
        })
        return len(self.materials) - 1

    def mesh(self, positions, uv, indices, material):
        count = len(positions)
        coords = struct.pack('<%sf' % (count * 3), *(c for xyz in positions for c in xyz))
        packed = struct.unpack('<%sf' % (count * 3), coords)
        position = len(self.accessors)
        self.accessors.extend([
            {'bufferView': self.view(coords, 34962), 'componentType': 5126, 'count': count,
             'type': 'VEC3', 'min': [min(packed[i::3]) for i in range(3)],
             'max': [max(packed[i::3]) for i in range(3)]},
            {'bufferView': self.view(struct.pack('<%sf' % (count * 2),
                                                *(c for xy in uv for c in xy)), 34962),
             'componentType': 5126, 'count': count, 'type': 'VEC2'},
            {'bufferView': self.view(struct.pack('<%sI' % len(indices), *indices), 34963),
             'componentType': 5125, 'count': len(indices), 'type': 'SCALAR'},
        ])
        self.primitives.append({
            'attributes': {'POSITION': position, 'TEXCOORD_0': position + 1},
            'indices': position + 2, 'material': material,
        })

    def save(self, path):
        self.binary.extend(b'\0' * (-len(self.binary) % 4))
        document = {
            'asset': {'version': '2.0', 'generator': 'SpaceOdyssey exhibit turntable'},
            'extensionsUsed': ['KHR_materials_unlit'], 'scene': 0,
            'scenes': [{'nodes': [0]}],
            'nodes': [
                {'name': 'exhibit_turntable', 'children': [1]},
                {'name': 'exhibit_artifact', 'mesh': 0},
            ],
            'meshes': [{'primitives': self.primitives}],
            'materials': self.materials, 'images': self.images,
            'textures': [{'source': i} for i in range(len(self.images))],
            'accessors': self.accessors, 'bufferViews': self.views,
            'buffers': [{'byteLength': len(self.binary)}],
        }
        header = json.dumps(document, separators=(',', ':')).encode()
        header += b' ' * (-len(header) % 4)
        path.write_bytes(struct.pack('<4sII', b'glTF', 2, 28 + len(header) + len(self.binary)) +
                         struct.pack('<I4s', len(header), b'JSON') + header +
                         struct.pack('<I4s', len(self.binary), b'BIN\0') + self.binary)


def silhouette(exhibit, path, level):
    with Image.open(path) as image:
        source = image.convert('RGBA')
    alpha = source.getchannel('A').point(lambda value: 255 if value >= 88 else 0)
    source = source.crop(alpha.getbbox())
    source.thumbnail((512, 512), Image.Resampling.LANCZOS)
    source_width, source_height = source.size
    ratio = min(1.91 / source_width, 1.72 / source_height)
    width, height = source_width * ratio, source_height * ratio
    alpha = source.getchannel('A')
    columns = max(12, round(112 * width / max(width, height)))
    rows = max(12, round(112 * height / max(width, height)))
    occupancy = alpha.resize((columns, rows), Image.Resampling.BOX)
    filled = {(x, y) for y in range(rows) for x in range(columns) if occupancy.getpixel((x, y)) >= 33}
    sole_columns = SOLE_COLUMNS.get(level, ())
    floors = []
    for u in sole_columns:
        center = round(u * (source_width - 1))
        proximity = min(source_width // 35, center, source_width - 1 - center)
        floor_rows = [y for y in range(source_height)
                      if max(alpha.getpixel((x, y)) for x in range(center - proximity, center + proximity + 1)) >= 88]
        floors.append((max(floor_rows, default=source_height - 1) + 1) / source_height)
    floor_mean = sum(floors) / len(floors) if floors else 1

    def ground_profile(u):
        if not floors:
            return 1
        i = bisect_right(sole_columns, u)
        if i == 0 or i == len(floors):
            return floors[0] if i == 0 else floors[-1]
        t = (u - sole_columns[i - 1]) / (sole_columns[i] - sole_columns[i - 1])
        return floors[i - 1] + (floors[i] - floors[i - 1]) * t

    shell = .052 if path.parent.name == '古代钱币' else .065
    front_material = exhibit.material(source, 'MASK')
    rear_material = exhibit.texture_material(len(exhibit.images) - 1, 'MASK', [.72, .76, .88, 1])
    sample = source.resize((24, 24), Image.Resampling.BOX)
    opaque = [sample.getpixel((x, y))[:3] for y in range(24) for x in range(24)
              if sample.getpixel((x, y))[3] > 180]
    base = tuple(round(sum(rgb[i] for rgb in opaque) / max(1, len(opaque)) * .58) for i in range(3))
    edge_material = exhibit.material(Image.new('RGB', (2, 2), base))

    def position(u, v, side):
        floor = ground_profile(u)
        # Fade the sole correction into the original shape above the legs.
        leg_weight = max(0, min(1, (v - .57) / .29))
        y = max(.001, (1 - v + (floor - 1) * leg_weight) * height)
        depth = (floor - floor_mean) * height * 3.0 * leg_weight
        return ((u - .5) * width, y, depth + side * shell)

    for side, mat in ((1, front_material), (-1, rear_material)):
        pos, uv, indices = [], [], []
        corners = {}
        for x, y in sorted(filled):
            quad = []
            for i, j in ((0, 0), (1, 0), (1, 1), (0, 1)):
                key = x + i, y + j
                if key not in corners:
                    u, v = key[0] / columns, key[1] / rows
                    corners[key] = len(pos)
                    pos.append(position(u, v, side))
                    uv.append((u, v))
                quad.append(corners[key])
            a, b, c, d = quad
            indices.extend((a, b, c, a, c, d))
        exhibit.mesh(pos, uv, indices, mat)
    # Trace interpolated alpha contours rather than extruding the square grid cells.
    contour = alpha.resize((columns + 1, rows + 1), Image.Resampling.BILINEAR)
    threshold = 82

    def alpha_at(x, y):
        return contour.getpixel((x, y)) if 0 <= x <= columns and 0 <= y <= rows else 0

    pos, uv, indices = [], [], []
    for y in range(-1, rows + 1):
        for x in range(-1, columns + 1):
            points = ((x, y), (x + 1, y), (x + 1, y + 1), (x, y + 1))
            values = [alpha_at(*point) for point in points]
            cuts = []
            for i, (ax, ay) in enumerate(points):
                j = (i + 1) % 4
                if (values[i] >= threshold) == (values[j] >= threshold):
                    continue
                bx, by = points[j]
                t = (threshold - values[i]) / (values[j] - values[i])
                cuts.append(((ax + (bx - ax) * t) / columns, (ay + (by - ay) * t) / rows))
            for start, end in zip(cuts[::2], cuts[1::2]):
                k = len(pos)
                for side, (u, v) in ((1, start), (1, end), (-1, end), (-1, start)):
                    pos.append(position(u, v, side))
                    uv.append((.5, .5))
                indices.extend((k, k + 1, k + 2, k, k + 2, k + 3))
    exhibit.mesh(pos, uv, indices, edge_material)

    contact_shadows(exhibit, [
        ((u - .5) * width, (ground_profile(u) - floor_mean) * height * 3.0,
         *((.19, .22) if sole_columns else (.32, .19)))
        for u in sole_columns or (.5,)
    ])


def contact_shadows(exhibit, footprints):
    shadow = Image.new('RGBA', (48, 48))
    for x in range(shadow.width):
        for y in range(shadow.height):
            radius = math.hypot((x - 23.5) / 23.5, (y - 23.5) / 23.5)
            shadow.putpixel((x, y), (4, 10, 28, round(126 * max(0, 1 - radius) ** 1.5)))
    shadow_material = exhibit.material(shadow, 'BLEND')
    pos, uv, indices = [], [], []
    for x, z, dx, dz in footprints:
        k = len(pos)
        pos.extend(((x - dx, .003, z - dz), (x + dx, .003, z - dz),
                    (x + dx, .003, z + dz), (x - dx, .003, z + dz)))
        uv.extend(((0, 0), (1, 0), (1, 1), (0, 1)))
        indices.extend((k, k + 1, k + 2, k, k + 2, k + 3))
    exhibit.mesh(pos, uv, indices, shadow_material)


def build_exhibit(record):
    level = record['id']
    exhibit = Exhibit()
    if level == '004':
        contact_shadows(exhibit, triceratops(exhibit, DESIGN / record['source']))
    elif level == '006':
        contact_shadows(exhibit, ring_pommel(exhibit))
    else:
        silhouette(exhibit, DESIGN / record['source'], level)
    exhibit.save(ENTRY / f'resources/rawfile/exhibit_{level}.glb')


def main():
    records = json.loads(MANIFEST.read_text())
    assets = []
    for record in records:
        level = record['id']
        build_exhibit(record)
        assets.append(f"    case '{level}': return $rawfile('exhibit_{level}.glb');")
    (ENTRY / 'ets/core/ExhibitAssets.ets').write_text(
        '// Generated by tools/build_exhibit_turntables.py.\n'
        'export function exhibitModel(id: string): Resource {\n  switch (id) {\n' +
        '\n'.join(assets) + "\n    default: return $rawfile('exhibit_001.glb');\n  }\n}\n")


if __name__ == '__main__':
    main()
