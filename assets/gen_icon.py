#!/usr/bin/env python3
"""生成 3D 悬浮玻璃面板 App 图标（IPA 与 deb 共用）。"""
from PIL import Image, ImageDraw, ImageFilter
import math, os

HERE=os.path.dirname(os.path.abspath(__file__))
S=1024
yaw=-0.42; pitch=0.16; dist=1400; focal=1500
PW,PH=760,470
cx,cy=S*0.5,S*0.50+30

def project(a,b):
    cy_=math.cos(yaw); sy=math.sin(yaw); cp=math.cos(pitch); sp=math.sin(pitch)
    x1=a*cy_; z1=-a*sy
    y2=b*cp - z1*sp; z2=b*sp + z1*cp
    k=focal/(z2+dist)
    return (cx+x1*k, cy+y2*k)   # y 向下为正

tl=project(-PW/2,-PH/2); tr=project(PW/2,-PH/2)
br=project(PW/2,PH/2);  bl=project(-PW/2,PH/2)
pairs=[(tl,(0,0)),(tr,(PW,0)),(br,(PW,PH)),(bl,(0,PH))]
A=[];B=[]
for (dx,dy),(sx,sy) in pairs:
    A.append([dx,dy,1,0,0,0,-sx*dx,-sx*dy]); B.append(sx)
    A.append([0,0,0,dx,dy,1,-sy*dx,-sy*dy]); B.append(sy)
n=8; M=[A[i][:]+[B[i]] for i in range(n)]
for col in range(n):
    piv=max(range(col,n),key=lambda r:abs(M[r][col])); M[col],M[piv]=M[piv],M[col]
    pv=M[col][col]
    if abs(pv)<1e-12: continue
    M[col]=[v/pv for v in M[col]]
    for r in range(n):
        if r!=col:
            f=M[r][col]; M[r]=[M[r][j]-f*M[col][j] for j in range(n+1)]
coef=[M[i][n] for i in range(n)]

bg=Image.new('RGB',(S,S)); px=bg.load()
for y in range(S):
    for x in range(S):
        t=(x+y)/(2*S); px[x,y]=(int(24+40*t),int(32+36*t),int(64+70*t))
glow=Image.new('RGBA',(S,S),(0,0,0,0)); gd=ImageDraw.Draw(glow)
gd.ellipse((-120,-160,520,440),fill=(70,130,255,95)); gd.ellipse((560,560,1180,1180),fill=(150,90,255,85))
img=Image.alpha_composite(bg.convert('RGBA'),glow.filter(ImageFilter.GaussianBlur(90)))
shadow=Image.new('RGBA',(S,S),(0,0,0,0)); sd=ImageDraw.Draw(shadow)
sd.polygon([(x+20,y+42) for x,y in [tl,tr,br,bl]],fill=(0,0,0,160))
img=Image.alpha_composite(img,shadow.filter(ImageFilter.GaussianBlur(36)))

panel=Image.new('RGBA',(PW,PH),(0,0,0,0)); pd=ImageDraw.Draw(panel,'RGBA'); rad=34
pd.rounded_rectangle((0,0,PW-1,PH-1),radius=rad,fill=(238,244,255,228))
for i in range(100): pd.line((0,i,PW,i),fill=(255,255,255,int(60*(1-i/100))))
pd.rounded_rectangle((1,1,PW-2,PH-2),radius=rad,outline=(255,255,255,240),width=3)
pd.rounded_rectangle((0,0,170,PH-1),radius=rad,fill=(255,255,255,85))
for i,c in enumerate([(255,95,87),(254,188,46),(40,200,84)]): pd.ellipse((22+i*26,30,34+i*26,42),fill=c)
pd.ellipse((24,58,74,108),fill=(120,190,160,255),outline=(255,255,255,255),width=3)
pd.text((86,62),"AETHER",fill=(28,34,48,255))
for i in range(3):
    y=150+i*64
    if i==2:
        pd.rounded_rectangle((14,y-6,156,y+48),radius=14,fill=(52,128,240,55))
        pd.rounded_rectangle((16,y,19,y+42),fill=(52,128,240,255))
    pd.ellipse((30,y+8,50,y+28),fill=(52,128,240,85) if i==2 else (150,160,180,70))
    pd.text((60,y+10),["VISUAL","SETTINGS","THEME"][i],fill=(40,50,70,240))
pd.text((200,40),"THEME",fill=(52,128,240,255))
cards=[Image.open(os.path.join(HERE,f'kImg{k}.jpg')).convert('RGBA') for k in ['Sunlit','Mist','Sakura']] if os.path.exists(os.path.join(HERE,'kImgSunlit.jpg')) else [None]*3
cy0=110; ch=205; cw=(PW-220-32)//3
for i in range(3):
    x=200+i*(cw+16)
    if cards[i]:
        th=cards[i].resize((cw,ch)); m=Image.new('L',(cw,ch),0); md=ImageDraw.Draw(m)
        md.rounded_rectangle((0,0,cw-1,ch-1),radius=16,fill=255); panel.paste(th,(x,cy0),m)
    else: pd.rounded_rectangle((x,cy0,x+cw,cy0+ch),radius=16,fill=(150,180,210,255))
    pd.rounded_rectangle((x,cy0,x+cw,cy0+ch),radius=16,outline=(255,255,255,230),width=2)
    if i==2: pd.rounded_rectangle((x+cw-52,cy0+ch-30,x+cw-8,cy0+ch-8),radius=10,fill=(52,128,240,255))
for k,(x0,x1) in enumerate([(200,470),(486,PW-20)]):
    pd.rounded_rectangle((x0,330,x1,402),radius=16,fill=(255,255,255,170),outline=(255,255,255,235),width=2)
    yy=364; pd.rounded_rectangle((x0+18,yy-2,x1-18,yy+2),radius=2,fill=(120,140,170,100))
    kx=x0+18+(x1-x0-36)*(0.45+0.2*k)
    pd.rounded_rectangle((x0+18,yy-2,kx,yy+2),radius=2,fill=(52,128,240,255))
    pd.ellipse((kx-9,yy-9,kx+9,yy+9),fill=(255,255,255,255),outline=(60,120,220,255),width=2)
tw=300; th=52; tx=(PW-tw)//2; ty=PH-th-16
pd.rounded_rectangle((tx,ty,tx+tw,ty+th),radius=26,fill=(255,255,255,175),outline=(255,255,255,240),width=2)
for i in range(3):
    bw=(tw-12)//3; bx=tx+6+i*bw
    if i==2: pd.rounded_rectangle((bx,ty+4,bx+bw-4,ty+th-4),radius=22,fill=(255,255,255,248))
    pd.ellipse((bx+bw//2-9,ty+10,bx+bw//2+7,ty+26),fill=(52,128,240,255) if i==2 else (120,130,150,190))

warped=panel.transform((S,S),Image.Transform.PERSPECTIVE,data=coef,resample=Image.Resampling.BICUBIC)
img=Image.alpha_composite(img,warped)
fd=ImageDraw.Draw(img,'RGBA'); fd.line([tl,tr,br,bl,tl],fill=(255,255,255,185),width=3)
fd.rounded_rectangle((40,40,300,86),radius=23,fill=(10,14,26,165))
fd.text((58,54),"3D FLOAT · iOS",fill=(210,225,255,255))
img.convert('RGB').save(os.path.join(HERE,'AppIcon-1024.png'))
img.convert('RGB').resize((180,180),Image.LANCZOS).save(os.path.join(HERE,'AppIcon-180.png'))
print('图标生成完成')
