"""export_harpy.py [spread[:amount]] -- writes the assembled harpy (V, quads, per-corner UDIM UVs, claw flag) for live_harpy.py in Blender.
Base quads keep their skin UVs (reports/body_lab/skin/uv.npy); part quads use their own tiles 10-12."""
import _quiet
import numpy as np
from _quiet import REPORTS, PARTS
import sys
import assemble
from paint_parts import PARTSET
r = assemble.get('female', PARTSET)
base = assemble.base_get('female')
uv0 = np.load(f'{REPORTS}/skin/uv.npy')
keepq = (np.isin(np.arange(len(base.V)), r.keep))[base.Q].all(1)
nb = int(keepq.sum())
assert nb + len(r.part_uv) == len(r.Q)
uv = np.concatenate([uv0[keepq], r.part_uv]).astype(np.float32)
lids = np.load(f'{REPORTS}/skin/female_lids.npz')
V = r.V.copy(); V[:r.n_keep] += lids['fill'][r.keep]        # the under-eye fill, as skin/live.py adds it
claw = np.r_[np.zeros(nb, bool), r.part_claw]
pose = sys.argv[1] if len(sys.argv) > 1 else ''
if pose:                                                     # 'spread' or 'spread:0.5': the wings opened by the part's own pose
    import harpy_wings
    amount = float(pose.split(':')[1]) if ':' in pose else 1.
    V = r.skin(r.solve(harpy_wings.spread_pose(r, amount)), V)
np.savez(f'{PARTS}/female_harpy_mesh{"_" + pose.replace(":", "_") if pose else ""}.npz', V=V.astype(np.float32), Q=r.Q.astype(np.int32), UV=uv, claw=claw)
print('[export_harpy]', len(V), 'vertices', len(r.Q), 'quads', np.unique(np.floor(uv.mean(1)[:, 0]).astype(int)))
