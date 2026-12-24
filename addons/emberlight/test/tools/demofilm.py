"""demofilm.py OUT NAME=Label...: the comparison film, two columns a row, piped straight to the encoder."""
import subprocess, sys
from PIL import Image, ImageDraw, ImageFont
W="D:/BrowserDownloads/emberlight_1224/out/work/film/d_"; out=sys.argv[1]; P=[a.split("=") for a in sys.argv[2:]]
S=[("glide",150,None,"Camera glides"),("off",120,.5,"Lamp OFF"),("on",120,.5,"Lamp ON"),("offback",105,.5,"Lamp OFF, behind the camera"),("onback",105,.5,"Lamp ON, behind the camera"),("box",150,.5,"Yellow box moves for 3 s, then stands"),("corridor",90,None,"Dark corridor behind a 5 cm wall: only a trace of light belongs here"),("yard",180,None,"Yard at dusk, flickering campfire")]
F=lambda n:ImageFont.truetype("C:/Windows/Fonts/arial.ttf",n); f,g=F(32),F(30)
R=(len(P)+1)//2; H=R*590+60
p=subprocess.Popen(["C:/Program Files/Krita (x64)/bin/ffmpeg.exe","-y","-loglevel","error","-f","rawvideo","-pix_fmt","rgb24","-s","1920x%d"%H,"-r","30","-i","-","-c:v","libopenh264","-b:v","6300k","-pix_fmt","yuv420p",out],stdin=subprocess.PIPE)
for k,n,ev,txt in S:
    for i in range(n):
        c=Image.new("RGB",(1920,H),(18,18,20)); d=ImageDraw.Draw(c)
        for j,(m,l) in enumerate(P):
            x,y=960*(j%2),590*(j//2); d.text((x+480,y+25),l,font=f,fill="white",anchor="mm"); c.paste(Image.open(W+"%s_%s_%04d.jpg"%(m,k,i)),(x,y+50))
        t=i/30; s=txt if ev is None or t>=ev else "Everything at rest"
        d.text((20,H-30),s+("" if ev is None or t<ev else "    %.1f s"%(t-ev)),font=g,fill=(255,210,120),anchor="lm"); d.text((1900,H-30),"Every method had 25 s of rest before this piece",font=F(24),fill=(170,170,170),anchor="rm")
        p.stdin.write(c.tobytes())
p.stdin.close(); sys.exit(p.wait())
