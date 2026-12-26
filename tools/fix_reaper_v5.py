#!/usr/bin/env python3
"""Put the v4 underarm gusset back into rukia_reaper_rigged_v5_lite.glb.

v5 (added from GitHub) is v4 with the hand cloth on the hips reweighted to the
arm/sleeve chain and the 61 triangles that bridged hand cloth to robe removed.
That hand fix is kept. The 64 gusset triangles from tools/build_reaper_v4.py
were dropped in the same edit, which brings the open armpit back when the arms
rise, so this script appends those triangles again, in their v4 order, to the
end of the v5 index list. Vertices, weights, UVs and the v5 hand cut are not
touched.
"""
import json
import struct
from collections import Counter

V4 = "rukia_reaper_rigged_v4_lite.glb"
V5 = "rukia_reaper_rigged_v5_lite.glb"
GUSSET_START = 20090    # first vertex of the gusset added by build_reaper_v4.py


def read_glb(path):
    d = open(path, "rb").read()
    off = 12
    js = None
    binc = None
    while off < len(d):
        clen, ctype = struct.unpack_from("<II", d, off)
        off += 8
        chunk = d[off:off + clen]
        off += clen
        if ctype == 0x4E4F534A:
            js = json.loads(chunk)
        elif ctype == 0x004E4942:
            binc = bytearray(chunk)
    return js, binc


def index_info(js):
    a = js["accessors"][js["meshes"][0]["primitives"][0]["indices"]]
    bv = js["bufferViews"][a["bufferView"]]
    off = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    return a, bv, off


def indices(js, binc):
    a, _, off = index_info(js)
    return [struct.unpack_from("<H", binc, off + 2 * i)[0] for i in range(a["count"])]


def tris(ind):
    return [tuple(ind[i:i + 3]) for i in range(0, len(ind), 3)]


def main():
    j4, b4 = read_glb(V4)
    j5, b5 = read_glb(V5)
    i4 = indices(j4, b4)
    i5 = indices(j5, b5)
    if any(max(t) >= GUSSET_START for t in tris(i5)):
        print("gusset triangles already present; nothing to do")
        return
    seen = Counter(tuple(sorted(t)) for t in tris(i5))
    gusset = [t for t in tris(i4) if min(t) >= GUSSET_START and seen[tuple(sorted(t))] == 0]
    if not gusset:
        raise SystemExit("no gusset triangles found in v4")

    a5, bv5, off5 = index_info(j5)
    need = off5 + 2 * (len(i5) + 3 * len(gusset))
    if need > bv5["byteOffset"] + bv5["byteLength"]:
        raise SystemExit("v5 index buffer is too small for the gusset triangles")
    for k, t in enumerate(gusset):
        struct.pack_into("<3H", b5, off5 + 2 * (len(i5) + 3 * k), *t)
    a5["count"] = len(i5) + 3 * len(gusset)

    js_bytes = json.dumps(j5, separators=(",", ":")).encode("utf-8")
    while len(js_bytes) % 4:
        js_bytes += b" "
    total = 12 + 8 + len(js_bytes) + 8 + len(b5)
    with open(V5, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total))
        f.write(struct.pack("<II", len(js_bytes), 0x4E4F534A))
        f.write(js_bytes)
        f.write(struct.pack("<II", len(b5), 0x004E4942))
        f.write(b5)
    print(f"restored {len(gusset)} gusset triangles into {V5}: "
          f"{a5['count'] // 3} triangles, {total // 1024} KB")


if __name__ == "__main__":
    main()
