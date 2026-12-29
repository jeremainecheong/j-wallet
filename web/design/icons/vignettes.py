"""Large banknote-style vignettes on a 96 grid. Tone is carried only by engraved lines that swell and thin."""
from pen import *
from glyphs import rr
G=gouge
P=lambda l:union(*[parse(x) if isinstance(x,str) else x for x in l])
def pp(x): return parse(x) if isinstance(x,str) else x
def smooth(pts):                      # Catmull-Rom through the knots, as cubics
    s='';n=len(pts)
    for i in range(n-1):
        a,b,c,d=pts[max(i-1,0)],pts[i],pts[i+1],pts[min(i+2,n-1)]
        s+='C%.2f %.2f %.2f %.2f %.2f %.2f'%(b[0]+(c[0]-a[0])/6,b[1]+(c[1]-a[1])/6,c[0]-(d[0]-b[0])/6,c[1]-(d[1]-b[1])/6,*c)
    return s
def hatch(region,tone,ang=0,sp=2.4,bend=0,knots=9,lo=.1,phase=0):
    """Fill region with parallel lines; tone(u,v) in 0..1 (region-relative) sets how much of the pitch is ink."""
    R=pp(region); x0,y0,x1,y1=R.bounds; cx,cy=(x0+x1)/2,(y0+y1)/2; rad=math.hypot(x1-x0,y1-y0)/2+1
    c,s=math.cos(math.radians(ang)),math.sin(math.radians(ang)); o=Path(); m=int(rad/sp)+4+int(abs(bend)/sp)
    for k in range(-m,m+1):
        up=[];dn=[]
        for i in range(knots+1):
            a=-rad+2*rad*i/knots; b=(k+phase)*sp+bend*(a/rad)**2
            x,y=cx+a*c-b*s,cy+a*s+b*c
            t=max(lo,min(.86,tone(max(0,min(1,(x-x0)/(x1-x0))),max(0,min(1,(y-y0)/(y1-y0))))))*sp/2
            up.append((x+s*t,y-c*t)); dn.append((x-s*t,y+c*t))
        dn=dn[::-1]
        l=parse('M%.2f %.2f'%up[0]+smooth(up)+'L%.2f %.2f'%dn[0]+smooth(dn)+'Z'); o=union(o,l)
    return inter(o,R)
def line(d,w=1.1,cap='round'): return Nib(w,w*.8,-18).sweep(d,1,cap)
def edge(d,t=1.05,s=.9):              # outline: thin to the light, heavy in shadow
    o=pp(d); q=Path(o); q.stroke(2*t,LineCap.ROUND_CAP,LineJoin.MITER_JOIN,4); q.convertConicsToQuads(.01); q.simplify(fix_winding=True,keep_starting_points=False)
    i=minus(o,q); return minus(o,inter(i,xf(i,(1,0,0,1,-s,-s))))
class Plate:
    """Paint back to front: put() knocks out what is behind the shape, with a hair of paper around it."""
    def __init__(s): s.ink=Path()
    def put(s,shape,*ink,gap=0,hold=None):
        sh=pp(shape); k=sh
        if gap:
            q=Path(sh); q.stroke(2*gap,LineCap.ROUND_CAP,LineJoin.ROUND_JOIN,4); q.convertConicsToQuads(.01); k=union(sh,q)
        s.ink=minus(s.ink,k); s.ink=union(s.ink,*[pp(i) for i in ink]); return s
    def add(s,*ink): s.ink=union(s.ink,*[pp(i) for i in ink]); return s
    def cut(s,*c): s.ink=minus(s.ink,P(c)); return s
lerp=lambda a,b,t:a+(b-a)*max(0,min(1,t))
side=lambda a=.15,b=.75:(lambda u,v:lerp(a,b,(u*.65+v*.35)**1.5))
cyl=lambda u,v:lerp(.75,.12,u/.3) if u<.3 else lerp(.12,.85,((u-.3)/.7)**1.2)
def moved(p,a=0,x=0,y=0,cx=48,cy=48,k=1):
    c,s=k*math.cos(math.radians(a)),k*math.sin(math.radians(a)); return xf(pp(p),(c,s,-s,c,cx-c*cx+s*cy+x,cy-s*cx-c*cy+y))
