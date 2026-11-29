import fontforge, psMat
from PIL import Image
f=fontforge.open("sketchybar-app-font-bg.ttf")
f.is_quadratic=False
tf=fontforge.font(); tf.is_quadratic=False
lk="'liga' Standard Ligatures in Latin lookup 0 subtable"
def rrect(pen,x0,y0,x1,y1,r):
    k=0.5523*r
    pen.moveTo((x0+r,y0)); pen.lineTo((x1-r,y0)); pen.curveTo((x1-r+k,y0),(x1,y0+r-k),(x1,y0+r))
    pen.lineTo((x1,y1-r)); pen.curveTo((x1,y1-r+k),(x1-r+k,y1),(x1-r,y1)); pen.lineTo((x0+r,y1))
    pen.curveTo((x0+r-k,y1),(x0,y1-r+k),(x0,y1-r)); pen.lineTo((x0,y0+r)); pen.curveTo((x0,y0+r-k),(x0+r-k,y0),(x0+r,y0)); pen.closePath()
def shape_from_mask(path, size, tag):
    im=Image.open(path).convert("L"); bb=im.point(lambda v:255 if v>127 else 0).getbbox()
    im=im.crop(bb); w,h=im.size; N=160; s=N/max(w,h)
    im=im.resize((max(1,round(w*s)),max(1,round(h*s))),Image.LANCZOS); w,h=im.size; px=im.load()
    tmp=tf.createChar(-1,"_tmp"+tag); tmp.clear(); pen=tmp.glyphPen(); cell=size/N
    ox=(1000-w*cell)/2; oy=(1000-h*cell)/2
    for y in range(h):
        x=0
        while x<w:
            if px[x,y]>127:
                x0=x
                while x<w and px[x,y]>127: x+=1
                X0=ox+x0*cell; X1=ox+x*cell; Y1=1000-(oy+y*cell); Y0=Y1-cell
                pen.moveTo((X0,Y0)); pen.lineTo((X0,Y1)); pen.lineTo((X1,Y1)); pen.lineTo((X1,Y0)); pen.closePath()
            else: x+=1
    pen=None; tmp.removeOverlap(); tmp.simplify(1.5); tmp.round()
    return tmp.foreground
for name,mask,size in [("rex","rex_mask.png",660),("ask","ask_mask.png",640),("wifiman","wifiman_mask.png",780)]:
    gn=":%s:"%name
    if gn in f: f.removeGlyph(gn)
    shp=shape_from_mask(mask,size,name)
    # plain glyph (for regular-style svg)
    g=f.createChar(-1,gn); g.clear(); pen=g.glyphPen(); rrect(pen,0,0,1000,1000,220); pen=None
    l=g.foreground
    if not l[0].isClockwise(): l[0].reverseDirection()
    for c in shp:
        c=c.dup(); c.reverseDirection(); l+=c
    print(name,[c.isClockwise() for c in l])
    g.foreground=l; g.width=1000
    g.addPosSub(lk, tuple(gn))
    g.export("%s-bg.svg"%name)
    t=tf.createChar(-1,"_p"+name); t.foreground=shp; t.export("%s.svg"%name)
f.generate("out-bg.ttf")
print("ok")
# FontForge writes zero advance widths for this font; run fix-widths.py on out-bg.ttf afterwards.
