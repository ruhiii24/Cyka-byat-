#!/usr/bin/env python3
"""Build rukia_reaper_rigged_v4_lite.glb from rukia_reaper_rigged_v2_lite.glb.

Starts from the original GLB and adds everything v3 did:
  - 4 skirt tip bones (skirt.L.tip, skirt.R.tip, skirt.F.tip, skirt.B.tip),
    one child per skirt panel, so each panel can bend along its height.
  - 2 sleeve tip bones (sleeve.L.tip, sleeve.R.tip) under the existing
    (until now unused) sleeve bones, so the wide sleeves can hang and swing
    apart from the arm.
  - Skirt weights are shared between the root bone and its tip by height.
  - Forearm/hand cloth weights move to the sleeve chain, except the hands
    and cuffs close to the hand bone.

New in v4: an underarm gusset on each side, a small two-sided strip of cloth in
the arm hole. Its body edge copies the robe weights, its outer edge copies the
sleeve cloth weights. At rest it is hidden inside the sleeve tube against the
robe; when the arm lifts the outer edge rises with the sleeve and the strip
opens into a sheet from the robe side to the sleeve underside, so no gap or
see-through shows at the armpit.

Everything else (mesh, triangles, UVs, normals, texture, material, the
original 26 joints, their rest transforms and inverse bind matrices) is
copied unchanged.
"""
import json
import math
import struct
import sys

SRC = "rukia_reaper_rigged_v2_lite.glb"
DST = "rukia_reaper_rigged_v4_lite.glb"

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

# --- Underarm gusset ------------------------------------------------------------------------
# Arm-hole curve in bind space, as (y, z) on the left side, running from the front armpit
# down and around the side to the back armpit. x is measured from the robe surface.
ARM_HOLE = [
    (0.060, 0.058),
    (0.020, 0.066),
    (-0.022, 0.058),
    (-0.046, 0.032),
    (-0.052, 0.002),
    (-0.046, -0.026),
    (-0.012, -0.040),
    (0.028, -0.032),
    (0.060, -0.014),
]
TORSO_BONES = ("chest", "spine", "hips", "neck")
ARMPIT_INSET = 0.004     # body edge sits this far inside the robe surface (hidden at rest)
ARMPIT_GAP = 0.004       # arm-hole sleeve edge sits this far outside the robe surface
ARMPIT_SEARCH_Y = 0.022  # search box around an arm-hole point for robe / sleeve vertices
ARMPIT_SEARCH_Z = 0.026
# Plain grey robe cloth from the chest atlas area, so the gusset matches the kimono top (the
# sleeve's inner wall and the blue waist wrap would make it look like a dark lining).
GUSSET_UV = (0.105, 0.134)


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


def cross(a, b):
    return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]