def dollar(x,y,h):
    k=h/12.; m=(k,0,0,k,x-12*k,y-12*k)
    return xf(union(Nib(2.6,1,-14).sweep("M15.3 9.5C14.9 8 13.8 7.3 12.1 7.3C10.3 7.3 9.1 8.2 9.1 9.7C9.1 12.9 15.4 11.1 15.4 14.4C15.4 15.8 14 16.7 12.1 16.7C10.3 16.7 9.1 15.9 8.7 14.3"),parse("M11.6 5.3H12.6V18.7H11.6Z")),m)
def coin(x,y,r,depth=(3,2.2),mark=True,ang=0):
    dx,dy=depth; back=pp(ell(x+dx,y+dy,r)); face=pp(ell(x,y,r)); hullp=face
    for i in range(1,9): hullp=union(hullp,pp(ell(x+dx*i/8,y+dy*i/8,r)))
    rim=minus(hullp,face); n=int(r*2.4)
    reeds=inter(P([f'M{x+dx*.5+(r-3)*math.cos(a):.2f} {y+dy*.5+(r-3)*math.sin(a):.2f}L{x+dx*.5+(r+5)*math.cos(a-.022):.2f} {y+dy*.5+(r+5)*math.sin(a-.022):.2f}L{x+dx*.5+(r+5)*math.cos(a+.022):.2f} {y+dy*.5+(r+5)*math.sin(a+.022):.2f}Z' for a in [2*math.pi*i/(n*1.6) for i in range(int(n*1.6))]]),rim)
    inner=pp(ell(x,y,r*.8)); field=hatch(ell(x,y,r*.8),lambda u,v:lerp(.12,.62,(u+v)/2-.12) ,ang,max(1.15,r*.078),r*.06)
    m=dollar(x,y,r*.98); halo=Path(m); halo.stroke(r*.1,LineCap.ROUND_CAP,LineJoin.ROUND_JOIN,4); halo.convertConicsToQuads(.01)
    ink=[edge(hullp,.9,.8),reeds,edge(face,.7,.5),edge(inner,.6,.35)]
    f=minus(field,union(m,halo)) if mark else field
    bn=int(r*1.35); beads=[ell(x+r*.89*math.cos(2*math.pi*i/bn),y+r*.89*math.sin(2*math.pi*i/bn),r*.028) for i in range(bn)]
    return hullp,ink+[f]+([m] if mark else [])+beads
V={}
def v_coin():
    p=Plate(); h,i=coin(45,46,36,(5,4)); return p.put(h,*i).ink
V['coin']=v_coin
def note(x,y,w,h,a):                  # a banknote
    b=pp(rr(x,y,w,h,1.6)); cx,cy=x+w/2,y+h/2
    ink=[edge(b,.7,.5),edge(rr(x+2.4,y+2.4,w-4.8,h-4.8,.8),.35,.2),hatch(ell(cx,cy,h*.3,h*.34),side(.2,.75),20,1.5),edge(ell(cx,cy,h*.3,h*.34),.5,.4),
      hatch(f'M{x+4} {y+4}H{cx-h*.42}V{y+h-4}H{x+4}Z',lambda u,v:.18+.2*math.sin(v*3.1),0,1.9,1.2),hatch(f'M{cx+h*.42} {y+4}H{x+w-4}V{y+h-4}H{cx+h*.42}Z',lambda u,v:.2+.25*math.sin(v*3.1),0,1.9,-1.2)]
    q=lambda s:moved(s,a,cx=cx,cy=cy); return q(b),[q(i) for i in ink]
