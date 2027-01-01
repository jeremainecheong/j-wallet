"""Outline kit: every letter is drawn here from numbers, y up, 1000 to the em. Strokes are offset and refitted to clean cubics."""
import math, numpy as np, pathops
from pathops import Path, PathVerb
from fontTools.pens.transformPen import TransformPen
OP=pathops.PathOp
def xf(p,m):
    q=Path(); p.draw(TransformPen(q.getPen(glyphSet=None),m)); return q
def mv(p,dx,dy=0): return xf(p,(1,0,0,1,dx,dy))
def _op(a,b,o):
    for k in range(12):
        e=k*.013*(-1)**k
        try: return pathops.op(a,b if not k else mv(b,e,e*.7),o,fix_winding=True,keep_starting_points=False)
        except pathops.PathOpsError: pass
    raise RuntimeError('boolean')
def U(*ps):
    o=Path()
    for p in ps: o=_op(o,p,OP.UNION)
    return o
def D(a,*bs):
    for b in bs: a=_op(a,b,OP.DIFFERENCE)
    return a
def I(a,b): return _op(a,b,OP.INTERSECTION)
def P(*seg):
    """P((x,y),(x,y),[c1,c2,p],...) lines are points, cubics are lists of three."""
    p=Path(); pen=p.getPen(glyphSet=None); pen.moveTo(seg[0])
    for s in seg[1:]:
        if isinstance(s,list): pen.curveTo(*s)
        else: pen.lineTo(s)
    pen.closePath(); return p
def box(x0,y0,x1,y1): return P((x0,y0),(x1,y0),(x1,y1),(x0,y1))
def ell(x0,y0,x1,y1,k=.5523,k2=None):
    k2=k2 or k; cx,cy=(x0+x1)/2,(y0+y1)/2; a,b=(x1-x0)/2,(y1-y0)/2
    return P((x1,cy),[(x1,cy+b*k),(cx+a*k2,y1),(cx,y1)],[(cx-a*k2,y1),(x0,cy+b*k),(x0,cy)],[(x0,cy-b*k),(cx-a*k2,y0),(cx,y0)],[(cx+a*k2,y0),(x1,cy-b*k),(x1,cy)])
def rbox(x0,y0,x1,y1,r,c=.36):
    a=r*1.45; c=a*c; return P((x0+a,y0),(x1-a,y0),[(x1-c,y0),(x1,y0+c),(x1,y0+a)],(x1,y1-a),[(x1,y1-c),(x1-c,y1),(x1-a,y1)],(x0+a,y1),[(x0+c,y1),(x0,y1-c),(x0,y1-a)],(x0,y0+a),[(x0,y0+c),(x0+c,y0),(x0+a,y0)])
def _bez(c,t):
    u=1-t; return (u**3)[:,None]*c[0]+(3*u*u*t)[:,None]*c[1]+(3*u*t*t)[:,None]*c[2]+(t**3)[:,None]*c[3]
def _fit(pts,t0,t1):
    a,b=pts[0],pts[-1]; d=np.r_[0,np.cumsum(np.hypot(*np.diff(pts,axis=0).T))]; L=d[-1]
    if L<1e-6: return a,b,b
    u=d/L; best=(L/3,L/3)
    for _ in range(8):
        B0,B1,B2,B3=(1-u)**3,3*u*(1-u)**2,3*u*u*(1-u),u**3
        A=np.stack([B1[:,None]*t0,-B2[:,None]*t1],-1).reshape(-1,2); R=(pts-(B0+B1)[:,None]*a-(B2+B3)[:,None]*b).reshape(-1)
        s=np.linalg.lstsq(A,R,rcond=None)[0]
        if min(s)<=0: break
        best=s; c=np.array([a,a+t0*s[0],b-t1*s[1],b])
        q=_bez(c,u); dq=3*((1-u)**2)[:,None]*(c[1]-c[0])+6*(u*(1-u))[:,None]*(c[2]-c[1])+3*(u*u)[:,None]*(c[3]-c[2])
        u=np.clip(u-((q-pts)*dq).sum(1)/np.maximum((dq*dq).sum(1),1e-9),0,1); u[0],u[-1]=0,1
    return a+t0*best[0],b-t1*best[1],b
def stroke(start,segs,ws,cut0=None,cut1=None,n=30):
    """start point; segs = points (lines) or [c1,c2,p]; ws = width at each node; cut = absolute angle of a terminal in degrees."""
    cs=[];p=np.array(start,float)
    for s in segs:
        if isinstance(s,list): c=np.array([p,*s],float)
        else: q=np.array(s,float); c=np.array([p,p+(q-p)/3,p+(q-p)*2/3,q])
        cs.append(c); p=c[3]
    nz=lambda v:v/np.hypot(*v)
    sides=[[],[]]; m=len(cs)
    slope=[0]*(m+1)
    for i in range(1,m):   # widths flow through a node instead of kinking
        a,b=ws[i]-ws[i-1],ws[i+1]-ws[i]; slope[i]=0 if a*b<=0 else 2*a*b/(a+b)
    for i,c in enumerate(cs):
        t=np.linspace(0,1,n); q=_bez(c,t); u=1-t
        d=3*(u*u)[:,None]*(c[1]-c[0])+6*(u*t)[:,None]*(c[2]-c[1])+3*(t*t)[:,None]*(c[3]-c[2]); d/=np.hypot(*d.T)[:,None]
        h00,h10,h01,h11=2*t**3-3*t*t+1,t**3-2*t*t+t,-2*t**3+3*t*t,t**3-t*t
        w=(h00*ws[i]+h10*slope[i]+h01*ws[i+1]+h11*slope[i+1])/2; nr=np.stack([-d[:,1],d[:,0]],1)
        for s,sg in ((0,1),(1,-1)):
            o=q+sg*nr*w[:,None]
            for end,cut in ((0,cut0 if i==0 else None),(-1,cut1 if i==m-1 else None)):
                if cut is not None:
                    a=math.radians(cut); e=np.array([math.cos(a),math.sin(a)]); pr=float(e@nr[end]); e=e*(1 if pr>0 else -1)
                    full=q[end]+sg*e*w[end]/abs(pr); sh=full-o[end]; k=(1-t if end==0 else t)**2
                    o=o+k[:,None]*sh
            t0=nz(o[1]-o[0]) if (i==0 and cut0 is not None) else d[0]; t1=nz(o[-1]-o[-2]) if (i==m-1 and cut1 is not None) else d[-1]
            if slope[i]==0 and i>0: t0=d[0]
            a,b,e=_fit(o,t0,t1); sides[s].append((o[0],a,b,e))
    L,R=sides; out=Path(); pen=out.getPen(glyphSet=None); T=lambda v:(float(v[0]),float(v[1]))
    pen.moveTo(T(L[0][0]))
    for s in L: pen.curveTo(T(s[1]),T(s[2]),T(s[3]))
    pen.lineTo(T(R[-1][3]))
    for s in R[::-1]: pen.curveTo(T(s[2]),T(s[1]),T(s[0]))
    pen.closePath(); return U(out)
def svg(p,nd=1):
    f=lambda v:('%.*f'%(nd,v)).rstrip('0').rstrip('.'); s=''
    for v,a in p:
        if v==PathVerb.CLOSE: s+='Z'
        else: s+={PathVerb.MOVE:'M',PathVerb.LINE:'L',PathVerb.QUAD:'Q',PathVerb.CUBIC:'C'}[v]+' '.join(f(c) for q in a for c in (q[0],-q[1]))
    return s
