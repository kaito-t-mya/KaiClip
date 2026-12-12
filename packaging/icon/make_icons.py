import cairosvg
def flower(cx,cy,r,petal="#F7C21C",edge="#E9A800",center="#D9730D",sw=0.5):
    s=[]
    for k in range(5):
        s.append(f'<ellipse cx="{cx:.2f}" cy="{cy-r*0.55:.2f}" rx="{r*0.42:.2f}" ry="{r*0.62:.2f}" fill="{petal}" stroke="{edge}" stroke-width="{sw}" transform="rotate({k*72} {cx:.2f} {cy:.2f})"/>')
    s.append(f'<circle cx="{cx:.2f}" cy="{cy:.2f}" r="{r*0.28:.2f}" fill="{center}"/>')
    return "".join(s)
def leaf(cx,cy,l,w,ang,col="#5C9E4A"):
    return f'<ellipse cx="{cx}" cy="{cy}" rx="{l}" ry="{w}" fill="{col}" transform="rotate({ang} {cx} {cy})"/>'

def icon_body(detail=True):
    s=[]
    s.append('<rect width="100" height="100" rx="22.5" fill="#B4ECD8"/>')
    # soft inner shade at bottom for depth (flat, subtle)
    s.append('<rect x="19" y="31.5" width="62" height="62" rx="9" fill="#9FDCC6"/>')
    s.append('<rect x="19" y="30" width="62" height="62" rx="9" fill="#FFFFFF"/>')
    # pagoda clip
    s.append('<rect x="28" y="26" width="44" height="8" rx="3" fill="#C8930E"/>')
    s.append('<path d="M33 27 Q33 13 50 11 Q67 13 67 27 Z" fill="#E8B931"/>')
    if detail:
        s.append('<path d="M36.5 21.5 Q50 17.5 63.5 21.5" stroke="#F6D365" stroke-width="1.2" fill="none" stroke-linecap="round"/>')
    s.append('<rect x="41" y="10" width="18" height="4" rx="2" fill="#C8930E"/>')
    s.append('<polygon points="44,12 50,-5 56,12" fill="#E8B931"/>')
    s.append('<circle cx="50" cy="-6" r="2.6" fill="#F6D365"/>')
    # flower ornament (C)
    s.append(leaf(84,40,8,3,20)+leaf(76,46,7,2.6,70))
    s.append(flower(79,33,9))
    if detail:
        s.append(flower(88,25,4.5)+flower(70,26,3.8))
    else:
        s.append(flower(88.5,24.5,5))
    # face
    s.append('<circle cx="37" cy="60" r="4.4" fill="#24332D"/><circle cx="63" cy="60" r="4.4" fill="#24332D"/>')
    s.append('<circle cx="38.5" cy="58.5" r="1.4" fill="#FFFFFF"/><circle cx="64.5" cy="58.5" r="1.4" fill="#FFFFFF"/>')
    s.append('<path d="M42 68 Q50 80 58 68 Z" fill="#24332D"/>')
    if detail:
        s.append('<path d="M46 73 Q50 77 54 73" fill="#F28B82"/>')
    # thanaka cheeks
    s.append('<circle cx="27" cy="70" r="6.5" fill="#F1D49A"/><circle cx="73" cy="70" r="6.5" fill="#F1D49A"/>')
    if detail:
        s.append('<path d="M24 70 Q27 66.5 30 70 Q27 73.5 24 70" fill="#E3B964"/><path d="M70 70 Q73 66.5 76 70 Q73 73.5 70 70" fill="#E3B964"/>')
    return "".join(s)

def app_svg(size, detail=True):
    # macOS grid: body 824/1024, centered; spire fits in top margin
    body = 0.805
    off = (1-body)/2*100
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 100 100">
<g transform="translate({off:.3f},{off+1.5:.3f}) scale({body})">{icon_body(detail)}</g></svg>'''

import os
os.makedirs("AppIcon.iconset",exist_ok=True)
specs=[(16,1),(16,2),(32,1),(32,2),(128,1),(128,2),(256,1),(256,2),(512,1),(512,2)]
for pt,sc in specs:
    px=pt*sc
    name=f"icon_{pt}x{pt}"+("@2x" if sc==2 else "")+".png"
    cairosvg.svg2png(bytestring=app_svg(px, detail=px>=64).encode(), write_to=f"AppIcon.iconset/{name}", output_width=px, output_height=px)
open("appicon.svg","w").write(app_svg(1024))

# menu bar template (black on transparent), 18pt
def menubar_svg(px):
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="{px}" height="{px}" viewBox="0 0 18 18">
<rect x="3.6" y="6.6" width="10.8" height="10" rx="2" fill="none" stroke="#000" stroke-width="1.4"/>
<rect x="5.2" y="5.6" width="7.6" height="1.8" rx="0.7" fill="#000"/>
<path d="M6.2 6 Q6.2 3.3 9 3 Q11.8 3.3 11.8 6 Z" fill="#000"/>
<polygon points="8.2,3.4 9,0.6 9.8,3.4" fill="#000"/>
<circle cx="7.1" cy="11" r="0.95" fill="#000"/><circle cx="10.9" cy="11" r="0.95" fill="#000"/>
<path d="M7.6 13.2 Q9 14.6 10.4 13.2" stroke="#000" stroke-width="1" fill="none" stroke-linecap="round"/>
<g transform="translate(14.6,6.4)">{"".join(f'<ellipse cx="0" cy="-1.05" rx="0.8" ry="1.15" fill="#000" transform="rotate({k*72})"/>' for k in range(5))}</g>
</svg>'''
cairosvg.svg2png(bytestring=menubar_svg(18).encode(), write_to="MenuBarIcon.png", output_width=18, output_height=18)
cairosvg.svg2png(bytestring=menubar_svg(36).encode(), write_to="MenuBarIcon@2x.png", output_width=36, output_height=36)
open("menubar.svg","w").write(menubar_svg(18))

# contact sheet for review
from PIL import Image
sheet=Image.new("RGBA",(1500,620),(236,236,236,255))
x=20
for pt,sc in [(16,1),(32,1),(32,2),(128,1),(256,1),(512,1)]:
    px=pt*sc
    im=Image.open(f"AppIcon.iconset/icon_{pt}x{pt}"+("@2x" if sc==2 else "")+".png")
    sheet.paste(im,(x,20),im); x+=px+30
# menubar previews light and dark, scaled up 4x for review + actual
mb=Image.open("MenuBarIcon@2x.png")
for i,(bg,col) in enumerate([((236,236,236,255),(0,0,0)),((40,40,40,255),(255,255,255))]):
    tile=Image.new("RGBA",(160,80),bg)
    a=mb.split()[3]
    colored=Image.new("RGBA",mb.size,col+(255,)); colored.putalpha(a)
    tile.paste(colored,(20,22),colored)
    big=colored.resize((72,72),Image.NEAREST)
    tile.paste(big,(70,4),big)
    sheet.paste(tile,(20+i*180,560-20))
sheet.save("sheet.png")
print("done")