def v_wallet():
    p=Plate()
    b,i=note(20,11,54,28,-9); p.put(b,*i); b,i=note(17,17,56,28,-3); p.put(b,*i,gap=.6)
    body="M8 36C8 32.5 10 30.8 13.5 30.8H79C85 30.8 88 33.8 88 39.6V78C88 84 85 87 79 87H18C11.2 87 8 83.8 8 77Z"
    p.put(body,edge(body,1.2,1.4),hatch(body,lambda u,v:lerp(.2,.8,(u*.55+v*.6)**1.7),0,2.35,5,9),gap=.7)
    lip="M8 36C8 32.5 10 30.8 13.5 30.8H79C85 30.8 88 33.8 88 39.6C62 43.4 34 43.4 8 38.6Z"
    p.put(lip,edge(lip,1,.6),hatch(lip,lambda u,v:.14+.2*u,0,2,3.4),gap=.5)
    p.cut(line("M13.4 46V80",2.7)); p.cut(line("M13.4 81H82.6",2.7)); p.cut(line("M82.6 80V71",2.7))
    for k in range(8): p.add(line(f"M13.4 {46+k*4.1:.1f}V{48.1+k*4.1:.1f}",1.1))
    for k in range(15): p.add(line(f"M{18.4+k*4.1:.1f} 81H{20.5+k*4.1:.1f}",1.1))
    st="M91 50H70C63.6 50 59.6 54 59.6 60S63.6 70 70 70H91Z"
    p.put(st,edge(st,1.1,1.1),hatch(st,lambda u,v:lerp(.12,.6,v),0,2),gap=.8)
    h,i=coin(70,60,5.6,(.9,.8),False); return p.put(h,*i,gap=.7).ink
V['wallet']=v_wallet
def v_mail():
    p=Plate(); env="M10 38L45.6 11.4C47.2 10.2 48.8 10.2 50.4 11.4L86 38V80C86 84 84 86 80 86H16C12 86 10 84 10 80Z"
    p.put(env,edge(env,1.1,1.2),hatch(env,lambda u,v:.62-.2*u,0,2,0))
    let=rr(19,20,58,58,2); p.put(let,edge(let,.8,.8),gap=.7)
    for k,(a,b) in enumerate([(26,50),(26,70),(26,70),(26,62)]): p.add(G(f"M{a} {38+k*5.4}C{a+10} {37.4+k*5.4} {b-10} {38.6+k*5.4} {b} {38+k*5.4}",1.3,.7,.5))
    h,i=coin(66,30,6.2,(1,.8),False); p.put(h,*i)
    left="M10 38L48 64L10 84Z"; right="M86 38L48 64L86 84Z"; bot="M12 85.4L45 59.6C46.8 58.2 49.2 58.2 51 59.6L84 85.4C83 85.9 81.6 86 80 86H16C14.4 86 13 85.9 12 85.4Z"
    p.put(left,edge(left,.9,.5),hatch(left,lambda u,v:lerp(.42,.12,u),34,2.2),gap=.4); p.put(right,edge(right,.9,.5),hatch(right,lambda u,v:lerp(.35,.8,u),-34,2.2),gap=.4)
    p.put(bot,edge(bot,1,.8),hatch(bot,lambda u,v:lerp(.08,.55,v**1.2*(.6+.6*u)),0,2.1),gap=.7); return p.ink
V['mail']=v_mail
SH="M48 6C58 13.4 70 17.6 84 18.8V46C84 67 71.4 82 48 91C24.6 82 12 67 12 46V18.8C26 17.6 38 13.4 48 6Z"
def v_shield():
    p=Plate(); inn=moved(SH,0,0,.2,48,47,.82); p.put(SH,edge(SH,1.2,1.5))
    band=minus(pp(SH),inn); p.add(hatch(band,lambda u,v:lerp(.1,.55,u),90,1.9),edge(inn,.8,.7))
    L=inter(inn,pp("M0 0H48V96H0Z")); R=inter(inn,pp("M48 0H96V96H48Z"))
    p.add(hatch(L,lambda u,v:lerp(.36,.1,u),0,2.2,-3),hatch(R,lambda u,v:lerp(.5,.86,u*.7+v*.3),0,2.2,3))
    ck="M30.4 47.6C35 50 39.4 54 43.6 60.4C49.4 47.4 56.6 37.4 66.8 28.6L70.4 32.2C61 42.6 53.6 55.6 47.4 72.4H42.6C38.6 64 33.4 57.4 26.4 52.6Z"
    return p.put(ck,edge(ck,1,1.1),hatch(ck,lambda u,v:.12+.1*u,60,2.4) if 0 else Path(),gap=1.1).ink
