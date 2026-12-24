"""People film: Godot's own | Emberlight | reference; whole view above, close-up that follows one person below."""
import subprocess, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont
B="D:/BrowserDownloads/emberlight_1224/out/"; W=B+"work/film/"
F=lambda n:ImageFont.truetype("C:/Windows/Fonts/arial.ttf",n); f,g=F(28),F(26); H=1000
S=[("cross",120,1.0,"One walks, one runs past, bounced light from lamp and sun"),("dusk",120,2.2,"Lamp goes off after 1 s while one walks and one stands"),("camp",150,1.0,"Yard at dusk, walking round a flickering campfire")]
S=[x for x in S if x[0] in sys.argv[1].split(",")]
p=subprocess.Popen(["C:/Program Files/Krita (x64)/bin/ffmpeg.exe","-y","-loglevel","error","-f","rawvideo","-pix_fmt","rgb24","-s","1920x%d"%H,"-r","30","-i","-","-c:v","libopenh264","-b:v","9500k","-pix_fmt","yuv420p",B+sys.argv[2]],stdin=subprocess.PIPE)
for s,n,k,t in S:
    c0=[]
    for i in range(n): # the middle of the bodies, smoothed
        m=np.asarray(Image.open(W+"pmask_%s_%04d.jpg"%(s,i)).convert("L"))>128; y,x=np.nonzero(m); c0.append((x.mean(),y.mean()) if len(x)>300 else (c0[-1] if c0 else (640,400)))
    c0=np.array(c0); c0=np.array([c0[max(0,i-12):i+13].mean(0) for i in range(n)])
    for i in range(n):
        c=Image.new("RGB",(1920,H),(18,18,20)); d=ImageDraw.Draw(c); x=int(np.clip(c0[i][0]-250,0,1280-500)); y=int(np.clip(c0[i][1]-200,0,720-400))
        for j,(m,l) in enumerate((("psdfgi","Godot's own (SDFGI)"),("pember","Emberlight"),("pref","Reference (path traced, grain is normal)"))):
            a=Image.open(W+"%s_%s_%04d.jpg"%(m,s,i)); d.text((640*j+320,22),l,font=f,fill="white",anchor="mm"); c.paste(a.resize((640,360),Image.BICUBIC),(640*j,45))
            z=a.crop((x,y,x+500,y+400)).resize((640,512),Image.BICUBIC); c.paste(z.point(lambda v:min(255,int(v*k))),(640*j,440))
        d.text((960,422),"Close-up"+(", brightened x%.1f, all three alike"%k if k>1 else ""),font=F(22),fill=(255,210,120),anchor="mm"); d.text((20,H-24),t,font=g,fill=(255,210,120),anchor="lm")
        p.stdin.write(c.tobytes())
        if i==n//2: c.save(B+"work/pf_%s.png"%s)
p.stdin.close(); sys.exit(p.wait())
