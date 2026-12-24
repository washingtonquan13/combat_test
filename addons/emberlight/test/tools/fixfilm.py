"""Before | after | reference; upper row as seen, lower row with dark parts brightened alike."""
import subprocess
from PIL import Image, ImageDraw, ImageFont
B="D:/BrowserDownloads/emberlight_1224/out/"; W=B+"work/film/"
F=lambda n:ImageFont.truetype("C:/Windows/Fonts/arial.ttf",n); f,g=F(28),F(26); H=900
p=subprocess.Popen(["C:/Program Files/Krita (x64)/bin/ffmpeg.exe","-y","-loglevel","error","-f","rawvideo","-pix_fmt","rgb24","-s","1920x%d"%H,"-r","30","-i","-","-c:v","libopenh264","-b:v","8000k","-pix_fmt","yuv420p",B+"patches_fixed.mp4"],stdin=subprocess.PIPE)
for s,n,k,t in (("offglide",180,3,"Camera glides, lamp goes off after half a second"),("corridor",90,12,"Dark corridor behind a 5 cm wall, camera glides")):
    for i in range(n):
        c=Image.new("RGB",(1920,H),(18,18,20)); d=ImageDraw.Draw(c)
        for j,(m,l) in enumerate((("old","Emberlight before"),("new","Emberlight after"),("ref","Reference (path traced, grain is normal)"))):
            a=Image.open(W+"%s_%s_%04d.jpg"%(m,s,i)).resize((640,360)); d.text((640*j+320,22),l,font=f,fill="white",anchor="mm")
            c.paste(a,(640*j,45)); c.paste(a.point(lambda v:min(255,v*k)),(640*j,450))
        d.text((960,428),"Same pictures, brightened x%d, all three alike"%k,font=F(22),fill=(255,210,120),anchor="mm"); d.text((20,H-45),t,font=g,fill=(255,210,120),anchor="lm")
        p.stdin.write(c.tobytes())
        if (s,i) in (("offglide",120),("corridor",45)): c.save(B+"work/fx_%s.png"%s)
p.stdin.close(); p.wait()