V['shield']=v_shield
def v_cards():
    p=Plate(); b=rr(12,16,66,44,5)
    q=lambda s,a,x,y:moved(s,a,x,y,45,38)
    p.put(q(b,-14,2,2),edge(q(b,-14,2,2),1,.9),q(hatch(b,lambda u,v:lerp(.12,.4,u),0,2.2,4),-14,2,2))
    f=lambda s:q(s,-4,5,24); B=rr(10,14,72,48,5.4)
    stripe="M10 23H82V32.6H10Z"
    p.put(f(B),edge(f(B),1.2,1.3),f(hatch(B,lambda u,v:lerp(.24,.84,(u*.6+v*.5)**1.4),0,2.1,6)),gap=.9)
    p.cut(f("M10 21.8H82V33.8H10Z")); p.add(inter(f(stripe),f(B)),edge(f(B),1.2,1.3))
    chip=rr(17.5,38.6,13,10.4,2); p.put(f(chip),edge(f(chip),.8,.5),f(line("M17.5 43.8H22M26 43.8H30.5M22 38.6V49M26 38.6V49",.7)),gap=.7)
    for k in range(4): p.cut(f(line(f"M{18+k*13.6} 55.4H{26.6+k*13.6}",3)),); 
    for k in range(4): p.add(f(P([ell(18.6+k*13.6+j*2.5,55.4,.85) for j in range(4)])))
    return p.ink
V['cards']=v_cards
def torn(x,y,w,h,n=9,a=2.4):
    d=f'M{x} {y}H{x+w}V{y+h}'; s=w/n
    for i in range(n): d+=f'L{x+w-(i+.5)*s:.2f} {y+h-a*(1.5 if i%3 else 1)}L{x+w-(i+1)*s:.2f} {y+h}'
    return d+'Z'
def receipt(p,x,y,w,h,a=0,rows=4):
    m=lambda s:moved(s,a,cx=x+w/2,cy=y+h/2); t=m(torn(x,y,w,h)); p.put(t,edge(t,1,1.1),m(hatch(f'M{x+w-9} {y+1}H{x+w-1}V{y+h-4}H{x+w-9}Z',lambda u,v:lerp(0,.6,u),90,1.6,0,9,0)),gap=.7)
    p.add(m(rr(x+7,y+7,w*.36,4.4,1)))
    for k in range(rows):
        yy=y+19+k*6.4; p.add(m(G(f"M{x+7} {yy}C{x+12} {yy-.5} {x+w*.4} {yy+.5} {x+w*(.55 if k%2 else .46)} {yy}",1.3,.7,.5)),m(G(f"M{x+w*.68} {yy}C{x+w*.72} {yy} {x+w*.78} {yy} {x+w*.82} {yy}",1.6,1.2,1)))
    yy=y+19+rows*6.4; p.add(m(line(f"M{x+7} {yy-1}H{x+w-9}",.7)),m(rr(x+w*.56,yy+2.6,w*.27,3.6,.8)))
def stack(p,x,y,n,rx=17,ry=6,h=6):
    for k in range(n):
        yy=y-k*h; xx=x+[0,1.4,-.9,.8,-.5][k%5]
        side_=f'M{xx-rx} {yy}V{yy+h}C{xx-rx} {yy+h+ry*1.32} {xx+rx} {yy+h+ry*1.32} {xx+rx} {yy+h}V{yy}Z'
        sh=union(pp(side_),pp(ell(xx,yy,rx,ry)))
        p.put(sh,hatch(sh,lambda u,v:cyl(u,v),90,1.75,0,3),edge(sh,.8,.7),gap=.45)
        t=ell(xx,yy,rx,ry); p.put(t,edge(t,.75,.4),edge(ell(xx,yy,rx*.78,ry*.76),.5,.3))
    p.add(hatch(ell(xx,yy,rx*.78,ry*.76),lambda u,v:lerp(.1,.65,u),0,1.5))
def v_receipt():
    p=Plate(); receipt(p,16,7,48,76,-5); stack(p,68,80,3); return p.ink
