"""Lowercase, and the parts every letter is made of: stem, ring, arch, bowl, hook."""
from outlines import *
class Face:
    name='base'; w=118; t=98; xh=520; cap=705; asc=765; desc=-205; ov=11; k=.56; sb=62; rb=38   # sb beside a stem, rb beside a round
    nw=300; ow=560; jn=.62; flare=0; single=False; cw=None; capw=None; barw=92; tail=True; ker={}; track=0
    def __init__(s): s.g={}; s.capw=s.capw or s.w*1.06
    # --- parts
    def stem(s,x,y0,y1,w=None,top='cut',bot='flat'):
        w=w or s.w; f=s.flare
        if not f:
            return D(box(x,y0,x+w,y1),s.topcut(x,y1,w)) if top=='cut' else box(x,y0,x+w,y1)
        h=min(150,(y1-y0)*.45); a=f if top else 0; b=f if bot else 0
        # a flared stem: straight in the middle, opening in one curve at each end; tops lean like a broad pen
        L=f*1.5 if top=='cut' else a; R=0 if top=='cut' else a; dip=s.lean if top=='cut' else 0
        return P((x-b,y0),(x+w+b,y0),[(x+w+b*.25,y0+h*.18),(x+w,y0+h*.5),(x+w,y0+h)],(x+w,y1-h),*( [[(x+w,y1-h*.5),(x+w+R*.25,y1-h*.18),(x+w+R,y1)]] if R else [(x+w,y1)]),
                 (x-L,y1-dip),[(x-L*.25,y1-dip-h*.22),(x,y1-dip-h*.5),(x,y1-dip-h)],(x,y0+h),[(x,y0+h*.5),(x-b*.25,y0+h*.18),(x-b,y0)])
    def topcut(s,x,y,w): return box(x-5,y,x+w+5,y+5)
    def ring(s,x0,x1,y0,y1,w=None,t=None,k=None,ki=None):
        w=w or s.w;t=t or s.t;k=k or s.k; return D(ell(x0,y0,x1,y1,k),ell(x0+w,y0+t,x1-w,y1-t,ki or k+.01))
    def arch(s,xl,xr,yb,yt,w=None,t=None,bot='flat'):
        """a shoulder from a stem at xl to a leg that ends at xr"""
        w=w or s.w;t=t or s.t;h=yt-yb;k=s.k;cx=xl+(xr-xl)*.50;ys=yt-h*.44;yj=yt-h*.25;ci=xl+(xr-w-xl)*.515;yi=yt-h*s.jn*.72;si=yt-t-(h*.44-t*.55)
        a=P((xr,yb),(xr,ys),[(xr,ys+(yt-ys)*k),(cx+(xr-cx)*k,yt),(cx,yt)],[(cx-(cx-xl)*.52,yt),(xl,yt-(yt-yj)*.62),(xl-2,yj)],(xl-2,yi),[(xl,yi+(yt-t-yi)*.62),(ci-(ci-xl)*.56,yt-t),(ci,yt-t)],[(ci+(xr-w-ci)*k,yt-t),(xr-w,si+(yt-t-si)*k),(xr-w,si)],(xr-w,yb))
        if s.flare: a=U(a,I(s.stem(xr-w,yb,yb+h,w,top=None),box(0,yb-1,2000,yb+150)))
        return a
    def bowl(s,x0,x1,y0,y1,side,w=None,t=None,k=None):
        """a bowl that leans on a stem; side says where the stem is. x0..x1 run from the stem's far edge"""
        w=w or s.w;t=t or s.t;k=k or s.k
        if side=='l': o=ell(x0+w*.30,y0,x1,y1,k); i=ell(x0+w+s.nib,y0+t,x1-w,y1-t,k+.02)
        else: o=ell(x0,y0,x1-w*.30,y1,k); i=ell(x0+w,y0+t,x1-w-s.nib,y1-t,k+.02)
        return o,i
    nib=0; lean=34
    def dot(s,cx,y,size=None): r=(size or s.w*1.2)/2; return ell(cx-r,y,cx+r,y+2*r)
    def put(s,ch,p,l,r):
        """l and r are the white beside the letter"""
        b=p.bounds; s.g[ch]=(mv(p,l-b[0]),b[2]-b[0]+l+r)
    # --- letters
    def build(s):
        w,t,xh,ov,sb,rb,k=s.w,s.t,s.xh,s.ov,s.sb,s.rb,s.k; n1=w+s.nw; asc,desc,cap=s.asc,s.desc,s.cap; ow=s.ow
        put=s.put
        put('l',s.l(),sb,sb); i=s.stem(0,0,xh); dy=xh+s.dg
        put('i',U(i,s.dot(w/2+s.dx,dy)),sb,sb)
        put('n',U(s.stem(0,0,xh),s.arch(w,n1,0,xh+ov)),sb,sb-6)
        put('h',U(s.stem(0,0,asc),s.arch(w,n1,0,xh+ov)),sb,sb-6)
        m1=w+s.nw*.93; m2=m1+s.nw*.93; put('m',U(s.stem(0,0,xh),s.arch(w,m1,0,xh+ov),s.arch(m1-w*.22,m2,0,xh+ov)),sb,sb-6)
        u=xf(U(box(0,0,w,xh),s.arch(w,n1,0,xh+ov)) if not s.flare else U(s.stem(0,0,xh,bot=None),s.arch(w,n1,0,xh+ov)),(-1,0,0,-1,n1,xh)); put('u',u,sb-6,sb)
        put('o',s.ring(0,ow,-ov,xh+ov),rb,rb); put('a',s.a(),rb-4,sb-4)
        for ch,side,y0,y1 in (('b','l',0,asc),('d','r',0,asc),('p','l',desc,xh),('q','r',desc,xh)):
            bw=ow*.985; o,c=s.bowl(0,bw,-ov,xh+ov,side); x=0 if side=='l' else bw-w
            put(ch,D(U(s.stem(x,y0,y1,top='cut'),o),c),*((sb,rb) if side=='l' else (rb,sb)))
        put('g',s.gg(),rb,sb); put('e',s.e(),rb,rb-4); put('c',s.c(),rb,rb-16); put('s',s.s(0,s.sw,-ov,xh+ov),rb-4,rb-4)
        put('r',s.r(),sb,8); put('t',s.tt(),14,18); put('f',s.f(),16,6); put('j',s.j(),0,sb)
        put('v',s.vee(s.vw,xh),10,10); put('w',s.dub(),12,12); put('y',s.y(),10,10); put('x',s.ex(),12,12)
        pr=w*.60; put('.',ell(0,-ov*.6,pr*2,2*pr-ov*.6,k),40,40); put(',',s.comma(pr),40,40)
        s.caps(); s.figs(); s.adj()
    def adj(s): pass
    dx=0; dg=58; sw=470; vw=520
    def l(s): return s.stem(0,0,s.asc)
    def a(s):
        w,t,xh,ov,k=s.w,s.t,s.xh,s.ov,s.k; W=s.aw; top=xh+ov; c=W*.49; x=W-w
        hk=xf(s.hook(c,-top,-(top-t),W-(s.ahx),W-s.ahx-s.term,-xh*s.at,s.acut),(-1,0,0,-1,W-0,0)); c2=W-c
        r=P((c2-1,top),[(c2+(W-c2)*(k+.05),top),(W,xh*.60+(top-xh*.60)*.56),(W,xh*.60)],(W,xh*.3),(x,xh*.3),(x,xh*.60),[(x,xh*.60+(top-t-xh*.6)*.62),(c2+(x-c2)*(k),top-t),(c2-1,top-t)])
        yo,yi=xh*.585+t*.40,xh*.585-t*.42; b0=-ov; m=xh*.285; cb=W*.43
        o=P((x+w*.4,yo),[(x-20,yo-6),(W*.60,yo-10),(W*.50,yo-20)],[(W*.16,yo-52),(0,xh*.47),(0,m)],[(0,m-(m-b0)*k),(cb-cb*k,b0),(cb,b0)],[(W*.62,b0),(x-10,xh*.045),(x+w*.4,xh*.20)])
        i=P((x,yi),[(W*.66,yi-3),(W*.60,yi-8),(W*.53,yi-18)],[(W*.37,yi-38),(w,xh*.40),(w,m+4)],[(w,m+4-(m+4-b0-t*.92)*k),(cb+20-(cb+20-w)*k,b0+t*.92),(cb+20,b0+t*.92)],[(W*.60,b0+t*.92),(x-25,xh*.175),(x,xh*.255)])
        return D(U(hk,r,o,s.stem(x,0,xh*.55,top=None) if not s.flare else s.afoot(W)),i)
    ahx=18
    at=.70; term=None; acut=0; aw=480
    def hook(s,c,yo,yi,xo,xi,end,lean=0,back=()):
        """a curled end drawn as an outer and an inner curve, going right and up; lean raises the inner corner"""
        k=s.k; e2=end+lean
        return P((c,yo),[(c+(xo-c)*(k+.02),yo),(xo,end-(end-yo)*.52),(xo,end)],(xi,e2),[(xi,e2-(e2-yi)*.62),(c+(xi-c)*k,yi),(c,yi)],*back)
    def arc(s,O,sg,end,xo,term,tb,lean):
        """the open half of c and e: from the left extreme, round, to a terminal"""
        w,k=s.w,s.k; y0,y1=-s.ov,s.xh+s.ov; cy=(y0+y1)/2; c=O*.505; yi=y0+tb
        p=s.hook(c,y0,yi,xo,xo-term,end,lean,([(c-(c-w)*(k+.01),yi),(w,cy-(cy-yi)*(k+.01)),(w,cy)],(0,cy),[(0,cy-(cy-y0)*k),(c-c*k,y0),(c,y0)]))
        return p if sg>0 else xf(p,(1,0,0,-1,0,y0+y1))
    def e(s):
        w,t,xh,ov=s.w,s.t,s.xh,s.ov; W=s.ow*.975; y0,y1=-ov,xh+ov; m=xh*s.em; b=s.bar; cy=(y0+y1)/2; gap=m-b/2
        top=I(s.ring(0,W,y0,y1),U(box(-5,cy-.5,W/2+.5,y1+5),box(W/2,gap,W+5,y1+5)))
        return U(top,box(w*.6,m-b/2,W-w*.6,m+b/2),s.arc(W,1,xh*s.eh,W-s.ein,s.term,s.tb or t,s.ecut))
    em=.535; tb=None; ein=12
    bar=84; eo=1; eh=.235; ecut=0
    def c(s):
        W=s.ow*.97; f=lambda sg:s.arc(W,sg,s.xh*s.ch,W-s.cin,s.term,(s.tb if sg>0 else None) or s.t,s.ecut)
        return U(f(1),f(-1))
    ch=.30; cin=20
    def s(s,x0,x1,y0,y1,w=None,t=None):
        w=w or s.w*1.0;t=t or s.t*.97;W=x1-x0;H=y1-y0;k=s.k;e=s.sterm or s.term; c=x0+W*.505; lo,ro=x0+W*.025,x1; li,ri=lo+w*.95,ro-w*.98
        q,qi,p,pi_=y0+H*.715,y0+H*.735,y0+H*.285,y0+H*.262; a=math.radians(s.spine); T=(math.cos(a),-math.sin(a)); N=(math.sin(a),math.cos(a)); h=w*.475
        C=(x0+W*.50,y0+H*.505); A=(C[0]-N[0]*h,C[1]-N[1]*h); B=(C[0]+N[0]*h,C[1]+N[1]*h); al=lambda Q,d:(Q[0]+T[0]*d,Q[1]+T[1]*d)
        ya,yc=y0+H*s.sa,y0+H*(1-s.sa-.005); m=W*.045; tx=x1-m; bx=x0
        ln=s.scut
        return U(P((c,y1),[(c-(c-lo)*k,y1),(lo,q+(y1-q)*k),(lo,q)],[(lo,q-(q-A[1])*.55),al(A,-(A[0]-lo)*.52),A],[al(A,(ri-A[0])*.62),(ri,pi_+(A[1]-pi_)*.42),(ri,pi_)],[(ri,pi_-(pi_-y0-t)*k),(c+(ri-c)*k,y0+t),(c,y0+t)],
                 (bx+e,yc-0)if 0 else [(c-(c-bx-e)*k,y0+t),(bx+e,yc-ln-(yc-ln-y0-t)*.62),(bx+e,yc-ln)],(bx,yc),[(bx,yc-(yc-y0)*.52),(c-(c-bx)*(k+.02),y0),(c,y0)],
                 [(c+(ro-c)*k,y0),(ro,p-(p-y0)*k),(ro,p)],[(ro,p+(B[1]-p)*.55),al(B,(ro-B[0])*.52),B],[al(B,-(B[0]-li)*.62),(li,qi-(qi-B[1])*.42),(li,qi)],[(li,qi+(y1-t-qi)*k),(c-(c-li)*k,y1-t),(c,y1-t)],
                 [(c+(tx-e-c)*k,y1-t),(tx-e,ya+ln+(y1-t-ya-ln)*.62),(tx-e,ya+ln)],(tx,ya),[(tx,ya+(y1-ya)*.52),(c+(tx-c)*(k+.02),y1),(c,y1)]))
    spine=17; sa=.69
    sterm=None
    scut=0
    def r(s):
        w,t,xh,ov=s.w,s.t,s.xh,s.ov; R=s.rw
        return U(s.stem(0,0,xh),stroke((w*.72,xh*.55),[[(w*.80,xh*.80),(w+R*.28,xh+ov-t*.52),(w+R,xh+ov-t*.52)]],[w*.45,t*1.04],cut1=90))
    rw=175
    def tt(s):
        w,t,xh,ov=s.w,s.t,s.xh,s.ov; x=90; top=xh+150; R=x+w+s.tr
        h=stroke((x+w/2,top-60),[(x+w/2,xh*.33),[(x+w/2,xh*.33-(xh*.33-t*.5)*.62),(x+w/2+55,t*.48-ov*.5),(x+w/2+120,t*.48-ov*.5)],(R,t*.48-ov*.5)],[w,w,t,t])
        return U(h,s.stem(x,xh*.5,top,top='cut',bot=None),box(0,xh-s.bar,R,xh))
    tr=120
    def f(s):
        w,t,xh=s.w,s.t,s.xh; x=86; top=s.asc+s.ov-t/2; R=x+w+s.fr
        h=stroke((x+w/2,xh*.5),[(x+w/2,top-150),[(x+w/2,top-50),(x+w/2+50,top),(x+w/2+135,top)],(R,top)],[w,w,t,t])
        return U(h,s.stem(x,0,xh*.7,top=None),box(0,xh-s.bar,R-12,xh))
    fr=118
    def j(s):
        w,t,xh,d=s.w,s.t,s.xh,s.desc; yb=d+t/2
        h=stroke((w/2,xh*.4),[(w/2,d+185),[(w/2,d+185-(185-t/2)*.62),(w/2-50,yb),(w/2-120,yb)],(-s.jl,yb)],[w,w,t,t])
        return U(h,s.stem(0,xh*.25,xh,bot=None),s.dot(w/2+s.dx,xh+s.dg))
    jl=72
    def gg(s):
        w,t,xh,ov=s.w,s.t,s.xh,s.ov; bw=s.ow*.985; o,c=s.bowl(0,bw,-ov+4,xh+ov,'r'); x=bw-w; yo=s.desc-8; yi=yo+t; c0=bw*.49; k=s.k
        leg=P((bw,xh*.4),(bw,20),[(bw,20-(20-yo)*(k+.06)),(c0+(bw-c0)*(k+.04),yo),(c0,yo)],(c0,yi),[(c0+(x-c0)*(k+.08),yi),(x,12-(12-yi)*.55),(x,12)],(x,xh*.4))
        hk=xf(s.hook(c0,yo,yi,bw-s.gx,bw-s.gx-s.term,s.desc*s.gh,s.gcut),(-1,0,0,1,bw,0)); c1=bw-c0
        return U(D(U(s.stem(bw-w,0,xh,bot=None),o),c),xf(leg,(1,0,0,1,0,0)),mv(hk,2*c0-bw+1,0))
    gx=34; gh=.34
    gcut=0
    def vee(s,W,H,w=None,th=None):
        w=w or s.w*1.06; th=th or s.w*s.thin; c=W/2; f=s.flare
        y=H*(.235 if not f else .22); A,B,C_=w*1.05,W-th*1.05,w*.50
        if not f: return P((0,H),(A,H),(c+(w-th)*.5+2,y),(B,H),(W,H),(c+C_,0),(c-C_,0))
        def on(a,b,d): q=d/math.hypot(b[0]-a[0],b[1]-a[1]); return (a[0]+(b[0]-a[0])*q,a[1]+(b[1]-a[1])*q)
        def br(a,b,sg): return (a[0]+sg*f,a[1]),on(a,b,48),on(a,b,105),lambda: None
        ol,il,ir,or_=((0,H),(c-C_,0)),((A,H),(c+(w-th)*.5+2,y)),((B,H),(c+(w-th)*.5+2,y)),((W,H),(c+C_,0))
        def dn(e,sg): a,b=e; return (a[0]+sg*f,H),[(on(a,b,12)[0]+sg*f*.35,H-14),on(a,b,48),on(a,b,110)]
        def up(e,sg): a,b=e; return on(a,b,110),[on(a,b,48),(on(a,b,12)[0]+sg*f*.35,H-14),(a[0]+sg*f,H)]
        p,cv=dn(il,1); q,cu=up(ir,-1); r,cw=dn(or_,1); u,cx=up(ol,-1)
        return P(p,cv,(c+(w-th)*.5+2,y),q,cu,r,cw,(c+C_,0),(c-C_,0),u,cx)
    def ser(s,cx,y,w,up=-1):
        f=s.flare; h=70*up; a=w/2+f; return P((cx-a,y),(cx+a,y),[(cx+w*.5,y+h*.25),(cx+w*.42,y+h*.6),(cx+w*.30,y+h)],(cx-w*.30,y+h),[(cx-w*.42,y+h*.6),(cx-w*.5,y+h*.25),(cx-a,y)])
    def dub(s):
        W=s.vw*s.wk; v=s.vee(W,s.xh,s.w*1.0,s.w*.95*s.thin); return U(v,mv(v,W-s.w*.98))
    wk=.90; thin=1.0
    def y(s):
        W=s.vw;H=s.xh;v=s.vee(W,H);c=W/2;C_=s.w*1.06*.5;d=s.desc;t=s.t;th=s.w*1.05*s.thin
        m=(W-c-C_)/H; R=lambda y:c+C_+m*y; L=lambda y:R(y)-th*1.02; yr,yl=d*.05,d*.02; xe=c-W*s.yt; e=lambda f,y0,y1:y0+(y1-y0)*f
        arm=P((R(H*.3),H*.3),(R(yr),yr),[(R(e(.62,yr,d)),e(.62,yr,d)),(e(.56,xe,R(yr)),d),(xe,d)],(xe,d+t),[(e(.50,xe,L(yl)),d+t),(L(e(.55,yl,d+t)),e(.55,yl,d+t)),(L(yl),yl)],(L(H*.3),H*.3))
        p=(c-C_)/H; q=-(L(0)-(c-C_))/(p+m)   # the left stroke runs down until it meets the tail
        return U(v,arm,P((c-C_-p*-2,2),(c,2),(L(q)+6,q),(L(q),q))) if q<-3 else U(v,arm)
    yt=.34
    def ex(s):
        W=s.vw*.98;xh=s.xh;w=s.w*1.22; return U(P((0,xh),(w,xh),(W,0),(W-w,0)),P((W-w*.97*s.thin,xh),(W-4,xh),(w*.97*s.thin,0),(4,0)))
    def comma(s,r):
        y=-s.ov*.6; return U(ell(0,y,2*r,y+2*r,s.k),P((r*.9,y+r*.5),(2*r,y+r),[(2*r,y-r*.35),(r*1.45,y-r*1.25),(r*.35,y-r*1.75)],(r*.10,y-r*1.25),[(r*.7,y-r*.9),(r*1.0,y-r*.5),(r*1.0,y-.1*r)]))
    # --- capitals and figures
    def lobe(s,x1,y0,y1,w,t,k=None,full=False):
        k=k or s.k; r=(y1-y0)/2; c=(y0+y1)/2; a=x1 if full else min(r*1.12,x1*.6); q=lambda X,R,A:P((0,c-R),(X-A,c-R),[(X-A+A*k,c-R),(X,c-R*k),(X,c)],[(X,c+R*k),(X-A+A*k,c+R),(X-A,c+R)],(0,c+R)); return q(x1,r,a),q(x1-w,r-t,x1-w if full else max(a-w*.55,r*.5))
    def caps(s):
        w,t,c,sb,rb=s.capw,s.t*1.02,s.cap,s.sb+8,s.rb; f=s.flare
        b0=c*.525; L0,l0=s.lobe(500*s.ck,0,b0+t*.45,w*1.02,t); L1,l1=s.lobe(468*s.ck,b0-t*.45,c,w*.98,t); st=s.cstem(0,c,w); edge=box(w,-9,2000,c+9)
        B=U(st,I(D(L0,I(l0,edge)),box(w*.5,-9,2000,c+9)),I(D(L1,I(l1,edge)),box(w*.5,-9,2000,c+9))); s.put('B',B,sb,rb-4)
        Lp,lp=s.lobe(492*s.ck,c*.40,c,w,t); s.put('P',U(st,I(D(Lp,I(lp,edge)),box(w*.5,-9,2000,c+9))),sb,rb-10)
        s.put('S',s.s(0,s.sw*1.16,-s.ov,c+s.ov,w*1.02,t),rb,rb)
    def cstem(s,y0,y1,w): return s.stem(0,y0,y1,w,top=None if not s.flare else 'flat')
    ck=1; fw=560; f0=520
    def figs(s):
        """figures share one width, so money lines up"""
        w,t,c,ov,k=s.w*1.0,s.t*.98,s.cap,s.ov,s.k; F=s.fw; y0,y1=-ov,c+ov
        def put(ch,p,nudge=0): b=p.bounds; s.g[ch]=(mv(p,(F-(b[2]-b[0]))/2-b[0]+nudge),F)
        put('0',s.ring(0,s.f0,y0,y1,w,t,k+.03)); W=s.f0
        one=s.cstem(0,c,w) if not s.flare else s.stem(0,0,c,w,top=None); put('1',U(one,s.flag(w,c)),-12)
        ty=y1-t/2; r2=W-w*.55
        two=stroke((W*.50,ty),[[(W*.50+(r2-W*.50)*k,ty),(r2,c*.77+(ty-c*.77)*k),(r2,c*.755)],[(r2,c*.58),(W*.66,c*.45),(W*.50,c*.315)],(w*(.48 if not s.flare else .66),t*.45)],[t,w,w*.94,w*.92])
        two=U(two,xf(s.hook(W*.5-1,-y1,-(y1-t),W-8,W-8-s.term,-c*.685,s.acut),(-1,0,0,-1,W,0)))
        two=U(I(two,box(-60,t*.3,W+60,c+50)),box(0,0,W*.985,t)); put('2',D(two,box(-80,-20,0,c*.3)))
        put('8',s.eight(W,y0,y1,w,t))
        six=s.six(W,y0,y1,w,t); put('6',six); put('9',xf(six,(-1,0,0,-1,W,c)))
        D_=s.dollar(W,w,t,c); put('$',D_)
    def flag(s,w,c): return P((w*.6,c),(w*.5,c),(-165,c-150),(-165,c-150-s.t*1.12),(w*.6,c-s.t*1.18+20))
    def eight(s,W,y0,y1,w,t):
        m=(y0+y1)/2+(y1-y0)*.03; a=s.ring(0,W,y0,m+t*.44,w*.98,t,s.k+.02); u=W*.055; return U(a,s.ring(u,W-u,m-t*.44,y1,w*.92,t*.95,s.k+.02))
    def six(s,W,y0,y1,w,t):
        H=(y1-y0); r=s.ring(0,W,y0,y0+H*.645,w*.98,t); arm=stroke((w*.49,y0+H*.33),[[(w*.49,y0+H*.60),(W*.34,y0+H*.85),(W*.60,y1-s.ov)]],[w*.98,w*.98],cut1=0); return U(r,arm)
    def dollar(s,W,w,t,c):
        b=s.w*.62; S=s.s(0,W*.97,-s.ov,c+s.ov,w*.94,t*.93); x=W*.485; return U(S,box(x-b/2,c-10,x+b/2,c+82),box(x-b/2,-82,x+b/2,10))