def norm(v):
    l = math.sqrt(sum(c * c for c in v)) or 1.0
    return [c / l for c in v]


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

    # --- Underarm gusset --------------------------------------------------------------------
    uv_src = read_vec(js, binc, attrs["TEXCOORD_0"], "f", 2)
    col_src = read_vec(js, binc, attrs["COLOR_0"], "B", 4)
    bone_j = {n: name_to_joint[n] for n in joint_names}

    def weights_of(v):
        return {new_j[v][k]: new_w[v][k] / 255.0 for k in range(4) if new_w[v][k] > 0}

    def wsum(d, bones):
        return sum(ww for b, ww in d.items() if joint_names[b] in bones)

    body_w_g = {}
    for v in range(nverts):
        body_w_g[v] = weights_of(v)

    g_pos = []
    g_nrm = []
    g_uv = []
    g_col = []
    g_j = []
    g_w = []
    g_faces = []
    gusset_tris = 0
    for side, sign in (("L", 1.0), ("R", -1.0)):
        sleeve_chain = ("sleeve." + side, "sleeve." + side + ".tip", "shoulder." + side)
        # Source vertices on the robe side and on the sleeve inner wall that lies against it.
        robe_verts = []
        sleeve_verts = []
        for v in range(nverts):
            x, y, z = pos[v]
            if x * sign < 0.045 or abs(z) > 0.09 or y < -0.09 or y > 0.12 or x * sign > 0.13:
                continue
            wd = body_w_g[v]
            if wsum(wd, TORSO_BONES) > 0.75:
                robe_verts.append(v)
            if wsum(wd, sleeve_chain) > 0.5:
                sleeve_verts.append(v)
        if not robe_verts or not sleeve_verts:
            raise SystemExit(f"no robe/sleeve vertices found for side {side}")

        front = []   # (body_index, sleeve_index) for each arm-hole point, local gusset indices
        for (gy, gz) in ARM_HOLE:
            # Robe point: outermost robe vertex near this arm-hole point.
            cand = [v for v in robe_verts
                    if abs(pos[v][1] - gy) <= ARMPIT_SEARCH_Y and abs(pos[v][2] - gz) <= ARMPIT_SEARCH_Z]
            if not cand:
                cand = sorted(robe_verts, key=lambda v: dist(pos[v], (sign * 0.065, gy, gz)))[:6]
            body_src = max(cand, key=lambda v: pos[v][0] * sign)
            x_body = pos[body_src][0] * sign
            # Sleeve point: innermost sleeve-wall vertex near this arm-hole point.
            cand = [v for v in sleeve_verts
                    if abs(pos[v][1] - gy) <= ARMPIT_SEARCH_Y and abs(pos[v][2] - gz) <= ARMPIT_SEARCH_Z]
            if cand:
                slv_src = min(cand, key=lambda v: pos[v][0] * sign)
                x_wall = pos[slv_src][0] * sign
            else:
                slv_src = min(sleeve_verts, key=lambda v: dist(pos[v], (sign * (x_body + 0.01), gy, gz)))
                x_wall = pos[slv_src][0] * sign

            # Body edge: just inside the robe surface, robe weights.
            pb = [sign * (x_body - ARMPIT_INSET), gy, gz]
            # Sleeve edge: just outside the robe surface and under the sleeve wall, sleeve weights.
            xs = max(x_wall, x_body + ARMPIT_GAP) + ARMPIT_GAP
            ps = [sign * xs, gy, gz]

            ib = len(g_pos)
            g_pos.append(pb)
            g_nrm.append([0.0, 0.0, 0.0])
            g_uv.append(list(GUSSET_UV))
            g_col.append([255, 255, 255, 255])
            g_j.append(list(new_j[body_src]))
            g_w.append(list(new_w[body_src]))

            isl = len(g_pos)
            g_pos.append(ps)
            g_nrm.append([0.0, 0.0, 0.0])
            g_uv.append(list(GUSSET_UV))
            g_col.append([255, 255, 255, 255])
            g_j.append(list(new_j[slv_src]))
            g_w.append(list(new_w[slv_src]))
            front.append((ib, isl))

        # Front faces (winding so the normal points out to the side).
        face_start = len(g_faces)
        for i in range(len(front) - 1):
            b0, s0 = front[i]
            b1, s1 = front[i + 1]
            for tri in ((b0, b1, s1), (b0, s1, s0)):
                a0, a1, a2 = tri
                n = cross(sub(g_pos[a1], g_pos[a0]), sub(g_pos[a2], g_pos[a0]))
                if n[0] * sign < 0.0:
                    tri = (a0, a2, a1)
                g_faces.append((nverts + tri[0], nverts + tri[1], nverts + tri[2]))
                gusset_tris += 1
        side_faces = g_faces[face_start:]

        # Averaged vertex normals for this side's front vertices.
        accum = {}
        for (a0, a1, a2) in side_faces:
            n = cross(sub(g_pos[a1 - nverts], g_pos[a0 - nverts]), sub(g_pos[a2 - nverts], g_pos[a0 - nverts]))
            for a in (a0, a1, a2):
                cur = accum.setdefault(a, [0.0, 0.0, 0.0])
                cur[0] += n[0]
                cur[1] += n[1]
                cur[2] += n[2]
        for a, nrm_sum in accum.items():
            g_nrm[a - nverts] = norm(nrm_sum)

        # Back copies (same place, same weights, opposite normal and winding).
        back = {}
        for (ib, isl) in front:
            for a in (ib, isl):
                k = len(g_pos)
                g_pos.append(list(g_pos[a]))
                g_nrm.append([-c for c in g_nrm[a]])
                g_uv.append(list(g_uv[a]))
                g_col.append(list(g_col[a]))
                g_j.append(list(g_j[a]))
                g_w.append(list(g_w[a]))
                back[a] = k
        for (a0, a1, a2) in side_faces:
            g_faces.append((nverts + back[a0 - nverts], nverts + back[a2 - nverts], nverts + back[a1 - nverts]))
            gusset_tris += 1

    print(f"gusset: {len(g_pos)} new verts, {len(g_faces)} tris")

    all_j = new_j + g_j
    all_w = new_w + g_w
    all_pos = pos + g_pos
    total_verts = len(all_pos)

    # --- Write the new arrays and IBMs at the end of the binary buffer ------------------------
    def pad4(b):
        while len(b) % 4:
            b.append(0)

    pad4(binc)

    def append_bv(data, target=None):
        nonlocal binc
        bidx = len(js["bufferViews"])
        bv = {"buffer": 0, "byteOffset": len(binc), "byteLength": len(data)}
        if target is not None:
            bv["target"] = target
        js["bufferViews"].append(bv)
        binc += data
        pad4(binc)
        return bidx

    # Keep the original attribute bytes and append the gusset vertices.
    def old_bytes(ai):
        a, off, stride = accessor_view(js, ai)
        comp_sz = {5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4}[a["componentType"]]
        ncomp = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}[a["type"]]
        sz = comp_sz * ncomp
        assert stride in (None, sz), "interleaved buffer unsupported"
        return bytes(binc[off:off + a["count"] * sz]), a, sz

    def write_attr(attr, fmt, n, values, target=34962, normalized=None):
        ai = attrs[attr]
        raw, a, sz = old_bytes(ai)
        extra = b"".join(struct.pack("<" + fmt * n, *row) for row in values)
        bv = append_bv(raw + extra, target)
        a["bufferView"] = bv
        a["byteOffset"] = 0
        a["count"] = total_verts
        if attr == "POSITION":
            mn = [min(p[i] for p in all_pos) for i in range(3)]
            mx = [max(p[i] for p in all_pos) for i in range(3)]
            a["min"] = mn
            a["max"] = mx

    write_attr("POSITION", "f", 3, g_pos)
    write_attr("NORMAL", "f", 3, g_nrm)
    write_attr("TEXCOORD_0", "f", 2, g_uv)
    write_attr("COLOR_0", "B", 4, g_col)

    # Indices.
    idx_ai = prim["indices"]
    raw_idx, a_idx, _ = old_bytes(idx_ai)
    old_idx = read_vec(js, binc, idx_ai, "H", 1)
    extra_idx = b"".join(struct.pack("<3H", a, b, c) for (a, b, c) in g_faces)
    idx_bv = append_bv(raw_idx + extra_idx, 34963)
    a_idx["bufferView"] = idx_bv
    a_idx["byteOffset"] = 0
    a_idx["count"] = len(old_idx) + len(g_faces) * 3

    # JOINTS_0 / WEIGHTS_0 (bytes).
    jbytes = b"".join(bytes(row) for row in all_j)
    js["accessors"][attrs["JOINTS_0"]]["bufferView"] = append_bv(jbytes, 34962)
    js["accessors"][attrs["JOINTS_0"]]["byteOffset"] = 0
    js["accessors"][attrs["JOINTS_0"]]["count"] = total_verts
    wbytes = b"".join(bytes(row) for row in all_w)
    js["accessors"][attrs["WEIGHTS_0"]]["bufferView"] = append_bv(wbytes, 34962)
    js["accessors"][attrs["WEIGHTS_0"]]["byteOffset"] = 0
    js["accessors"][attrs["WEIGHTS_0"]]["count"] = total_verts
    # Inverse bind matrices (old ones + new ones).
    ibm_bytes = b"".join(struct.pack("<16f", *M) for M in new_ibms)
    js["accessors"][skin["inverseBindMatrices"]]["bufferView"] = append_bv(ibm_bytes)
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
          f"{nverts} verts (+{len(g_pos)} gusset), skirt verts touched {moved_skirt}, "
          f"sleeve verts moved {moved_sleeve}, gusset tris {gusset_tris}")


if __name__ == "__main__":
    main()
