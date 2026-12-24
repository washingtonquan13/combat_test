import os, sys
from PIL import Image, ImageDraw, ImageFont
W="D:/BrowserDownloads/emberlight_1224/out/work/"; f=ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf",20); os.makedirs(W+"filmj",exist_ok=True)
N=(("sdf1","Godot SDFGI (0.1 m cells)"),("brx","Brixelizer GI, as is"),("em","Emberlight"),("ref","Reference: path traced"))
def what(t): return "lamp and box moving" if t<4 else "lamp OFF" if 4.5<=t<6.5 else "lamp on" if t<8 else "flickering fire" if t<11 else "camera turns away from the lamp and back"
def one(i):
    im=Image.new("RGB",(1600,968),(20,20,20)); d=ImageDraw.Draw(im); leaf=i>=480
    for k,(m,l) in enumerate(N):
        x,y=(k%2)*800,(k//2)*484
        if leaf and m=="ref": d.text((x+40,y+220),"No correct picture for moving leaves (a still one is in compare.jpg)",font=f,fill=(200,200,200)); continue
        im.paste(Image.open(W+"film/"+("lv_%s_%04d.jpg"%(m,i-480) if leaf else "%s_%04d.jpg"%(m,i))).resize((800,450),Image.LANCZOS),(x,y+34))
        d.text((x+10,y+3),l+"   |   "+("bush and grass in the wind" if leaf else what(i/30)),font=f,fill=(240,240,240))
    im.save(W+"filmj/%04d.jpg"%i,quality=94)
    return im
sel=[30,100,150,205,265,300,360,405,440,540]
if __name__=="__main__":
    a=[]
    for i in range(600):
        im=one(i)
        if i in sel: a.append(im.resize((640,387)))
    s=Image.new("RGB",(1920,387*4)); [s.paste(x,((k%3)*640,k//3*387)) for k,x in enumerate(a)]; s.save(W+"filmsheet.jpg",quality=92)
