from pathlib import Path
from io import BytesIO
import json, struct
from math import hypot
from PIL import Image, ImageDraw
root = Path(__file__).resolve().parents[1]
catalog = root / 'harmony/entry/src/main/ets/core/LevelCatalog.ts'
levels = [json.loads(line.strip().rstrip(',')) for line in catalog.read_text().splitlines()
          if line.lstrip().startswith('{"id":')]
assert len(levels) == 58
for level, spec in enumerate(levels, 1):
    p = root / f'harmony/entry/src/main/resources/rawfile/level_{level:03d}.glb'
    b = p.read_bytes()
    magic, version, length = struct.unpack_from('<4sII', b)
    assert (magic, version, length) == (b'glTF', 2, len(b))
    json_length, json_kind = struct.unpack_from('<I4s', b, 12)
    assert json_kind == b'JSON'
    g = json.loads(b[20:20 + json_length])
    assert g['asset']['version'] == '2.0'
    assert {'puzzle_root', 'Camera'} <= {n['name'] for n in g['nodes']}
    nodes = {node['name']: node for node in g['nodes']}
    assert nodes['puzzle_root']['children'] == [
        g['nodes'].index(nodes['puzzle_shards']), g['nodes'].index(nodes['puzzle_display'])
    ]
    cap, rim = g['meshes'][nodes['puzzle_shards']['mesh']]['primitives']
    assert cap['attributes'] == rim['attributes']
    for primitive in (cap, rim):
        material = g['materials'][primitive['material']]
        assert material['pbrMetallicRoughness']['baseColorTexture']['index'] == 0
        assert material['alphaMode'] == 'MASK' and not material['doubleSided']
    assert g['cameras'][0]['type'] == 'perspective'
    distance = nodes['Camera']['translation'][2]
    bin_start = 20 + json_length + 8

    def floats(index):
        accessor = g['accessors'][index]
        view = g['bufferViews'][accessor['bufferView']]
        return struct.unpack_from('<' + 'f' * (view['byteLength'] // 4), b, bin_start + view['byteOffset'])

    points = list(zip(*[iter(floats(cap['attributes']['POSITION']))] * 3))
    flat = list(zip(*[iter(floats(2))] * 3))
    display = g['meshes'][nodes['puzzle_display']['mesh']]['primitives'][0]
    assert len(flat) == 4 and all(z == 0 for _, _, z in flat)
    assert g['accessors'][display['indices']]['count'] == 6
    assert floats(display['attributes']['TEXCOORD_0']) == (0, 0, 1, 0, 0, 1, 1, 1)
    shard_uvs = floats(cap['attributes']['TEXCOORD_0'])
    n = 10
    stride = (n + 1) * (n + 2) // 2
    shard_count = len(points) // (2 * stride)
    assert g['accessors'][cap['indices']]['count'] == shard_count * n * n * 6
    assert g['accessors'][rim['indices']]['count'] == shard_count * 18
    for i in range(0, len(points), 2 * stride):
        for j in range(stride):
            front, back = points[i+j], points[i+j+stride]
            u, v = shard_uvs[2*(i+j):2*(i+j)+2]
            target_x = flat[0][0] + u * (flat[1][0] - flat[0][0])
            target_y = flat[0][1] + v * (flat[2][1] - flat[0][1])
            assert front[2] > back[2]
            for x, y, z in (front, back):
                assert hypot(x * distance / (distance-z) - target_x,
                             y * distance / (distance-z) - target_y) < 1e-6
    # Perspective-correct GPU interpolation must also align inside each face.
    cap_view = g['bufferViews'][g['accessors'][cap['indices']]['bufferView']]
    triangles = struct.unpack_from('<' + 'I' * (cap_view['byteLength'] // 4),
                                   b, bin_start + cap_view['byteOffset'])
    for offset in range(0, len(triangles), 3):
        corners = triangles[offset:offset+3]
        weights = [1 / (distance - points[k][2]) for k in corners]
        for axis in (0, 1):
            values = [shard_uvs[2*k+axis] for k in corners]
            projected = sum(v * w for v, w in zip(values, weights)) / sum(weights)
            assert abs(projected - sum(values) / 3) < .001, level
    # A half-turn cannot reproduce the front registration: the recovered
    # mirrored image scale now depends on each fragment's depth.
    rear_scales = [(distance-z)/(distance+z) for x, y, z in points if hypot(x, y) > .2]
    assert max(rear_scales) - min(rear_scales) > .65, level
    coordinates = [v for x in range(0, len(points), 2 * stride) for point in points[x:x + 3] for v in point]
    # Independent face normals keep the entire puzzle from going edge-on.
    normals = []
    for i in range(0, len(coordinates), 9):
        origin = coordinates[i:i+3]
        u = tuple(y - x for x, y in zip(origin, coordinates[i+3:i+6]))
        v = tuple(y - x for x, y in zip(origin, coordinates[i+6:i+9]))
        n = tuple(u[(j+1)%3]*v[(j+2)%3] - u[(j+2)%3]*v[(j+1)%3] for j in range(3))
        length = hypot(*n)
        assert length > 1e-6, level
        normals.append(tuple(x / length for x in n))
    assert len({tuple(round(x, 2) for x in n) for n in normals}) >= 10, level
    for axis in (0, 1):
        assert any(abs(n[axis]) > .25 for n in normals), (level, axis)
    depths = coordinates[2::3]
    shard_centers = [sum(depths[i:i+3]) / 3 for i in range(0, len(depths), 3)]
    assert min(shard_centers) < -1.4 and max(shard_centers) > 1.4, level
    assert all(any(lo <= z < lo + .86 for z in shard_centers)
               for lo in (-1.72, -.86, 0, .86)), level
    assert sum(hypot(*normal[:2]) > .5 for normal in normals) >= len(normals) / 2, level
    assert max(hypot(*point) for point in points) < distance - .1, level
    for axis in range(3):
        values = [point[axis] for point in points]
        assert g['accessors'][0]['min'][axis] == min(values)
        assert g['accessors'][0]['max'][axis] == max(values)
    image_view = g['bufferViews'][g['images'][0]['bufferView']]
    image = Image.open(BytesIO(b[bin_start + image_view['byteOffset']:
                                 bin_start + image_view['byteOffset'] + image_view['byteLength']])).convert('RGBA')
    uv = tuple(v for i in range(0, len(shard_uvs), 4 * stride) for v in shard_uvs[i:i+6])
    actual_faces = {tuple(round(value, 3) for value in uv[i:i+6]) for i in range(0, len(uv), 6)}
    selected = {tuple(face) for face in spec['collectShards']}
    assert len(selected) == min(36, len(actual_faces)) and selected <= actual_faces, level
    cover = Image.new('1', image.size)
    draw = ImageDraw.Draw(cover)
    for index in range(0, len(uv), 6):
        draw.polygon([(uv[index + corner * 2] * image.width,
                       uv[index + corner * 2 + 1] * image.height) for corner in range(3)], fill=1)
    alpha = image.getchannel('A')
    opaque = sum(value > 20 for value in alpha.tobytes())
    lost = sum(a > 20 and not c for a, c in zip(alpha.tobytes(), cover.convert('L').tobytes()))
    assert opaque == 0 or lost / opaque < .015, (level, lost, opaque)
    for view in g['bufferViews']:
        assert view['byteOffset'] + view['byteLength'] <= g['buffers'][0]['byteLength']
print('GLB structure checks passed')
media = root / 'harmony/entry/src/main/resources/base/media'
for name in ('foreground.png', 'background.png'):
    icon = Image.open(media / name).convert('RGBA')
    assert icon.size == (1024, 1024)
assert Image.open(media / 'background.png').convert('RGBA').getchannel('A').getextrema() == (255, 255)
print('layered icon checks passed')
sky = Image.open(root / 'harmony/entry/src/main/resources/rawfile/puzzle_sky.png').convert('RGB')
assert sky.height > sky.width
assert sum(sky.resize((1, 1)).getpixel((0, 0))) / 3 < 80
print('puzzle sky checks passed')
