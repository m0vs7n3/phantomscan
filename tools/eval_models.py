"""Evaluate reconstructed USDZ models in Blender (headless).
Usage: blender -b -P tools/eval_models.py -- <reference.usdz> <model1.usdz> <model2.usdz> ... --out <json>
Computes bbox extents, per-axis proportion error and symmetric Chamfer distance
after centring and scaling each shape by its bounding-box diagonal.
"""
import bpy, sys, json, math
import numpy as np

argv = sys.argv[sys.argv.index("--") + 1:]
if "--out" in argv:
    oi = argv.index("--out"); out_path = argv[oi + 1]; argv = argv[:oi]
ref_path, model_paths = argv[0], argv[1:]


def import_usd(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.usd_import(filepath=path)
    deps = bpy.context.evaluated_depsgraph_get()
    verts = []
    tris = []
    off = 0
    for ob in bpy.context.scene.objects:
        if ob.type != 'MESH':
            continue
        eo = ob.evaluated_get(deps)
        me = eo.to_mesh()
        me.calc_loop_triangles()
        mw = np.array(ob.matrix_world)
        vs = np.empty(len(me.vertices) * 3, dtype=np.float64)
        me.vertices.foreach_get('co', vs)
        vs = vs.reshape(-1, 3)
        vs_h = np.concatenate([vs, np.ones((len(vs), 1))], axis=1) @ mw.T
        vs = vs_h[:, :3]
        ts = np.empty(len(me.loop_triangles) * 3, dtype=np.int32)
        me.loop_triangles.foreach_get('vertices', ts)
        ts = ts.reshape(-1, 3) + off
        verts.append(vs); tris.append(ts); off += len(vs)
        eo.to_mesh_clear()
    V = np.concatenate(verts, axis=0)
    T = np.concatenate(tris, axis=0)
    return V, T


def sample_surface(V, T, n=5000, seed=1):
    rng = np.random.default_rng(seed)
    a, b, c = V[T[:, 0]], V[T[:, 1]], V[T[:, 2]]
    area = 0.5 * np.linalg.norm(np.cross(b - a, c - a), axis=1)
    prob = area / area.sum()
    idx = rng.choice(len(T), size=n, p=prob)
    u = rng.random(n); v = rng.random(n)
    flip = (u + v) > 1.0
    u[flip] = 1 - u[flip]; v[flip] = 1 - v[flip]
    return a[idx] + u[:, None] * (b[idx] - a[idx]) + v[:, None] * (c[idx] - a[idx])


def normalize(P):
    lo, hi = P.min(axis=0), P.max(axis=0)
    diag = float(np.linalg.norm(hi - lo))
    center = (lo + hi) / 2
    return (P - center) / diag, diag, (hi - lo)


def chamfer(A, B):
    # symmetric mean nearest-neighbour distance, chunks to bound memory
    def one_way(X, Y):
        tot = 0.0
        for i in range(0, len(X), 250):
            d = np.linalg.norm(X[i:i + 250, None, :] - Y[None, :, :], axis=2)
            tot += float(d.min(axis=1).sum())
        return tot / len(X)
    return 0.5 * (one_way(A, B) + one_way(B, A))


ref_V, ref_T = import_usd(ref_path)
refP = sample_surface(ref_V, ref_T, 6000, 7)
refN, refDiag, refExt = normalize(refP)

results = {"reference": ref_path, "models": []}
for p in model_paths:
    V, T = import_usd(p)
    P = sample_surface(V, T, 6000, 7)
    N, diag, ext = normalize(P)
    # proportion error: compare sorted normalized extents (robust to axis ordering)
    e1 = np.sort(ext / diag); e2 = np.sort(refExt / refDiag)
    prop_err = float(np.mean(np.abs(e1 - e2)) * 100.0)
    cd = chamfer(N, refN)
    # scale-free bbox matching: compare raw absolute extents too
    order = np.argsort(-ext)
    results["models"].append({
        "path": p,
        "triangles": int(len(T)),
        "vertices": int(len(V)),
        "bbox_raw": [float(x) for x in ext],
        "bbox_sorted_desc": [float(x) for x in ext[order]],
        "diag_raw": diag,
        "extent_ratio_vs_ref": [float(ext[order][i] / refExt[np.argsort(-refExt)][i]) for i in range(3)],
        "proportion_error_pct": prop_err,
        "chamfer_norm": cd,
        "chamfer_pct_diag": cd * 100.0,
    })

json.dump(results, open(out_path, "w"), indent=2)
print("WROTE", out_path)
for r in results["models"]:
    print(r["path"].split("/")[-1], "tris", r["triangles"], "bbox", [round(x, 3) for x in r["bbox_sorted_desc"]], "prop_err%", round(r["proportion_error_pct"], 2), "chamfer%", round(r["chamfer_pct_diag"], 2))
