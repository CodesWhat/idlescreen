"""Run with Blender in background mode. Each disconnected part is a closed shell."""

import bpy
import bmesh
import json
from mathutils.bvhtree import BVHTree
from math import sin, cos, tau
from mathutils import Vector as V
from pathlib import Path

root = (
    Path(__file__).resolve().parents[2]
    / "Products/IdleScreenApp/KeyboardGame/Resources/Meshes"
)
root.mkdir(exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
WHITE, GREEN, PURPLE, ORANGE, BLUE, INK, UMBER, OCEAN = range(8)
materials = []
for name, c in zip(
    ("Porcelain", "Green", "Purple", "Orange", "Blue", "Ink", "Umber", "Ocean"),
    ("fffafa", "5fff69", "bb78ff", "ff9d36", "50bcff", "101329", "a34516", "1f4d9b"),
):
    material = bpy.data.materials.new(name)
    materials.append(material)
    material.diffuse_color = [
        ((int(c[i : i + 2], 16) / 255) ** 2.2) for i in (0, 2, 4)
    ] + [1.0]


verts, faces, colors, pupils = [], [], [], []


def mark_eye():
    pupils.append(len(faces))


def start():
    verts.clear()
    faces.clear()
    colors.clear()
    pupils.clear()


def points(p):
    a = len(verts)
    verts.extend(map(V, p))
    return list(range(a, len(verts)))


def face(indices, c):
    faces.append(indices)
    colors.append(c)


def loft(rings, color, *, ends=None):
    ids = [points(r) for r in rings]
    n = len(ids[0])
    for i, r in enumerate(ids):
        assert len(r) == n
        for j, a in enumerate(r):
            b = r[(j + 1) % n]
            if i == 0:
                continue
            d, e = ids[i - 1][j], ids[i - 1][(j + 1) % n]
            face([d, e, b, a], color(i - 1, j) if callable(color) else color)
    caps = ends or (color, color)
    face(ids[0][::-1], caps[0])
    face(ids[-1], caps[1])
    return ids


def polygon(p, delta, c, **kw):
    return loft([p, [V(v) + V(delta) for v in p]], c, **kw)


def box(x, y, z, w, length, h, c, **kw):
    polygon(
        [
            (x + sx * w / 2, y + sy * length / 2, z - h / 2)
            for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))
        ],
        (0, 0, h),
        c,
        **kw,
    )


def rings_z(profile, n=8, offset=0):
    return [
        [(x + rx * sin(t), y - ry * cos(t), z) for t in angles(n, offset)]
        for x, y, z, rx, ry in profile
    ]


def angles(n, offset=0):
    return [tau * (i + offset) / n for i in range(n)]


def tube(path, n, c, axis=(1, 0, 0), **kw):
    centers = [V(p[:3]) for p in path]
    rings = []
    for i, pt in enumerate(centers):
        d = (centers[min(i + 1, len(path) - 1)] - centers[max(0, i - 1)]).normalized()
        a = d.cross(V(axis)).normalized()
        b = d.cross(a)
        rings.append(
            [pt + path[i][3] * (a * cos(t) + b * sin(t)) for t in angles(n, 0.5)]
        )
    return loft(rings, c, **kw)


def spike(base, tip, c, side=None):
    ids = points(base)
    u = points([tip])[0]
    face(ids, c)
    for j, a in enumerate(ids):
        face([a, ids[(j + 1) % len(ids)], u], side[j] if side else c)


def check_shells(vs, tris):
    # Separate pieces may overlap, but a single shell may not cross itself.
    assert 80 <= len(tris) <= 400, len(tris)
    groups = [{i} for i in range(len(vs))]
    for tri in tris:
        combined = set.union(*(groups[i] for i in tri))
        for i in combined:
            groups[i] = combined
    tree = BVHTree.FromPolygons(vs, tris, all_triangles=True)
    for i, j in tree.overlap(tree):
        if i < j and groups[tris[i][0]] == groups[tris[j][0]]:
            assert set(tris[i]).intersection(tris[j]), (i, j)
    for shell in set(map(frozenset, groups)):
        assert (
            sum(
                V(vs[a]).dot(V(vs[b]).cross(V(vs[c]))) for a, b, c in tris if a in shell
            )
            > 0
        )


def finish(name, yaw, pitch):
    # Build the actual mesh and let Blender resolve winding and tessellate ngons.
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    for mat in materials:
        me.materials.append(mat)
    for f, c in zip(me.polygons, colors, strict=True):
        f.material_index = c
    assert not me.validate(verbose=True), name
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.normal_update()
    bm.verts.index_update()
    assert all(e.is_manifold and e.is_contiguous for e in bm.edges), name
    assert all(f.calc_area() > 0.000001 for f in bm.faces)
    bm.to_mesh(me)
    bm.free()
    me.update()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    ob.location = (len(bpy.context.scene.objects) * 6, 0, 0)
    vs = [[round(x * 1000) for x in v.co] for v in me.vertices]
    tris = [list(t.vertices) for t in me.loop_triangles]
    assert len({tuple(p) for p in vs}) == len(vs), name
    assert all(
        (V(vs[b]) - V(vs[a])).cross(V(vs[c]) - V(vs[a])).length > 0 for a, b, c in tris
    )
    check_shells(vs, tris)
    data = dict(
        vertices=vs,
        faces=tris,
        colors=[t.material_index for t in me.loop_triangles],
        eyes=[
            [i for i, t in enumerate(me.loop_triangles) if t.polygon_index == f]
            for f in pupils
        ],
        yaw=yaw,
        pitch=pitch,
    )
    path = root / (name + ".json")
    path.write_text(json.dumps(data, separators=(",", ":")) + "\n")
    print(
        f"{name:10} {len(tris):3} triangles {path.stat().st_size:5} bytes", flush=True
    )


def lathe(profile, color, n=10, x=0, y=0, ends=None):
    """Profile rows are (height, radius[, depth])."""
    loft(
        rings_z([(x, y, z, r, d[0] if d else r) for z, r, *d in profile], n, 0.5),
        color,
        ends=ends,
    )


def oval(x, y, z, w, d, h, c, n=6):
    lathe(
        [(z - h, 0.38 * w, 0.38 * d), (z, w, d), (z + h, 0.38 * w, 0.38 * d)],
        c,
        n,
        x,
        y,
    )


def disk(x, y, z, w, h, c, n=8, slant=0):
    # A coloured front face with a tapered back sunk into the main shell.
    spike(
        [
            (x + w * sin(t), y + slant * w * sin(t), z + h * cos(t))
            for t in angles(n, 0.5)
        ],
        (x, y + 0.24, z),
        c,
    )


def cutout(outline, y, depth, c):
    polygon([(x, y, z) for x, z in outline], (0, depth, 0), c)


def rod(a, b, r, c, n=6):
    axis = (
        (0, 1, 0)
        if abs(a[1] - b[1]) < abs(a[0] - b[0]) + abs(a[2] - b[2])
        else (1, 0, 0)
    )
    tube([(*a, r), (*b, r)], n, c, axis)


def stripes(*bands):
    return lambda i, j: bands[i]


def pebble(x, y, z, w, d, h, c, n=6):
    """Bipyramid for small details such as feet and ears."""
    rim = points([(x + w * sin(t), y - d * cos(t), z) for t in angles(n)])
    top, bottom = points([(x, y, z + h), (x, y, z - h)])
    for j, a in enumerate(rim):
        face([rim[j - 1], a, top], c)
        face([a, rim[j - 1], bottom], c)
