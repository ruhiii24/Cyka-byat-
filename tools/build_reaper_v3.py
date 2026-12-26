#!/usr/bin/env python3
"""Build rukia_reaper_rigged_v3_lite.glb from rukia_reaper_rigged_v2_lite.glb.

Adds cloth bones and reweights the cloth. The old GLB is never changed:
  - 4 skirt tip bones (skirt.L.tip, skirt.R.tip, skirt.F.tip, skirt.B.tip),
    one child per skirt panel, so each panel can bend along its height.
  - 2 sleeve tip bones (sleeve.L.tip, sleeve.R.tip) under the existing
    (until now unused) sleeve bones, so the wide sleeves can hang and swing
    apart from the arm.
  - Skirt weights are shared between the root bone and its tip by height.
  - Forearm/hand cloth weights move to the sleeve chain, except the hands
    and cuffs close to the hand bone.

Everything else (mesh, triangles, UVs, normals, texture, material, the
original 26 joints, their rest transforms and inverse bind matrices) is
copied unchanged.
"""
import json
import math
import struct
import sys

SRC = "rukia_reaper_rigged_v2_lite.glb"
DST = "rukia_reaper_rigged_v3_lite.glb"

# Skirt tip bones: bind-space position, as a child of the panel root.
SKIRT_TIPS = {
    "skirt.L": ("skirt.L.tip", (0.150, -0.295, 0.006)),
    "skirt.R": ("skirt.R.tip", (-0.150, -0.295, 0.006)),
    "skirt.F": ("skirt.F.tip", (0.000, -0.300, 0.142)),
    "skirt.B": ("skirt.B.tip", (0.000, -0.310, -0.128)),
}
# Sleeve tip bones: bind-space position, as a child of the existing sleeve bone.
SLEEVE_TIPS = {
    "sleeve.L": ("sleeve.L.tip", (0.155, -0.055, 0.015)),
    "sleeve.R": ("sleeve.R.tip", (-0.155, -0.055, 0.015)),
}
# Skirt weight blend: full root weight at the top, full tip weight at the hem.
SKIRT_TOP_Y = -0.22
SKIRT_HEM_Y = -0.37
# Sleeve weight blend: top of the sleeve -> root, low hanging cloth -> tip.
SLEEVE_TOP_Y = 0.10
SLEEVE_LOW_Y = -0.14
# Hand bind positions; cuff vertices inside HAND_KEEP stay on the hand bone.
HANDS = {"L": (0.185, -0.118, 0.0), "R": (-0.185, -0.118, 0.0)}
HAND_KEEP = 0.06
HAND_FULL = 0.11
ARM_SIDE = {
    "L": ["upper_arm.L", "forearm.L", "hand.L"],
    "R": ["upper_arm.R", "forearm.R", "hand.R"],
}


def smoothstep(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3.0 - 2.0 * t)


def load_glb(path):
    data = open(path, "rb").read()
    magic, version, length = struct.unpack("<III", data[:12])
    assert magic == 0x46546C67 and version == 2
    off = 12
    js = None
    binc = b""
    while off < length:
        clen, ctype = struct.unpack("<II", data[off:off + 8])
        chunk = data[off + 8:off + 8 + clen]
        off += 8 + clen
        if ctype == 0x4E4F534A:
            js = json.loads(chunk)
        elif ctype == 0x004E4942:
            binc = chunk
    return js, bytearray(binc)


def accessor_view(js, ai):
    a = js["accessors"][ai]
    bv = js["bufferViews"][a["bufferView"]]
    return a, bv.get("byteOffset", 0) + a.get("byteOffset", 0), bv.get("byteStride")


def read_vec(js, binc, ai, fmt, n):
    a, off, stride = accessor_view(js, ai)
    size = struct.calcsize("<" + fmt) * n
    stride = stride or size
    return [struct.unpack_from("<" + fmt * n, binc, off + i * stride) for i in range(a["count"])]


# --- 4x4 helpers (column-major, as stored in glTF MAT4) --------------------------------------
def mat_from_rt(R, t):
    # R is 3x3 row-major; returns glTF column-major 4x4.
    return [
        R[0][0], R[1][0], R[2][0], 0.0,
        R[0][1], R[1][1], R[2][1], 0.0,
        R[0][2], R[1][2], R[2][2], 0.0,
        t[0], t[1], t[2], 1.0,
    ]


