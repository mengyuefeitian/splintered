"""Check that exhibit GLBs contain only the rotatable object and its contact shadows."""
import json
from pathlib import Path
import struct

ROOT = Path(__file__).resolve().parents[1]

for index in range(1, 59):
    path = ROOT / f'harmony/entry/src/main/resources/rawfile/exhibit_{index:03d}.glb'
    blob = path.read_bytes()
    magic, version, length = struct.unpack_from('<4sII', blob)
    assert (magic, version, length) == (b'glTF', 2, len(blob)), path
    count, kind = struct.unpack_from('<I4s', blob, 12)
    assert kind == b'JSON'
    asset = json.loads(blob[20:20 + count])
    parent, artifact = asset['nodes']
    assert asset['scenes'][0]['nodes'] == [0]
    assert parent['name'] == 'exhibit_turntable' and parent['children'] == [1]
    assert artifact['name'] == 'exhibit_artifact' and len(asset['meshes']) == 1
    exhibit = asset['meshes'][artifact['mesh']]['primitives']
    assert len(exhibit) == (23 if index == 4 else 2 if index == 6 else 4)
    shadow = asset['accessors'][exhibit[-1]['attributes']['POSITION']]
    assert abs(shadow['min'][1] - .003) < 1e-5 and shadow['min'][1] == shadow['max'][1]
    bounds = [asset['accessors'][p['attributes']['POSITION']] for p in exhibit[:-1]]
    assert min(b['min'][1] for b in bounds) >= 0
    assert max(b['max'][2] for b in bounds) - min(b['min'][2] for b in bounds) >= .10
    if index == 4:
        assert max(b['max'][2] for b in bounds) - min(b['min'][2] for b in bounds) > .7
        assert asset['accessors'][exhibit[0]['indices']]['count'] > 900
    if index in (1, 2, 5, *range(7, 17)):
        assert abs(max(b['max'][0] for b in bounds) + min(b['min'][0] for b in bounds)) <= .052

print('58 exhibit GLBs: centered coins, solid profiles, and contact shadows verified')
