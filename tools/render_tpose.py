#!/usr/bin/env python3
"""Software render of the rest (T) pose of a GLB from 4 sides. No GPU needed.

Usage: python tools/render_tpose.py [model.glb] [out_dir]
Needs numpy and pillow. Writes out/reaper_tpose_{front,back,left,right}.png and
out/reaper_tpose_4sides.png. It draws the mesh as-is (bind pose = T pose),
with the base colour texture and a simple headlight shade.
"""
import io
import json
import math
import os
import struct
import sys

import numpy as np
from PIL import Image

SRC = sys.argv[1] if len(sys.argv) > 1 else "rukia_reaper_rigged_v4_lite.glb"
OUT = sys.argv[2] if len(sys.argv) > 2 else "out"

d = open(SRC, "rb").read()
off = 12
js = None
binc = b""
while off < len(d):
    l, t = struct.unpack("<II", d[off:off + 8])
    c = d[off + 8:off + 8 + l]
    off += 8 + l
    if t == 0x4E4F534A:
        js = json.loads(c)
    elif t == 0x004E4942:
        binc = c


def acc(ai):
    a = js["accessors"][ai]
    bv = js["bufferViews"][a["bufferView"]]
    ct = {5120: "b", 5121: "B", 5122: "h", 5123: "H", 5125: "I", 5126: "f"}[a["componentType"]]
    nc = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}[a["type"]]
    sz = struct.calcsize(ct) * nc
    stride = bv.get("byteStride") or sz
    base = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    if stride == sz:
        arr = np.frombuffer(binc, dtype=np.dtype("<" + ct), count=a["count"] * nc, offset=base).reshape(a["count"], nc)
    else:
        arr = np.stack([np.frombuffer(binc, dtype=np.dtype("<" + ct), count=nc, offset=base + i * stride)
                        for i in range(a["count"])])
    arr = arr.astype(np.float64)
    if a.get("normalized"):
        arr /= {"B": 255.0, "H": 65535.0}[ct]
    return arr


p = js["meshes"][0]["primitives"][0]
pos = acc(p["attributes"]["POSITION"])
nrm = acc(p["attributes"]["NORMAL"])
uv = acc(p["attributes"]["TEXCOORD_0"])
col = acc(p["attributes"]["COLOR_0"]) if "COLOR_0" in p["attributes"] else np.ones((len(pos), 4))
idx = acc(p["indices"]).astype(np.int32).reshape(-1, 3)
# --hide=bone1,bone2: skip triangles whose 3 vertices are all ruled by a hidden bone (debug).
HIDE = set()
for _a in sys.argv:
    if _a.startswith("--hide="):
        HIDE = set(_a[7:].split(","))
_jn = None
if HIDE:
    _jw = acc(p["attributes"]["WEIGHTS_0"])
    _jj = acc(p["attributes"]["JOINTS_0"]).astype(np.int32)
    _names = [js["nodes"][j]["name"] for j in js["skins"][0]["joints"]]
    _dom = _names_arr = np.array(_names)[_jj[np.arange(len(pos)), np.argmax(_jw, axis=1)]]
    _hid = np.array([d in HIDE for d in _dom])
    idx = idx[~(_hid[idx[:, 0]] & _hid[idx[:, 1]] & _hid[idx[:, 2]])]
    print("hidden tris: left", len(idx))
REFIX = "--tpose" in sys.argv
CULL = "--cull" in sys.argv  # hide back faces like Godot's default material
OUT = "out" if (REFIX or len(sys.argv) < 3 or sys.argv[2].startswith("--")) else sys.argv[2]
for _a in sys.argv:
    if _a.startswith("--out="):
        OUT = _a[6:]


