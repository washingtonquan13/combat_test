"""Contact sheet: rows = views, columns = versions, with crops."""
from PIL import Image, ImageDraw, ImageFont
import sys
W="D:/BrowserDownloads/sssr_godot_1224/out/work/"
def sheet(out,rows,cols,tw=640):
    F=ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf",22); F2=ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf",18)
    hs=[int(tw*(r[1][3]-r[1][1])/(r[1][2]-r[1][0])) for r in rows]; S=Image.new("RGB",(len(cols)*(tw+4),40+sum(h+4 for h in hs)),(18,18,18)); d=ImageDraw.Draw(S)
    for i,(n,t) in enumerate(cols): d.text((i*(tw+4)+8,6),t,font=F,fill="white")
    y=40
    for (v,box,cap),h in zip(rows,hs):
        for i,(n,t) in enumerate(cols):
            try: S.paste(Image.open(W+f"{n}_{v}.png").convert("RGB").crop(box).resize((tw,h),Image.LANCZOS),(i*(tw+4),y))
            except FileNotFoundError: pass
        d.text((8,y+h-26),cap,font=F2,fill="white",stroke_width=2,stroke_fill="black"); y+=h+4
    S.save(out,quality=90)
if __name__=="__main__":
    a=(0,0,1280,720); names=sys.argv[2].split(","); views=sys.argv[3].split(",")
    sheet(sys.argv[1],[(v,a,v) for v in views],[(n,n) for n in names],int(sys.argv[4]) if len(sys.argv)>4 else 640)
