"""pair.py OUT W VIEWS MODE...: pictures, a row per view, a column per method."""
import sys
from PIL import Image
W="D:/BrowserDownloads/emberlight_1224/out/work/"; out,w,vs,ms=sys.argv[1],int(sys.argv[2]),sys.argv[3].split(","),sys.argv[4:]; h=w*9//16
im=Image.new("RGB",(w*len(ms),h*len(vs)))
for r,v in enumerate(vs):
    for k,m in enumerate(ms):
        try: im.paste(Image.open(W+"s_%s_%s.png"%(m,v)).convert("RGB").resize((w,h),Image.LANCZOS),(k*w,r*h))
        except OSError: pass
im.save(out,quality=92)