def trs(n):
    t = np.array(n.get("translation", [0, 0, 0]), float)
    x, y, z, w = n.get("rotation", [0, 0, 0, 1])
    s = np.array(n.get("scale", [1, 1, 1]), float)
    M = np.eye(4)
    M[:3, :3] = np.array([
        [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
        [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
        [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
    ]) @ np.diag(s)
    M[:3, 3] = t
    return M


def pose_tpose():
    """Lift both arms to horizontal (true T pose) and skin the mesh."""
    global SHOULDER_SHARE
    SHOULDER_SHARE = 0.35
    for _a in sys.argv:
        if _a.startswith("--shoulder="):
            SHOULDER_SHARE = float(_a[11:])
    nodes = js["nodes"]
    parent = {}
    for i, n in enumerate(nodes):
        for c in n.get("children", []):
            parent[c] = i
    glob = {}

    def g(i):
        if i not in glob:
            m = trs(nodes[i])
            glob[i] = g(parent[i]) @ m if i in parent else m
        return glob[i]

    for i in range(len(nodes)):
        g(i)
    by_name = {n.get("name"): i for i, n in enumerate(nodes)}
    skin = js["skins"][0]
    joints = skin["joints"]
    ibm = acc(skin["inverseBindMatrices"]).reshape(-1, 4, 4).transpose(0, 2, 1)  # to row-major
    posed = dict(glob)
    hl = glob[by_name["hand.L"]][:3, 3]
    hr = glob[by_name["hand.R"]][:3, 3]

    def zrot(th, pv):
        c, s = math.cos(th), math.sin(th)
        R = np.array([[c, -s, 0, 0], [s, c, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1.0]])
        T1 = np.eye(4)
        T1[:3, 3] = pv
        T0 = np.eye(4)
        T0[:3, 3] = -pv
        return T1 @ R @ T0

    for side, target in (("L", 0.0), ("R", np.pi)):
        ua = by_name["upper_arm." + side]
        sh = by_name["shoulder." + side]
        pv = glob[ua][:3, 3]
        hand = hl if side == "L" else hr
        d = hand - pv
        ang = math.atan2(d[1], d[0])
        dz = math.pi if side == "R" else 0.0
        if side == "R" and ang < 0:
            dz = -math.pi
        th = dz - ang
        # choose the smaller turn
        while th > math.pi / 2:
            th -= math.pi
        while th < -math.pi / 2:
            th += math.pi
        # Share part of the lift with the shoulder (clavicle) bone, as real rigs do.
        A_sh = zrot(th * SHOULDER_SHARE, glob[sh][:3, 3])
        A_ua = zrot(th * (1.0 - SHOULDER_SHARE), pv)
        stack = [sh]
        while stack:
            j = stack.pop()
            posed[j] = A_sh @ glob[j]
            stack.extend(nodes[j].get("children", []))
        stack = [ua]
        while stack:
            j = stack.pop()
            posed[j] = A_ua @ posed[j]
            stack.extend(nodes[j].get("children", []))
        print("arm", side, "turn deg", round(math.degrees(th), 1),
              "shoulder", round(math.degrees(th * SHOULDER_SHARE), 1))
    M = []
    for j in joints:
        M.append(posed[j] @ ibm[len(M)])
    M = np.array(M)
    J = acc(p["attributes"]["JOINTS_0"]).astype(np.int32)
    Wt = acc(p["attributes"]["WEIGHTS_0"])
    if not js["accessors"][p["attributes"]["WEIGHTS_0"]].get("normalized") and Wt.max() > 1.5:
        Wt = Wt / Wt.sum(1, keepdims=True)
    Wt = Wt / np.clip(Wt.sum(1, keepdims=True), 1e-9, None)
    H = np.c_[pos, np.ones(len(pos))]
    P = np.zeros((len(pos), 3))
    N = np.zeros((len(pos), 3))
    for k in range(J.shape[1]):
        Mk = M[J[:, k]]  # (n,4,4)
        P += Wt[:, k, None] * np.einsum("nij,nj->ni", Mk[:, :3], H)
        Rk = Mk[:, :3, :3] / np.cbrt(abs(np.linalg.det(Mk[:, :3, :3])))[:, None, None]
        N += Wt[:, k, None] * np.einsum("nij,nj->ni", Rk, nrm)
    N /= np.clip(np.linalg.norm(N, axis=1, keepdims=True), 1e-9, None)
    return P, N


if REFIX:
    pos, nrm = pose_tpose()

mat = js["materials"][p["material"]]
img = js["images"][js["textures"][mat["pbrMetallicRoughness"]["baseColorTexture"]["index"]]["source"]]
bv = js["bufferViews"][img["bufferView"]]
tex = Image.open(io.BytesIO(binc[bv.get("byteOffset", 0):bv.get("byteOffset", 0) + bv["byteLength"]])).convert("RGB")
T = np.asarray(tex, dtype=np.float32) / 255.0
TH, TW = T.shape[:2]
print("verts", len(pos), "tris", len(idx), "texture", TW, TH)

W, H = 720, 1080
SCALE = 0.86 * H / (pos[:, 1].max() - pos[:, 1].min())  # px per metre
CY = (pos[:, 1].max() + pos[:, 1].min()) * 0.5


def render(right, camdir):
    """right: screen-right axis, camdir: axis pointing from model to camera."""
    right = np.asarray(right, float)
    camdir = np.asarray(camdir, float)
    up = np.cross(camdir, right)
    if up[1] < 0:
        up = -up
    x0 = (pos @ right) * SCALE + W * 0.5
    y0 = H * 0.5 - (pos[:, 1] - CY) * SCALE
    z0 = pos @ camdir
    nv = np.stack([nrm @ right, nrm @ up, nrm @ camdir], 1)
    L = np.array([-0.35, 0.55, 0.75])
    L /= np.linalg.norm(L)
    shade = 0.42 + 0.68 * np.clip(nv @ L, 0, 1)
    front = nv[:, 2] > 0.0
    tu = np.clip((uv[:, 0] % 1.0) * (TW - 1), 0, TW - 1)
    tv = np.clip((uv[:, 1] % 1.0) * (TH - 1), 0, TH - 1)
    tcol = np.clip(T[tv.astype(np.int32), tu.astype(np.int32)] * col[:, :3], 0, 1)

    img_out = np.full((H, W, 3), 0.20, dtype=np.float32)
    zbuf = np.full((H, W), -1e9, dtype=np.float32)

    for a, b, c in idx:
        ax, bx, cx = x0[a], x0[b], x0[c]
        ay, by, cy = y0[a], y0[b], y0[c]
        az, bz, cz = z0[a], z0[b], z0[c]
        minx = max(int(np.floor(min(ax, bx, cx))), 0)
        maxx = min(int(np.ceil(max(ax, bx, cx))), W - 1)
        miny = max(int(np.floor(min(ay, by, cy))), 0)
        maxy = min(int(np.ceil(max(ay, by, cy))), H - 1)
        if minx > maxx or miny > maxy:
            continue
        area = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
        if abs(area) < 1e-9:
            continue
        # glTF front faces are CCW; with screen y down they have a negative area.
        if CULL and area > 0.0:
            continue
        xs = np.arange(minx, maxx + 1) + 0.5
        ys = np.arange(miny, maxy + 1) + 0.5
        X, Y = np.meshgrid(xs, ys)
        w0 = ((bx - ax) * (Y - ay) - (by - ay) * (X - ax)) / area
        w1 = ((X - ax) * (cy - ay) - (Y - ay) * (cx - ax)) / area
        w2 = 1.0 - w0 - w1
        inside = (w0 >= 0) & (w1 >= 0) & (w2 >= 0)
        if not inside.any():
            continue
        z = w0 * az + w1 * bz + w2 * cz
        sub = zbuf[miny:maxy + 1, minx:maxx + 1]
        m = inside & (z > sub)
        if not m.any():
            continue
        sub[m] = z[m]
        sh = w0 * shade[a] + w1 * shade[b] + w2 * shade[c]
        cc = w0[..., None] * tcol[a] + w1[..., None] * tcol[b] + w2[..., None] * tcol[c]
        rgb = np.clip(cc * sh[..., None], 0, 1)
        img_out[miny:maxy + 1, minx:maxx + 1][m] = rgb[m]
    return (np.power(img_out, 1 / 2.2) * 255).astype(np.uint8)


views = {
    "front": ([1, 0, 0], [0, 0, 1]),
    "back": ([-1, 0, 0], [0, 0, -1]),
    "left": ([0, 0, -1], [1, 0, 0]),
    "right": ([0, 0, 1], [-1, 0, 0]),
}
os.makedirs(OUT, exist_ok=True)
tiles = []
for name, (r, c) in views.items():
    im = Image.fromarray(render(r, c))
    tag = "T" if REFIX else "rest"
    im.save(f"{OUT}/reaper_tpose_{tag}_{name}.png")
    tiles.append(im)
    print("wrote", name)
sheet = Image.new("RGB", (W * 4, H), (20, 20, 20))
for i, im in enumerate(tiles):
    sheet.paste(im, (i * W, 0))
sheet = sheet.resize((W * 2, H // 2), Image.LANCZOS)
sheet.save(f"{OUT}/reaper_tpose_{'Tpose' if REFIX else 'rest'}_4sides.png")
print("done")
