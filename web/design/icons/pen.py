"""Pen-drawn glyph outlines: strokes are swept with an elliptical nib, so weight swells and thins like lettering."""
import math, re, pathops
from pathops import Path, PathVerb, LineCap, LineJoin
from fontTools.svgLib.path import parse_path
from fontTools.pens.transformPen import TransformPen

def parse(d):
    p=Path(); parse_path(d,p.getPen(glyphSet=None)); return p
def xf(p,m):
    q=Path(); p.draw(TransformPen(q.getPen(glyphSet=None),m)); return q
def mul(a,b):  # apply b then a
    return (a[0]*b[0]+a[2]*b[1],a[1]*b[0]+a[3]*b[1],a[0]*b[2]+a[2]*b[3],a[1]*b[2]+a[3]*b[3],a[0]*b[4]+a[2]*b[5]+a[4],a[1]*b[4]+a[3]*b[5]+a[5])
def rot(t):
    t=math.radians(t); return (math.cos(t),math.sin(t),-math.sin(t),math.cos(0*t)*math.cos(t),0,0)
class Nib:
    def __init__(s,thick,thin,angle): s.a,s.b,s.t=thick,thin,angle
    def sweep(s,d,k=1,cap='round',join='round'):
        # rotate the nib axis onto x, squash x so the ellipse is a circle, stroke, undo
        r=s.a/s.b
        f=mul((1/r,0,0,1,0,0),rot(-s.t)); g=mul(rot(s.t),(r,0,0,1,0,0))
        q=xf(parse(d) if isinstance(d,str) else d,f)
        q.stroke(s.b*k,getattr(LineCap,cap.upper()+'_CAP'),getattr(LineJoin,join.upper()+'_JOIN'),6)
        q.convertConicsToQuads(0.01); q.simplify(fix_winding=True,keep_starting_points=False)
        return xf(q,g)
O=pathops.PathOp
def op(a,b,o):                        # Skia's booleans can give up on near-coincident edges: nudge by a hair and retry
    for k in range(12):
        e=k*.0037*(-1)**k
        try: return pathops.op(a if k<6 else xf(a,(1,0,0,1,e/3,0)),b if not k else xf(b,(1,0,0,1,e,e*.7)),o)
        except pathops.PathOpsError: pass
    raise RuntimeError('boolean failed')
def union(*ps):
    o=Path()
    for p in ps:
        p=Path(p); p.convertConicsToQuads(.01)
        try: p.simplify(fix_winding=True,keep_starting_points=False)
        except pathops.PathOpsError: pass
        o=op(o,p,O.UNION)
    return o
def minus(a,b): return op(a,b,O.DIFFERENCE)
def inter(a,b): return op(a,b,O.INTERSECTION)
def ribbon(d,w0,w1,wm=None,n=14):
    """A swash: one cubic 'M x y C ...' whose weight runs w0 -> (wm) -> w1."""
    v=[float(x) for x in re.findall(r'-?\d*\.?\d+',d)]; P=[(v[i],v[i+1]) for i in range(0,8,2)]
    L=[];R=[]
    for i in range(n+1):
        t=i/n;u=1-t
        x=sum(c*p[0] for c,p in zip((u**3,3*u*u*t,3*u*t*t,t**3),P)); y=sum(c*p[1] for c,p in zip((u**3,3*u*u*t,3*u*t*t,t**3),P))
        dx=3*(u*u*(P[1][0]-P[0][0])+2*u*t*(P[2][0]-P[1][0])+t*t*(P[3][0]-P[2][0])); dy=3*(u*u*(P[1][1]-P[0][1])+2*u*t*(P[2][1]-P[1][1])+t*t*(P[3][1]-P[2][1]))
        h=math.hypot(dx,dy) or 1
        w=(w0*u+w1*t) if wm is None else (w0*u*u+2*u*t*(2*wm-(w0+w1)/2)+w1*t*t)
        L.append((x-dy/h*w/2,y+dx/h*w/2));R.append((x+dy/h*w/2,y-dx/h*w/2))
    pts=L+R[::-1]
    p=parse('M'+'L'.join('%.3f %.3f'%q for q in pts)+'Z'); return p
def out(p,nd=2):
    s='';f=lambda v:('%.*f'%(nd,v)).rstrip('0').rstrip('.').replace('-0.','-.') if '.' in '%.*f'%(nd,v) else '%d'%v
    def j(*c): return ' '.join('0' if f(v) in('-0','') else f(v) for v in c)
    for v,a in p:
        if v==PathVerb.CLOSE: s+='Z'
        else: s+={PathVerb.MOVE:'M',PathVerb.LINE:'L',PathVerb.QUAD:'Q',PathVerb.CUBIC:'C'}[v]+j(*[c for q in a for c in q])
    return s
def ell(x,y,rx,ry=None):
    ry=ry or rx;k=.5523
    return f'M{x-rx} {y}C{x-rx} {y-k*ry} {x-k*rx} {y-ry} {x} {y-ry}C{x+k*rx} {y-ry} {x+rx} {y-k*ry} {x+rx} {y}C{x+rx} {y+k*ry} {x+k*rx} {y+ry} {x} {y+ry}C{x-k*rx} {y+ry} {x-rx} {y+k*ry} {x-rx} {y}Z'
def gouge(d,w=1.1,w0=0,w1=0):
    """An engraver's cut: one cubic that swells to w in the middle; 4 nodes, as you would draw it by hand."""
    v=[float(x) for x in re.findall(r'-?\d*\.?\d+',d)]; P=[(v[i],v[i+1]) for i in range(0,8,2)]
    def nrm(a,b):
        dx,dy=b[0]-a[0],b[1]-a[1]; h=math.hypot(dx,dy) or 1; return (-dy/h,dx/h)
    n0=nrm(P[0],P[1]); n1=nrm(P[2],P[3]); s=(w/2-.0625*(w0+w1))/.75
    o=lambda p,n,k:(p[0]+n[0]*k,p[1]+n[1]*k); f=lambda *q:' '.join('%.3f %.3f'%p for p in q)
    a=(o(P[0],n0,w0/2),o(P[1],n0,s),o(P[2],n1,s),o(P[3],n1,w1/2)); b=(o(P[3],n1,-w1/2),o(P[2],n1,-s),o(P[1],n0,-s),o(P[0],n0,-w0/2))
    return parse(f'M{f(a[0])}C{f(*a[1:])}L{f(b[0])}C{f(*b[1:])}Z')
