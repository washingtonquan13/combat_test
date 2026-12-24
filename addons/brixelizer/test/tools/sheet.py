"""sheet.py OUT WIDTH cams,.. mode:label ... -> labelled grid from out/work/s_<mode>_<cam>.png"""
import sys, os
from PIL import Image, ImageDraw, ImageFont
W="D:/BrowserDownloads/brixelizer_godot_1224/out/work/"
out,wd,cams=sys.argv[1],int(sys.argv[2]),sys.argv[3].split(","); modes=[m.split(":",1) for m in sys.argv[4:]]
h=wd*9//16; bar=26; f=ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf",17)
im=Image.new("RGB",(len(cams)*wd,len(modes)*(h+bar)),(20,20,20)); d=ImageDraw.Draw(im)
for r,(m,l) in enumerate(modes):
    for c,cam in enumerate(cams):
        p=W+"s_%s_%s.png"%(m,cam)
        if os.path.exists(p): im.paste(Image.open(p).convert("RGB").resize((wd,h),Image.LANCZOS),(c*wd,r*(h+bar)+bar))
    d.text((8,r*(h+bar)+2),l,font=f,fill=(240,240,240))
im.save(out,quality=90)
