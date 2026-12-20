"""closeups.py [group,group] -- joint close-ups of both bodies, male | female side by side, one Blender at a time."""
import os, subprocess, sys
from PIL import Image
HERE = os.path.dirname(os.path.abspath(__file__))
O = os.path.join(HERE, '..', '..', '..', 'reports', 'body_lab', 'rig_test')
G = {'knee': ('squat,lunge', 'side,q,qb', 'LeftLowerLeg:.5'), 'sh': ('up,tpose,forward,down', 'front,qb', 'LeftUpperArm:.6'),
     'hip': ('squat,lunge', 'side,qb', 'LeftUpperLeg:.6'), 'elb': ('bend', 'side,qb,front', 'LeftLowerArm:.4')}
for g in (sys.argv[1].split(',') if len(sys.argv) > 1 else G):
    poses, views, box = G[g]
    for b in ('male', 'female'):
        subprocess.run([sys.executable, os.path.join(HERE, 'test_poses.py'), b, f'{O}/{g}', poses, views, '45', box], check=True)
    a = [Image.open(f'{O}/{g}/{b}_sheet.png') for b in ('male', 'female')]
    S = Image.new('RGB', (a[0].width * 2, a[0].height))
    S.paste(a[0], (0, 0))
    S.paste(a[1], (a[0].width, 0))
    S.save(f'{O}/{g}.png')
