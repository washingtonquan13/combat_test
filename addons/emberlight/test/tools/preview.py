"""preview.py OUT N NAME=Label...: films side by side with labels, piped straight to the encoder."""
import subprocess, sys
from PIL import Image, ImageDraw, ImageFont
W="D:/BrowserDownloads/emberlight_1224/out/work/film/"; out,N=sys.argv[1],int(sys.argv[2]); P=[a.split("=") for a in sys.argv[3:]]
f=ImageFont.truetype("C:/Windows/Fonts/arial.ttf",24); g=ImageFont.truetype("C:/Windows/Fonts/arial.ttf",20)
S=[(0,"Camera glides"),(5.5,"Lamp OFF"),(7.5,"Lamp ON"),(9.5,"Box moves"),(14,"Camera turns away from the lamp"),(16.5,"Lamp OFF, behind the camera"),(18.5,"Lamp ON, behind the camera"),(20,"Dark corridor behind a 5 cm wall: should be black")]
p=subprocess.Popen(["C:/Program Files/Krita (x64)/bin/ffmpeg.exe","-y","-loglevel","error","-f","rawvideo","-pix_fmt","rgb24","-s","1920x560","-r","30","-i","-","-c:v","libopenh264","-b:v","6500k","-pix_fmt","yuv420p",out],stdin=subprocess.PIPE)
for n in range(N):
    c=Image.new("RGB",(640*len(P),560),(18,18,20)); d=ImageDraw.Draw(c)
    for i,(k,l) in enumerate(P):
        c.paste(Image.open(W+"%s_%04d.jpg"%(k,n)).resize((640,480),Image.LANCZOS),(640*i,40)); d.text((640*i+320,20),l,font=f,fill="white",anchor="mm")
    t=n/30; d.text((20,540),"%4.1f s   %s"%(t,[x for a,x in S if a<=t][-1]),font=g,fill=(255,210,120),anchor="lm")
    p.stdin.write(c.tobytes())
p.stdin.close(); sys.exit(p.wait())
