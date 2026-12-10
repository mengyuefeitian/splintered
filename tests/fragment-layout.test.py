"""Fragment layout contract: scattered shards must stay on screen for every rotation,
and every solved artifact must be presented at the same, centred size."""
import json
import math
import struct
from io import BytesIO
from pathlib import Path

from PIL import Image

root = Path(__file__).resolve().parents[1]
rawfile = root / 'harmony/entry/src/main/resources/rawfile'
CAMERA_DISTANCE = 3.6
CAMERA_HALF_HEIGHT = 2.65
NARROWEST_VIEW_ASPECT = 0.42      # width / height of the 3D area on the narrowest phone
OBJECT_RADIUS = 0.62              # farthest opaque pixel from the object centre, solved pose
OBJECT_RADIUS_TOLERANCE = 0.04
CLOUD_RADIUS = 0.94               # keep equal to CLOUD_RADIUS in SolvedLayout.ts (default zoom fits it)
SAFETY = 0.98                     # keep at least 2% of the viewport as margin


def load(level):
    data = (rawfile / f'level_{level:03d}.glb').read_bytes()
    json_length, _ = struct.unpack_from('<I4s', data, 12)
    gltf = json.loads(data[20:20 + json_length])
    start = 20 + json_length + 8

    def floats(index):
        accessor = gltf['accessors'][index]
        view = gltf['bufferViews'][accessor['bufferView']]
        return struct.unpack_from('<' + 'f' * (view['byteLength'] // 4), data, start + view['byteOffset'])

    nodes = {node['name']: node for node in gltf['nodes']}
    cap = gltf['meshes'][nodes['puzzle_shards']['mesh']]['primitives'][0]
    points = list(zip(*[iter(floats(cap['attributes']['POSITION']))] * 3))
    display = gltf['meshes'][nodes['puzzle_display']['mesh']]['primitives'][0]
    corners = list(zip(*[iter(floats(display['attributes']['POSITION']))] * 3))
    view = gltf['bufferViews'][gltf['images'][0]['bufferView']]
    image = Image.open(BytesIO(data[start + view['byteOffset']:start + view['byteOffset'] + view['byteLength']]))
    return points, corners, image.convert('RGBA')


def worst_screen_offset(radius):
    """Largest on-screen distance (at z=0 plane) of any point inside a sphere of this radius,
    over every possible rotation: R / sqrt(1 - (R/D)^2)."""
    return radius / math.sqrt(1 - (radius / CAMERA_DISTANCE) ** 2)


for level in range(1, 59):
    points, corners, image = load(level)

    # 1. Shards never leave the narrowest phone viewport, whatever the rotation.
    farthest = max(math.hypot(*point) for point in points)
    visible_half_width = CAMERA_HALF_HEIGHT * NARROWEST_VIEW_ASPECT
    assert worst_screen_offset(farthest) <= visible_half_width * SAFETY, \
        (level, 'shard cloud radius', round(farthest, 3))
    # The generator's radius budget is a soft target: a grid corner over transparent
    # pixels cannot be pulled in by depth alone. Keep the overshoot small and explicit.
    assert farthest <= 1.05, (level, 'shard cloud radius', round(farthest, 3))
    assert max(abs(point[2]) for point in points) <= .75, (level, 'shard depth')

    # The default zoom fits the 98th-percentile radius to the view width, so 98% of all
    # shard vertices stay on screen at that zoom for every rotation.
    radii = sorted(math.hypot(*point) for point in points)
    assert radii[int(len(radii) * .98)] <= CLOUD_RADIUS, (level, 'p98 radius', round(radii[int(len(radii) * .98)], 3))

    # 2. The solved artifact is presented at one consistent size on every level.
    left, top = corners[0][0], corners[0][1]
    right, bottom = corners[3][0], corners[3][1]
    alpha = image.getchannel('A')
    pixels = alpha.load()
    width, height = image.size
    reach = 0.0
    for y in range(0, height, 2):
        for x in range(0, width, 2):
            if pixels[x, y] > 96:
                px = left + (x + .5) / width * (right - left)
                py = top + (y + .5) / height * (bottom - top)
                reach = max(reach, math.hypot(px, py))
    assert abs(reach - OBJECT_RADIUS) <= OBJECT_RADIUS_TOLERANCE, \
        (level, 'solved object radius', round(reach, 3))

print('fragment layout checks passed')