V['receipt']=v_receipt
def v_lost():
    p=Plate(); receipt(p,12,8,46,72,-6)
    hd="M66.6 69.4L70.8 65.2L89 82.6C91.6 85.2 87.2 90.4 84.2 87.6Z"; p.put(hd,edge(hd,1,1),hatch(hd,lambda u,v:.6,-46,1.7),gap=.8)
    r=ell(55,52,23); g=ell(55,52,18.4); p.put(r,edge(r,1.1,1.2),hatch(minus(pp(r),pp(g)),side(.2,.8),45,1.7),edge(g,.8,.8),gap=.8)
    p.add(hatch(minus(pp(ell(55,52,17)),pp(ell(50.4,47.4,17.4))),lambda u,v:.5,-45,1.9))
    q="M48 46.4C48.4 41.8 51.4 39.4 55.4 39.4C59.8 39.4 62.8 42 62.8 46C62.8 51.4 57 51.6 56.4 57"
    return p.add(Nib(4.6,2.4,-18).sweep(q,1,'butt'),ell(56,62.6,2.4)).ink
V['lost']=v_lost
def v_scale():
    p=Plate(); post="M45.4 20H50.6L52 74H44Z"; base="M28 86.6C28 79 37 74 48 74S68 79 68 86.6Z"
    p.put(base,edge(base,1,1.2),hatch(base,lambda u,v:cyl(u,v),90,2)); foot=rr(22,85.4,52,5.4,1.4); p.put(foot,edge(foot,.9,.8),hatch(foot,lambda u,v:cyl(u,v),90,1.8),gap=.4)
    p.put(post,edge(post,.8,1),hatch(post,lambda u,v:cyl(u,v),90,1.5))
    beam="M12 27C22 29.4 36 26.4 45.4 20.6C47 19.7 49 19.7 50.6 20.6C60 26.4 74 29.4 84 27L84.6 30.4C73 33.4 60 31 50.4 26.4H45.6C36 31 23 33.4 11.4 30.4Z"
    p.put(beam,edge(beam,.9,.8),hatch(beam,lambda u,v:lerp(.2,.7,v),0,1.6),gap=.5); h,i=coin(48,15,7.6,(1,.8),False); p.put(h,*i,gap=.5)
    for x,dy in((17,0),(79,0)):
        for d in(-13.4,13.4): p.add(line(f"M{x} 29.6L{x+d} 58",.95))
        p.add(line(f"M{x} 29.6V52",.7))
        pan=f"M{x-16} 57.4H{x+16}C{x+15} 66.4 {x+8.4} 70.6 {x} 70.6S{x-15} 66.4 {x-16} 57.4Z"; 
        if x==17: 
            for k in range(3): stack(p,x,52.6,2,8.4,2.4,3.4) if k==0 else None
        else: b,i=note(x-10,40,20,15,-6); p.put(b,edge(b,.8,.7),hatch(b,side(.12,.6),-6,1.7))
        p.put(pan,edge(pan,1,1),hatch(pan,lambda u,v:lerp(.2,.86,u**1.2*.7+v*.35),0,1.9,-4),gap=.5)
    return p.ink
V['scale']=v_scale
def v_bank():
    p=Plate()
    for k,(x,y,w) in enumerate([(7,84,82),(11,78.6,74)]):
        s=f"M{x} {y}H{x+w}V{y+6}H{x}Z"; p.put(s,edge(s,.9,1),hatch(s,lambda u,v:lerp(.15,.6,u),0,1.8))
    wall="M17 43H79V78.6H17Z"; p.put(wall,hatch(wall,lambda u,v:.72,0,1.8))
    door="M42.4 78.6V58C42.4 54 44.6 51.6 48 51.6S53.6 54 53.6 58V78.6Z"; p.put(door,door,gap=.9)
    for x in (15,29,59,73):
        sh=f"M{x} 48H{x+8}L{x+8.6} 74.6H{x-.6}Z"; p.put(sh,hatch(sh,cyl,90,1.55,0,4),edge(sh,.5,.6),gap=.9)
        for y,h,o in((43.4,4.6,2),(74.6,4,2)): s=f"M{x-o} {y}H{x+8+o}V{y+h}H{x-o}Z"; p.put(s,edge(s,.7,.7),gap=.4)
    en="M10 36H86V43.4H10Z"; p.put(en,edge(en,.9,1),hatch(en,lambda u,v:lerp(.1,.5,u),0,1.8),gap=.4)
    ro="M48 7.4L91 32.4V36.4H5V32.4Z"; p.put(ro,edge(ro,1.1,1.1),gap=.4); inn="M48 14.6L78 32H18Z"
    p.add(edge(inn,.6,.5),hatch(inn,lambda u,v:lerp(.25,.8,u),0,1.8)); h,i=coin(48,25.4,5.2,(.7,.6),False); return p.put(h,*i,gap=.7).ink
