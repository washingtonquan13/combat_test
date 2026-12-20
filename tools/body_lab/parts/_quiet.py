"""_quiet.py -- import first: 2 threads and Idle priority, so the lab never competes with a game on this PC."""
import os, sys
for k in ('OMP_NUM_THREADS', 'OPENBLAS_NUM_THREADS', 'MKL_NUM_THREADS', 'NUMEXPR_NUM_THREADS', 'VECLIB_MAXIMUM_THREADS'):
    os.environ[k] = '2'
if sys.platform == 'win32':
    import ctypes
    k32 = ctypes.windll.kernel32
    k32.SetPriorityClass(k32.GetCurrentProcess(), 0x40)      # IDLE_PRIORITY_CLASS (psutil is not installed here)
HERE = os.path.dirname(os.path.abspath(__file__))
LAB = os.path.normpath(os.path.join(HERE, '..'))
REPORTS = os.path.normpath(os.path.join(HERE, '..', '..', '..', 'reports', 'body_lab'))
PARTS = os.path.join(REPORTS, 'parts')
for p in (os.path.join(LAB, 'rig'), HERE):
    if p not in sys.path:
        sys.path.insert(0, p)
