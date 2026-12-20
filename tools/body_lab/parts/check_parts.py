"""check_parts.py BODY [part ...] -- rig/check.py's numbers (shoulders, hips, volume per test pose) on the assembled body.
check.py itself is run unchanged; only its build.get is pointed at assemble.get with the parts given."""
import _quiet
import os, runpy, sys
from _quiet import LAB
import assemble, build
body, parts = sys.argv[1], sys.argv[2:]
_get = build.get
build.get = lambda b: assemble.get(b, parts, verbose=False) if parts else _get(b)
sys.argv = ['check.py', body]
runpy.run_path(os.path.join(LAB, 'rig', 'check.py'), run_name='__main__')
