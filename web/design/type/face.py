"""The face itself: what makes it jwallet, and how each weight is proportioned."""
from outlines import *
from letters import *
def flapdot(cx,y,W,gap=4):
    """the jwallet flap: one tile, parted by one even curve. y is its foot"""
    k=W/36; cap=lambda p:xf(p,(k,0,0,-k,cx-32*k,y+48.5*k)); body=rbox(14,15.5,50,48.5,6.2)
    return cap(U(I(body,ell(-5,-53,77,29)),D(body,ell(-5-gap,-53-gap,77+gap,29+gap))))
class A(Face):
    """one weight of the face; wt runs from 600 to 800"""
    name='jwallet'; xh=530; k=.565; dg=52; track=-22; lean=0; ecut=14; scut=14; gcut=8; ein=16; cin=14; eh=.245; ch=.305; acut=16; at=.70; rb=36; tr=126; fr=124
    def __init__(s,wt=700):
        u=(wt-700)/100; v=lambda a,b,c:b+u*((c-b) if u>0 else (b-a))
        s.w=v(121,140,161); s.t=v(98,112,126); s.nw=v(350,354,362); s.ow=v(580,590,603); s.bar=v(87,98,109); s.term=s.w*.886; s.aw=v(500,512,527); s.sw=v(486,500,518); s.vw=v(556,572,594); s.fw=v(604,618,638); s.f0=v(534,548,568); s.sb=v(68,64,59); s.rw=v(172,182,194); s.wt=wt
        super().__init__()
    def topcut(s,x,y,w):
        if y<s.xh+40: return box(x-5,y,x+w+5,y+5)
        return P((x-1,y+1),(x+w+1,y+1),(x+w+1,y-w*.40),[(x+w*.62,y-w*.32),(x+w*.25,y-w*.14),(x-1,y)])
    logo=False
    def dot(s,cx,y,size=None):
        if s.logo: return flapdot(cx,y+8,140*1.40+(s.w-140)*.9,5.2)   # only the name carries the flap
        r=s.w*.60; return ell(cx-r,y+4,cx+r,y+4+2*r,s.k)               # everywhere else the dot is the full stop
