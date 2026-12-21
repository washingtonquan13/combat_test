"""export_harpy.py -- writes the assembled harpy (V, quads, per-corner UDIM UVs, claw flag) for live_harpy.py in Blender.
Base quads keep their skin UVs (reports/body_lab/skin/uv.npy); part quads use their own tiles 10-12."""
import _quiet
import numpy as np
from _quiet import REPORTS, PARTS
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
np.savez(f'{PARTS}/female_harpy_mesh.npz', V=V.astype(np.float32), Q=r.Q.astype(np.int32), UV=uv, claw=claw)
print('[export_harpy]', len(V), 'vertices', len(r.Q), 'quads', np.unique(np.floor(uv.mean(1)[:, 0]).astype(int)))
