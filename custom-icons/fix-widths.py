import sys
from fontTools.ttLib import TTFont
t=TTFont(sys.argv[1]); h=t["hmtx"].metrics; n=0
for name,(adv,lsb) in list(h.items()):
    if len(name)>2 and name.startswith(":") and name.endswith(":"):
        h[name]=(1000,lsb); n+=1
if "space" in h: h["space"]=(450,0)
t.save(sys.argv[2]); print("fixed",n,"space" in h)