def inv_rt(M):
    R = [[M[0], M[4], M[8]], [M[1], M[5], M[9]], [M[2], M[6], M[10]]]
    t = [M[12], M[13], M[14]]
    Rt = [[R[j][i] for j in range(3)] for i in range(3)]
    ti = [-sum(Rt[i][j] * t[j] for j in range(3)) for i in range(3)]
    return Rt, ti


def mv(R, v):
    return [sum(R[i][j] * v[j] for j in range(3)) for i in range(3)]


def add(a, b):
    return [a[i] + b[i] for i in range(3)]


def sub(a, b):
    return [a[i] - b[i] for i in range(3)]


def dist(a, b):
    return math.sqrt(sum((a[i] - b[i]) ** 2 for i in range(3)))


def main():
    js, binc = load_glb(SRC)
    nodes = js["nodes"]
    skin = js["skins"][0]
    joints = skin["joints"]
    joint_names = [nodes[j]["name"] for j in joints]
    name_to_joint = {n: i for i, n in enumerate(joint_names)}

    ibm_acc = js["accessors"][skin["inverseBindMatrices"]]
    ibms = read_vec(js, binc, skin["inverseBindMatrices"], "f", 16)
    bind_R = {}
    bind_T = {}
    for i, M in enumerate(ibms):
        R, t = inv_rt(M)
        bind_R[i] = R
        bind_T[i] = t

    # --- Add new bones ----------------------------------------------------------------------
    new_ibms = [list(M) for M in ibms]
    for parent_name, (child_name, pos) in list(SKIRT_TIPS.items()) + list(SLEEVE_TIPS.items()):
        p = name_to_joint[parent_name]
        # bind_R is the parent's bind rotation (world -> bone gets its transpose); bind_T is its
        # world bind position. Child keeps the parent orientation.
        Rparent, tparent = bind_R[p], bind_T[p]
        A = [[Rparent[j][i] for j in range(3)] for i in range(3)]  # world -> bone rotation
        local = mv(A, sub(pos, tparent))
        child_node = len(nodes)
        nodes.append({"name": child_name, "translation": [round(v, 6) for v in local]})
        nodes[joints[p]].setdefault("children", []).append(child_node)
        new_joint = len(joints)
        joints.append(child_node)
        joint_names.append(child_name)
        name_to_joint[child_name] = new_joint
        # Inverse bind matrix = [world->bone rotation | -rotation * bind position].
        new_ibms.append(mat_from_rt(A, [-v for v in mv(A, pos)]))
        print(f"bone {child_name:14s} joint {new_joint:2d} parent {parent_name:8s} bind {[round(v, 3) for v in pos]}")

    # --- Reweight the mesh ------------------------------------------------------------------
    prim = js["meshes"][0]["primitives"][0]
    attrs = prim["attributes"]
    pos = read_vec(js, binc, attrs["POSITION"], "f", 3)
    old_j = read_vec(js, binc, attrs["JOINTS_0"], "B", 4)
    old_w = read_vec(js, binc, attrs["WEIGHTS_0"], "B", 4)
    nverts = len(pos)
    new_j = []
    new_w = []
    moved_skirt = 0
    moved_sleeve = 0
    for v in range(nverts):
        P = pos[v]
        w = {}
        for b, ww in zip(old_j[v], old_w[v]):
            if ww > 0:
                w[b] = w.get(b, 0.0) + ww / 255.0
        total = sum(w.values()) or 1.0
        for k in list(w):
            w[k] /= total

        # Skirt: split each panel's weight between its root bone and its tip by height.
        if any(joint_names[b] in SKIRT_TIPS for b in list(w)):
            t = smoothstep((SKIRT_TOP_Y - P[1]) / (SKIRT_TOP_Y - SKIRT_HEM_Y))
            if t > 0.001:
                moved_skirt += 1
            for root_name, (tip_name, _) in SKIRT_TIPS.items():
                ri = name_to_joint[root_name]
                if ri not in w:
                    continue
                wp = w.pop(ri)
                ti = name_to_joint[tip_name]
                if wp * t > 0.0:
                    w[ti] = w.get(ti, 0.0) + wp * t
                if wp * (1.0 - t) > 0.0:
                    w[ri] = w.get(ri, 0.0) + wp * (1.0 - t)

        # Sleeves: move forearm/hand cloth weights to the sleeve chain.
        for side in ("L", "R"):
            arm_share = sum(w.pop(name_to_joint[b], 0.0) for b in ARM_SIDE[side])
            if arm_share <= 0.0:
                continue
            d = dist(P, HANDS[side])
            f = smoothstep((d - HAND_KEEP) / (HAND_FULL - HAND_KEEP))
            keep = arm_share * (1.0 - f)
            moved = arm_share * f
            			# Keep the original arm distribution for the kept share (hands and cuffs).

            old_arm = {}
            for b, ww in zip(old_j[v], old_w[v]):
                if joint_names[b] in ARM_SIDE[side]:
                    old_arm[b] = ww / 255.0
            s_arm = sum(old_arm.values()) or 1.0
            for b, ww in old_arm.items():
                if keep > 0.0:
                    w[b] = w.get(b, 0.0) + keep * (ww / s_arm)
            if moved > 0.001:
                moved_sleeve += 1
                t = smoothstep((SLEEVE_TOP_Y - P[1]) / (SLEEVE_TOP_Y - SLEEVE_LOW_Y))
                root_i = name_to_joint["sleeve." + side]
                tip_i = name_to_joint["sleeve." + side + ".tip"]
                if moved * (1.0 - t) > 0.0:
                    w[root_i] = w.get(root_i, 0.0) + moved * (1.0 - t)
                if moved * t > 0.0:
                    w[tip_i] = w.get(tip_i, 0.0) + moved * t

        # Keep the four strongest weights and quantize to bytes.
        items = sorted(((b, ww) for b, ww in w.items() if ww > 0.0005), key=lambda kv: -kv[1])[:4]
        s = sum(ww for _, ww in items) or 1.0
        items = [(b, ww / s) for b, ww in items]
        vals = [int(round(ww * 255.0)) for _, ww in items]
        if vals:
            vals[0] += 255 - sum(vals)
        while len(items) < 4:
            items.append((0, 0.0))
            vals.append(0)
        new_j.append([items[k][0] for k in range(4)])
        new_w.append([max(0, min(255, v)) for v in vals])

    # --- Write the new arrays and IBMs at the end of the binary buffer ------------------------
    def pad4(b):
        while len(b) % 4:
            b.append(0)

    pad4(binc)
    new_bvs = []
    # JOINTS_0
    jbytes = b"".join(bytes(row) for row in new_j)
    bvs_j = len(js["bufferViews"])
    js["bufferViews"].append({"buffer": 0, "byteOffset": len(binc), "byteLength": len(jbytes), "target": 34962})
    binc += jbytes
    pad4(binc)
    # WEIGHTS_0
    wbytes = b"".join(bytes(row) for row in new_w)
    bvs_w = len(js["bufferViews"])
    js["bufferViews"].append({"buffer": 0, "byteOffset": len(binc), "byteLength": len(wbytes), "target": 34962})
    binc += wbytes
    pad4(binc)
    # Inverse bind matrices (old ones + new ones)
    ibm_bytes = b"".join(struct.pack("<16f", *M) for M in new_ibms)
    bvs_i = len(js["bufferViews"])
    js["bufferViews"].append({"buffer": 0, "byteOffset": len(binc), "byteLength": len(ibm_bytes)})
    binc += ibm_bytes
    pad4(binc)

    js["accessors"][attrs["JOINTS_0"]]["bufferView"] = bvs_j
    js["accessors"][attrs["JOINTS_0"]]["byteOffset"] = 0
    js["accessors"][attrs["WEIGHTS_0"]]["bufferView"] = bvs_w
    js["accessors"][attrs["WEIGHTS_0"]]["byteOffset"] = 0
    js["accessors"][skin["inverseBindMatrices"]]["bufferView"] = bvs_i
    js["accessors"][skin["inverseBindMatrices"]]["byteOffset"] = 0
    js["accessors"][skin["inverseBindMatrices"]]["count"] = len(new_ibms)
    js["buffers"][0]["byteLength"] = len(binc)

    # --- Pack GLB ---------------------------------------------------------------------------
    js_bytes = json.dumps(js, separators=(",", ":")).encode("utf-8")
    while len(js_bytes) % 4:
        js_bytes += b" "
    total = 12 + 8 + len(js_bytes) + 8 + len(binc)
    with open(DST, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total))
        f.write(struct.pack("<II", len(js_bytes), 0x4E4F534A))
        f.write(js_bytes)
        f.write(struct.pack("<II", len(binc), 0x004E4942))
        f.write(binc)
    print(f"wrote {DST}: {total // 1024} KB, {len(joints)} joints, "
          f"{nverts} verts, skirt verts touched {moved_skirt}, sleeve verts moved {moved_sleeve}")


if __name__ == "__main__":
    main()
