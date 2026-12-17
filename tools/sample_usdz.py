import bpy, sys, numpy as np
argv = sys.argv[sys.argv.index("--") + 1:]
inp, outp = argv[0], argv[1]
n = int(argv[2]) if len(argv) > 2 else 8000
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.usd_import(filepath=inp)
deps = bpy.context.evaluated_depsgraph_get()
V=[]; T=[]; off=0
for ob in bpy.context.scene.objects:
    if ob.type != 'MESH': continue
    eo = ob.evaluated_get(deps); me = eo.to_mesh(); me.calc_loop_triangles()
    mw = np.array(ob.matrix_world)
    vs = np.empty(len(me.vertices)*3); me.vertices.foreach_get('co', vs); vs = vs.reshape(-1,3)
    vh = np.concatenate([vs, np.ones((len(vs),1))], axis=1) @ mw.T; vs = vh[:,:3]
    ts = np.empty(len(me.loop_triangles)*3, dtype=np.int32); me.loop_triangles.foreach_get('vertices', ts); ts = ts.reshape(-1,3) + off
    V.append(vs); T.append(ts); off += len(vs); eo.to_mesh_clear()
V = np.concatenate(V); T = np.concatenate(T)
rng = np.random.default_rng(7)
a,b,c = V[T[:,0]], V[T[:,1]], V[T[:,2]]
area = 0.5*np.linalg.norm(np.cross(b-a,c-a),axis=1); prob = area/area.sum()
idx = rng.choice(len(T), size=n, p=prob)
u = rng.random(n); v = rng.random(n); flip = (u+v)>1; u[flip]=1-u[flip]; v[flip]=1-v[flip]
P = a[idx] + u[:,None]*(b[idx]-a[idx]) + v[:,None]*(c[idx]-a[idx])
np.save(outp, P)
print("SAMPLED", P.shape)
