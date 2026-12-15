#!/usr/bin/env python3
"""Generate listing graphics from approved brand + actual Flutter captures.
Requires Pillow; run from repo root after store_capture_test.dart.
"""
import hashlib
import json
import os
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'assets/store'
FONT = Path(os.environ.get('KOVA_STORE_FONT_DIR', '/usr/share/fonts/google-noto-cjk'))

def font(size, bold=False):
    return ImageFont.truetype(str(FONT / ('NotoSansCJKkr-Bold.otf' if bold else 'NotoSansCJKkr-Regular.otf')), size)

def main():
    play = OUT / 'google-play'
    apple = OUT / 'apple'
    source = OUT / 'source'
    for d in (play, apple, source): d.mkdir(parents=True, exist_ok=True)
    icon = Image.open(ROOT / 'branding/kovalink_icon/kovalink_icon_1024.png').convert('RGB')
    icon.save(apple / 'app-icon-1024.png')
    icon.resize((512,512),Image.Resampling.LANCZOS).convert('RGBA').save(play / 'app-icon-512.png')
    icon.save(source / 'app-icon-master-1024.png')
    shots = []
    for path in sorted((play / 'phone-ko-KR').glob('*.png')):
        image = Image.open(path).convert('RGB')
        assert image.size == (1080,1920), (path, image.size)
        image.save(path, optimize=True)
        shots.append((path,image))
    assert len(shots) == 4
    # A quiet dark brand field; no ranking, price or unverifiable safety claims.
    w,h = 1024,500
    im=Image.new('RGB',(w,h)); px=im.load()
    for y in range(h):
        for x in range(w):
            glow=max(0,1-(((x-790)/660)**2+((y-220)/480)**2))
            px[x,y]=(int(7+5*glow),int(11+22*glow),int(16+25*glow))
    d=ImageDraw.Draw(im)
    d.rounded_rectangle((48,48,120,120),16,fill='#070b10')
    im.paste(icon.resize((72,72),Image.Resampling.LANCZOS),(48,48))
    d.text((48,144),'KovaLink',font=font(68,True),fill='#ffffff')
    d.rounded_rectangle((50,250,98,255),2,fill='#58f2c2')
    d.text((48,280),'주행 정보를 한눈에',font=font(32,True),fill='#ffffff')
    d.text((49,335),'로드뷰 · 주야간 화면 · 앱 설정',font=font(19),fill='#b4c4cf')
    d.text((49,424),'kovapilot companion',font=font(16),fill='#7f959f')
    # Real uncropped app captures. No fake controls or invented device hardware.
    for index,x,y,sw in [(1,788,64,190),(0,559,34,228)]:
        shot=shots[index][1];sh=round(sw*1920/1080)
        d.rounded_rectangle((x-7,y-7,x+sw+7,y+sh+7),16,fill='#26343f',outline='#42535d',width=1)
        im.paste(shot.resize((sw,sh),Image.Resampling.LANCZOS),(x,y))
    d.text((840,455),'데모 화면',font=font(14),fill='#aabcc6')
    im.save(play/'feature-graphic-ko-KR-1024x500.png',optimize=True)
    # Contact sheet for review, not for uploading as a screenshot.
    sheet=Image.new('RGB',(1200,910),'#101720');s=ImageDraw.Draw(sheet)
    s.text((28,18),'KovaLink / STORE ASSET REVIEW',font=font(26,True),fill='white')
    sheet.paste(im.resize((614,300),Image.Resampling.LANCZOS),(28,64))
    sheet.paste(icon.resize((230,230),Image.Resampling.LANCZOS),(820,80))
    for i,(path,img) in enumerate(shots):
        x=28+i*295;sheet.paste(img.resize((258,459),Image.Resampling.LANCZOS),(x,405))
        s.text((x,374),path.stem,font=font(18),fill='#c3d1d8')
    sheet.save(OUT/'preview-contact-sheet.jpg',quality=92)
    records=[]
    for p in sorted(OUT.rglob('*')):
        if p.suffix.lower() not in ('.png','.jpg'): continue
        pic=Image.open(p)
        records.append({'path':str(p.relative_to(OUT)),'width':pic.width,'height':pic.height,'mode':pic.mode,'bytes':p.stat().st_size,'sha256':hashlib.sha256(p.read_bytes()).hexdigest()})
    (OUT/'manifest.json').write_text(json.dumps(records,indent=2)+'\n')
    print(json.dumps(records,indent=2))

if __name__=='__main__': main()