V['bank']=v_bank
def v_id():
    p=Plate(); b=rr(8,20,80,56,5.6); p.put(b,edge(b,1.2,1.4),hatch(b,lambda u,v:lerp(.1,.3,u*v*1.6),0,2.3,6))
    ph=rr(15,29,28,34,2.4); p.put(ph,edge(ph,.8,.7),gap=.8); I=pp(rr(15.9,29.9,25.6,31.6,1.8)); p.add(hatch(I,lambda u,v:.44,0,1.7))
    sho=inter(I,pp("M14 70C14 58 20 53.4 29 53.4S44 58 44 70Z")); p.put(sho,edge(sho,.7,.6),hatch(sho,side(.3,.85),35,1.7),gap=.6)
    fc="M29 35C34 35 37 38.6 37 43.8S33.6 53.6 29 53.6S21 49 21 43.8S24 35 29 35Z"; p.put(fc,edge(fc,.8,.7),hatch(fc,lambda u,v:lerp(0,.6,(u-.45)/.55),0,1.5,1,9,0),gap=.5)
    hair="M20.4 43.6C19.2 36.2 23 32.2 29 32.2S38.8 36.2 37.6 43.6C36.8 41.6 36.4 40 35.4 38.6C31.8 39.6 27.4 39.2 24.2 37.6C22.8 39.2 21.2 41.2 20.4 43.6Z"; p.put(hair,hair,gap=.3)
    p.put("M48 28H82V55H48Z"); p.add(rr(49.4,30,22,4.4,1)); 
    for k,w in enumerate((29,25,30)): yy=41+k*5.8; p.add(G(f"M49.4 {yy}C58 {yy-.6} {49.4+w-9} {yy+.6} {49.4+w} {yy}",1.4,.8,.5))
    sg=pp(rr(48,60,33,10,1.6)); p.put(sg,edge(sg,.5,.4)); p.add(line("M52 66.6C55 60 57.4 61.4 56 66.4C59 61.4 61 62.6 61.4 66C63.4 63 65 64.4 66.4 65.6C69 64 72 65 77 64",.95)); return p.ink
V['id']=v_id
def v_pocket():
    p=Plate(); h,i=coin(46.4,31,24,(2.6,2)); p.put(h,*i)
    pk="M9 42.4H87V68C87 80.6 80.4 88 68 89.6C54.4 91.4 41.6 91.4 28 89.6C15.6 88 9 80.6 9 68Z"
    p.put(pk,edge(pk,1.3,1.5),hatch(pk,lambda u,v:lerp(.22,.84,(u*.55+v*.55)**1.6),0,2.2,-5),gap=.9)
    hem="M9 42.4H87V53H9Z"; p.put(hem,edge(hem,1.1,.8),gap=.6)
    for k in range(16): p.add(line(f"M{12.6+k*4.55:.2f} 47.8H{14.8+k*4.55:.2f}",1.15))
    return p.ink
V['pocket']=v_pocket
def v_cracked():
    p=Plate(); h,i=coin(45,47,36,(5,4)); full=P(i)
    cr="M55 0L47 18L57 31L43 46L54 60L42 74L48 96"; pts=re.findall(r'-?\d+',cr)
    Lf=pp("M0 0H55L47 18L57 31L43 46L54 60L42 74L48 96H0Z"); Rt=pp("M55 0H96V96H48L42 74L54 60L43 46L57 31L47 18Z")
    k=lambda half,a,x:union(moved(inter(full,half),a,x,0),inter(moved(inter(pp(h),half),a,x,0),moved(minus(inter(pp(h),half),erode2(inter(pp(h),half),.8)),a,x,0)))
    return union(k(Lf,-5,-2.4),k(Rt,5,2.8))
def erode2(p,t):
    q=Path(p); q.stroke(2*t,LineCap.ROUND_CAP,LineJoin.MITER_JOIN,4); q.convertConicsToQuads(.01); q.simplify(fix_winding=True,keep_starting_points=False); return minus(p,q)
V['cracked']=v_cracked
