"""The rest of the alphabet, on top of face.py: capitals, all ten figures, signs, accents. Each letter is one function of the weight."""
from face import *
class Full(A):
    def tile(s,cx,y,d): return rbox(cx-d/2,y,cx+d/2,y+d*.92,d*.22)
    def arcs(s,O,y0,y1,w,t,term,end,xo,lean):  # the open half of C and G
        k=s.k;cy=(y0+y1)/2;c=O*.505;yi=y0+t
        return s.hook(c,y0,yi,xo,xo-term,end,lean,([(c-(c-w)*(k+.01),yi),(w,cy-(cy-yi)*(k+.01)),(w,cy)],(0,cy),[(0,cy-(cy-y0)*k),(c-c*k,y0),(c,y0)]))
    def build(s):
        super().build(); w,t,xh,ov,k,c=s.w,s.t,s.xh,s.ov,s.k,s.cap; W=s.capw; T=s.t*1.02; sb=s.sb+8; rb=s.rb; put=s.put; u=(s.w-140)
        st=lambda x=0,y0=0,y1=c:box(x,y0,x+W,y1)
        # --- capitals
        Aw=700+u; dw=W*1.10; ap=W*.62; inner=c*.79
        m=(Aw/2-ap)/c; d0=dw
        tri=P((0,0),(Aw/2-ap,c),(Aw/2+ap,c),(Aw,0),(Aw-dw,0),(Aw/2+3,inner),(Aw/2-3,inner),(dw,0))
        put('A',U(tri,I(box(0,c*.19,Aw,c*.19+T*.92),P((0,0),(Aw/2-ap,c),(Aw/2+ap,c),(Aw,0)))),12,12)
        O=748+u; f=lambda sg:(lambda p:p if sg>0 else xf(p,(1,0,0,-1,0,c)))(s.arcs(O,-ov,c+ov,W,T,W*.92,c*.285,O*.965,14))
        C=U(f(1),f(-1)); put('C',C,rb+4,rb-8)
        g0=s.arcs(O,-ov,c+ov,W,T,W*.92,c*.30,O*.985,0); G=U(f(-1),g0,box(O*.985-W*.92,c*.299,O*.985,c*.46),box(O*.56,c*.46-T*.92,O*.985,c*.46)); put('G',G,rb+4,sb-12)
        L0,l0=s.lobe(648+u,0,c,W,T); D_=U(st(),D(L0,I(l0,box(W,-9,2000,c+9)))); D_=D(D_,box(-50,-50,0,c+50)); put('D',D_,sb,rb+2)
        Ew=500+u*.6; E=U(st(),box(0,0,Ew,T),box(0,c-T,Ew,c),box(0,c*.525-T*.48,Ew*.93,c*.525+T*.48)); put('E',E,sb,30)
        put('F',U(st(),box(0,c-T,Ew*.97,c),box(0,c*.49-T*.48,Ew*.90,c*.49+T*.48)),sb,22); put('L',U(st(),box(0,0,Ew*.95,T)),sb,20)
        H=640+u; put('H',U(st(),st(H-W),box(0,c*.5-T*.5,H,c*.5+T*.5)),sb,sb); put('I',st(),sb,sb)
        jw=430+u; jo=U(P((jw,c),(jw,c*.34),[(jw,c*.34-(c*.34+ov)*k),(jw*.5+(jw*.5)*k,-ov),(jw*.5,-ov)],(jw*.5,-ov+T),[(jw*.5+(jw*.5-W)*k,-ov+T),(jw-W,c*.34-(c*.34+ov-T)*k),(jw-W,c*.34)],(jw-W,c)),xf(s.hook(jw*.5-1,-ov,-ov+T,jw-4,jw-4-W*.9,c*.27,12),(-1,0,0,1,jw,0))); put('J',jo,16,sb-4)
        Kw=632+u; put('K',U(st(),P((W*.6,c*.30),(Kw-W*1.26,c),(Kw-8,c),(W*.6,c*.30-(-(W*.95))*-1)) if 0 else P((W*.8,c*.25),(W*.8,c*.25+W*1.06),(Kw-W*1.30,c),(Kw-14,c)),P((W*1.62,c*.50),(W*2.28,c*.70),(Kw,0),(Kw-W*1.24,0))),sb,8)
        Mw=800+u*1.6; v=W*1.18; put('M',U(st(),st(Mw-W),P((0,c),(v,c),(Mw/2,c*.34),(Mw-v,c),(Mw,c),(Mw/2+W*.44,c*.06),(Mw/2-W*.44,c*.06))),sb,sb)
        N=660+u; put('N',U(st(),st(N-W),P((0,c),(W*1.13,c),(N,0),(N-W*1.13,0))),sb,sb)
        o=s.ring(0,O+18,-ov,c+ov,W,T); put('O',o,rb+4,rb+4); q=U(o,P((O*.53,c*.27),(O*.53+W*1.05,c*.27),(O*.985,-c*.055),(O*.985-W*1.10,-c*.055))); put('Q',q,rb+4,rb+4)
        Lp,lp=s.lobe(510+u*.8,c*.38,c,W,T); edge=box(W,-9,2000,c+9); R=U(st(),I(D(Lp,I(lp,edge)),box(W*.5,-9,2000,c+9)),P((W*1.55,c*.42),(W*1.55+W*1.16,c*.42),(560+u,0),(560+u-W*1.20,0))); put('R',R,sb,14)
        Tw=590+u; put('T',U(st((Tw-W)/2),box(0,c-T,Tw,c)),18,18)
        Uw=636+u; ys=c*.38; cu=Uw/2; put('U',P((0,c),(0,ys),[(0,ys-(ys+ov)*k),(cu-cu*k,-ov),(cu,-ov)],[(cu+cu*k,-ov),(Uw,ys-(ys+ov)*k),(Uw,ys)],(Uw,c),(Uw-W,c),(Uw-W,ys),[(Uw-W,ys-(ys+ov-T)*k),(cu+(cu-W)*k,T-ov),(cu,T-ov)],[(cu-(cu-W)*k,T-ov),(W,ys-(ys+ov-T)*k),(W,ys)],(W,c)),sb-4,sb-4)
        put('V',s.vee(690+u,c,W*1.05,W*1.05),10,10); Ww=570+u*.9; wv=s.vee(Ww,c,W*1.0,W*.96); put('W',U(wv,mv(wv,Ww-W*.98)),12,12)
        Xw=668+u; q=W*1.28; put('X',U(P((6,c),(6+q,c),(Xw,0),(Xw-q,0)),P((Xw-6-q,c),(Xw-6,c),(q,0),(0,0))),10,10)
        Yw=660+u; z=c*.36; put('Y',U(box(Yw/2-W/2,0,Yw/2+W/2,z+10),P((0,c),(W*1.22,c),(Yw/2,z+W*.72),(Yw-W*1.22,c),(Yw,c),(Yw/2+W/2,z),(Yw/2-W/2,z))),8,8)
        def zed(Z,h,th,b): return U(box(0,0,Z,th),box(0,h-th,Z-6,h),P((0,th*.6),(0,th),(Z-6-b,h-th),(Z-6,h-th),(Z-6,h-th*1.0-.1),(b,th),(b,th*.6)) )
        put('Z',zed(566+u,c,T,W*1.32),28,26); put('z',zed(446+u*.9,xh,t*.97,w*1.26),24,22)
        # --- k
        kw=520+u; kk=U(s.stem(0,0,s.asc),P((w*.8,xh*.20),(w*.8,xh*.20+w*1.04),(kw-w*1.36,xh),(kw-10,xh)),P((w*1.50,xh*.52),(w*2.16,xh*.80),(kw,0),(kw-w*1.28,0))); put('k',kk,s.sb,8)
        s.figures(); s.signs(); s.letters(); s.accents()
    def figures(s):
        w,t,c,ov,k=s.w,s.t*.98,s.cap,s.ov,s.k; W=s.f0; y0,y1=-ov,c+ov; u=s.w-140; m=c*.535
        flip=lambda p,x,y:xf(p,(-1,0,0,-1,x,y)); mir=lambda p,x:xf(p,(-1,0,0,1,x,0))
        x=W*.44; lo,li=s.lobe(W-x,y0,m+t*.5,w,t,full=True); uo,ui=s.lobe(W*.955-x,m-t*.5,y1,w*.96,t,full=True)
        h1=mir(s.hook(W-x-1,y0,y0+t,W-2,W-2-s.term,c*.262,14),W); h2=xf(s.hook(W-x-1,-y1,-(y1-t),W-20,W-20-s.term,-c*.735,14),(-1,0,0,-1,W,0))
        put3=U(mv(D(lo,li),x),mv(D(uo,ui),x),box(W*.30,m-t*.5,x+2,m+t*.5),h1,h2); three=put3
        F=W*1.07; yb=c*.165; four=U(box(F-w*1.72,0,F-w*.72,c),box(0,yb,F,yb+t),P((0,yb+t*.9),(0,yb+t),(F-w*1.98,c),(F-w*1.5,c),(F-w*1.5,c*.77),(F-w*1.72,c*.77),(w*1.14,yb+t*.9)))
        yt=c*.645; x=W*.47; lo,li=s.lobe(W-x,y0,yt,w,t,full=True); sx=W*.085
        arm=P((x+1,yt),[(x-60,yt),(sx+w*1.18,yt-20),(sx+w*.90,yt-52)],(sx+w*.1,yt-t-34),(sx+w*.88,yt-t-46),[(sx+w*1.2,yt-t-14),(x-46,yt-t),(x+1,yt-t)])
        five=U(mv(D(lo,li),x),arm,mir(s.hook(W-x-1,y0,y0+t,W-2,W-2-s.term,c*.262,14),W),P((sx+20,c),(W*.94,c),(W*.94,c-t),(sx+20+w*.86,c-t),(sx+w*.90,yt-52),(sx+w*.86,yt-t-46),(sx-6,yt-t-26)))
        sev=U(box(0,c-t,W*.97,c),P((W*.97,c-t*.9),(W*.97,c-t),(w*1.72-10,0),(w*.64-10,0),(W*.97-w*1.16,c-t),(W*.97-w*1.16,c-t*.9)))
        for ch,p in (('3',three),('4',four),('5',five),('7',sev)): s.g[ch]=(p,0)
        # 4 and 7 are wider than they look; every figure is set in the middle of one width, then given a closer one of its own
        for ch in '0123456789':
            p=s.g[ch][0]; b=p.bounds; off={'1':-14,'4':-6,'7':4}.get(ch,0); lim=s.fw
            s.g[ch+'.tnum']=(mv(p,(lim-(b[2]-b[0]))/2-b[0]+off),lim); l,r={'1':(42,64),'4':(24,30),'7':(30,18)}.get(ch,(36,36)); s.g[ch]=(mv(p,l-b[0]),b[2]-b[0]+l+r)
    def signs(s):
        w,t,xh,c,ov,k=s.w,s.t,s.xh,s.cap,s.ov,s.k; d=w*1.2; r=w*.60; put=s.put; u=w-140; W=s.f0; th=t*.86; M=c*.47
        dot=lambda x=0,y=0:mv(s.g['.'][0],x-s.g['.'][0].bounds[0],y); com=mv(s.g[','][0],-s.g[','][0].bounds[0]); dw=s.g['.'][0].bounds[2]-s.g['.'][0].bounds[0]
        put(':',U(dot(),dot(0,xh-d)),44,44); put(';',U(com,dot(com.bounds[2]-dw,xh-d)),40,44); put('…',U(dot(),dot(dw+70),dot(2*dw+140)),40,40); put('·',dot(0,M-r),44,44); put('•',ell(0,M-w*.95,w*1.9,M+w*.95,k),44,44)
        ex=P((0,c),(w*1.06,c),(w*.86,c*.285),(w*.20,c*.285)); exc=U(ex,dot(w*.53-dw/2)); put('!',exc,54,54); put('¡',xf(exc,(1,0,0,-1,0,xh)),54,54)
        qo=s.f0*.92; uo,ui=s.lobe(qo*.54,c*.37,c+ov,w*.98,t); x=qo*.46; hq=xf(s.hook(qo*.54-1,-(c+ov),-(c+ov-t),qo-4,qo-4-s.term,-c*.715,14),(-1,0,0,-1,qo,0)); stem=P((x-w*.47,c*.285),(x+w*.47,c*.285),(x+w*.47,c*.37+t),(x-w*.47,c*.37+t))
        q=U(mv(D(uo,ui),x),hq,box(x-w*.47,c*.37,x+2,c*.37+t),stem,dot(x-dw/2)); put('?',q,24,26); put('¿',xf(q,(-1,0,0,-1,0,xh)),26,24)
        ql=mv(com,0,c-d+ov*.6+4); qr=ql; lq=xf(com,(-1,0,0,-1,0,0)); lq=mv(lq,-lq.bounds[0],c+6-lq.bounds[3]+ (0)); g=dw*1.28
        put('’',qr,30,30); put('‘',lq,30,30); put('”',U(qr,mv(qr,g)),30,30); put('“',U(lq,mv(lq,g)),30,30); put('‚',com,40,40); put('„',U(com,mv(com,g)),40,40)
        sq=P((0,c+6),(w*.86,c+6),(w*.70,c*.62),(w*.16,c*.62)); put("'",sq,34,34); put('"',U(sq,mv(sq,w*1.22)),34,34)
        hy=lambda L,y=xh*.50:box(0,y-t*.47,L,y+t*.47); put('-',hy(270+u*.5),38,38); s.g['\u00ad']=s.g['-']; put('–',hy(500),30,30); put('—',hy(860),20,20); put('_',box(0,-150,520,-150+th),0,0)
        mw=W*.90; a=box(0,M-th/2,mw,M+th/2); f=lambda p:(mv(p,(s.fw-(p.bounds[2]-p.bounds[0]))/2-p.bounds[0]),s.fw)
        vb=box(mw/2-th/2,M-mw/2,mw/2+th/2,M+mw/2); s.g['−']=f(a); s.g['+']=f(U(a,vb)); s.g['=']=f(U(mv(a,0,w*.66),mv(a,0,-w*.66))); hd=dw*.84; sd=ell(mw/2-hd/2,0,mw/2+hd/2,hd,k); s.g['÷']=f(U(a,mv(sd,0,M+mw*.27),mv(sd,0,M-mw*.27-hd)))
        r45=math.sqrt(.5); cr=U(a,vb); cr=xf(mv(cr,-mw/2,-M),(r45*1.06,r45*1.06,-r45*1.06,r45*1.06,mw/2,M)); s.g['×']=f(cr)
        gt=P((0,M+mw*.44),(0,M+mw*.44-th*1.12),(mw*.64,M),(0,M-mw*.44+th*1.12),(0,M-mw*.44),(mw*.96,M-th*.62),(mw*.96,M+th*.62)); s.g['>']=f(gt); s.g['<']=f(xf(gt,(-1,0,0,1,0,0)))
        ch=lambda z:P((0,z),(w*.95,z),(w*.95+z*.52,0),(w*.95,-z),(0,-z),(z*.52,0)); a1=mv(ch(xh*.34),0,xh*.47); g1=w*.95+28; put('›',a1,30,26); put('»',U(a1,mv(a1,g1+30)),30,26); b1=xf(a1,(-1,0,0,1,0,0)); put('‹',b1,26,30); put('«',U(b1,mv(b1,g1+30)),26,30)
        sl=P((0,-90),(w*.88,-90),(380+w*.88,c+60),(380,c+60)); put('/',sl,10,10); put('\\',xf(sl,(-1,0,0,1,0,0)),10,10); put('|',box(0,-180,w*.74,c+90),60,60)
        B0,B1=-150,c+60; my=(B0+B1)/2; pr=P((w*1.55,B1),[(w*.55,B1-210),(0,my+200),(0,my)],[(0,my-200),(w*.55,B0+210),(w*1.55,B0)],(w*2.5,B0),[(w*1.5,B0+210),(w*.96,my-190),(w*.96,my)],[(w*.96,my+190),(w*1.5,B1-210),(w*2.5,B1)]); put('(',pr,40,4); put(')',xf(pr,(-1,0,0,1,0,0)),4,40)
        br=U(box(0,B0,w*.94,B1),box(0,B1-th,w*1.95,B1),box(0,B0,w*1.95,B0+th)); put('[',br,54,20); put(']',xf(br,(-1,0,0,1,0,0)),20,54)
        my=(B0+B1)/2; cb=stroke((w*2.5,B1-th/2),[(w*2.1,B1-th/2),[(w*1.5,B1-th/2),(w*1.4,B1-80),(w*1.4,B1-170)],(w*1.4,my+130),[(w*1.4,my+50),(w*1.0,my),(w*.5,my)]],[th,th,w*.84,w*.84,th*.9]); cb=U(cb,xf(cb,(1,0,0,-1,0,2*my)),box(w*.28,my-th*.45,w*.62,my+th*.45)); put('{',cb,20,14); put('}',xf(cb,(-1,0,0,1,0,0)),14,20)
        # percent, number, star, at, ampersand
        rg=lambda x,y,z=W*.60,h=c*.52:mv(D(ell(0,0,z,h,k),ell(w*.72,t*.70,z-w*.72,h-t*.70,k)),x,y); pw=W*1.66; put('%',U(rg(0,c-c*.52+ov),rg(pw-W*.60,-ov),P((pw*.26,0),(pw*.26+w*.84,0),(pw*.74,c),(pw*.74-w*.84,c))),26,26)
        hb=w*.70; hw=W*1.12; sh=lambda x:P((x,0),(x+hb,0),(x+hb+95,c),(x+95,c)); put('#',U(sh(hw*.14),sh(hw*.52),box(22,c*.60,hw,c*.60+th*.92),box(0,c*.245,hw-22,c*.245+th*.92)),16,16)
        bar=box(-w*.34,0,w*.34,c*.27); star=U(*[xf(bar,(math.cos(z),math.sin(z),-math.sin(z),math.cos(z),0,0)) for z in (math.radians(72*i) for i in range(5))]); put('*',mv(star,0,c*.74),16,16)
        for ch,p in (('^',P((0,c*.50),(mw*.5-w*.46,c),(mw*.5+w*.46,c),(mw,c*.50),(mw-w*.95,c*.50),(mw*.5,c*.80),(w*.95,c*.50))),): put(ch,p,24,24)
        ti=stroke((0,M-26),[[(30,M+62),(90,M+72),(mw*.33,M+44)],[(mw*.45,M+20),(mw*.55,M-20),(mw*.67,M-44)],[(mw-90,M-72),(mw-30,M-62),(mw,M+26)]],[th,th,th,th]); put('~',ti,30,30)
        put('`',P((0,c+6),(w*1.15,c+6),(w*1.75,c-130),(w*.95,c-130)),40,40); put('°',mv(D(ell(0,0,w*2.15,w*2.15,k),ell(w*.62,w*.60,w*1.53,w*1.55,k)),0,c+ov-w*2.15),28,28)
        put('&',s.amp(),28,8); put('@',s.at_(),34,34)
        def circ(p,z): z2=c*1.02; b=p.bounds; q=xf(p,(z,0,0,z,0,0)); b=q.bounds; return U(D(ell(0,-ov,z2+2*ov,c+ov,k),ell(t*.62,-ov+t*.62,z2+2*ov-t*.62,c+ov-t*.62,k)),mv(q,(z2+2*ov-b[0]-b[2])/2,(c-b[1]-b[3])/2))
        put('©',circ(s.g['C'][0],.50),26,26); put('®',circ(s.g['R'][0],.50),26,26)
        z=.50; T_=xf(s.g['T'][0],(z,0,0,z,0,c*.5)); M_=xf(s.g['M'][0],(z,0,0,z,0,c*.5)); put('™',U(T_,mv(M_,T_.bounds[2]-M_.bounds[0]+26)),24,24)
        for ch,dg in (('→',0),('↑',90),('←',180),('↓',270)):
            L=640; ar=U(box(-L/2,-th/2,L/2-th*.9,th/2),P((L/2,-th*.0),(L/2-L*.42,L*.42),(L/2-L*.42-th*1.42,L*.42),(L/2-th*1.42,0),(L/2-L*.42-th*1.42,-L*.42),(L/2-L*.42,-L*.42))); z=math.radians(dg); put(ch,mv(xf(ar,(round(math.cos(z)),round(math.sin(z)),-round(math.sin(z)),round(math.cos(z)),0,0)),0,M),40,40)
        # money
        e0=W*1.06; f2=s.arcs(e0,-ov,c+ov,w,t,w*.88,c*.235,e0*.965,14); E=U(f2,xf(f2,(1,0,0,-1,0,c)),box(-60,c*.575-th*.42,e0*.66,c*.575+th*.42),box(-60,c*.395-th*.42,e0*.62,c*.395+th*.42)); s.g['€']=f(xf(E,(.94,0,0,1,0,0)))
        y=s.g['Y'][0]; y=xf(y,(.88,0,0,1,0,0)); b=y.bounds; cx=(b[0]+b[2])/2; s.g['¥']=f(U(y,box(cx-210,c*.315-th*.42,cx+210,c*.315+th*.42),box(cx-210,c*.12-th*.42,cx+210,c*.12+th*.42)))
        cc=s.g['c'][0]; b=cc.bounds; cx=(b[0]+b[2])/2+14; s.g['¢']=f(U(cc,box(cx-w*.31,xh-20,cx+w*.31,xh+90),box(cx-w*.31,-90,cx+w*.31,20)))
        x=W*.20; top=c+ov; ps=U(P((x,30),(x+w,30),(x+w,c*.66),[(x+w,c*.66+(top-t-c*.66)*k),(x+w+(W*.60-x-w)*(1-k),top-t),(W*.62,top-t)],(W*.62,top),[(x+(W*.62-x)*(1-k),top),(x,c*.66+(top-c*.66)*k),(x,c*.66)]),xf(s.hook(W*.62-1,-top,-(top-t),W-0,W-s.term,-c*.72,14),(1,0,0,-1,0,0)),box(0,0,W*.96,t),box(0,c*.40-th*.44,W*.78,c*.40+th*.44)); 
        ps=U(D(ps,box(W*.38,top-t-400,W*.62,top-t-400.1)) if 0 else ps); s.g['£']=f(ps)
    def amp(s):
        w,t,c,ov,k=s.w,s.t,s.cap,s.ov,s.k; W=690+(w-140); 
        # two bowls, one over the other, and a leg that crosses them
        bo=s.ring(0,W*.74,-ov,c*.60,w,t); to=s.ring(W*.105,W*.105+W*.53,c*.60-t*.95,c+ov,w*.92,t*.94)
        lower=D(bo,P((W*.37,c*.60+5),(W*.9,c*.60+5),(W*.9,c*.30),(W*.56,c*.30),(W*.37,c*.44)))
        leg=P((W*.215,c*.47),(W*.215+w*.55,c*.575),(W,0),(W-w*1.34,0))
        arm=P((W*.74-w*1.0,c*.27),(W*.74,c*.27),[(W*.76,c*.33),(W*.79,c*.40),(W*.80,c*.44)],(W*.80-w*.98,c*.44),[(W*.80-w*1.0,c*.38),(W*.74-w*1.0,c*.33),(W*.74-w*1.0,c*.27)])
        return U(lower,to,leg,arm)
    def at_(s):
        w,t,c,k=s.w,s.t,s.cap,s.k; Z=900+(w-140); y0=-150; y1=Z*.95+y0; h=w*.60; v=t*.62; cy=(y0+y1)/2; cx=Z/2
        out_=D(ell(0,y0,Z,y1,k),ell(h,y0+v,Z-h,y1-v,k)); out_=D(out_,P((cx+Z*.08,y0-9),(Z+9,y0-9),(Z+9,cy-Z*.10),(Z*.74,cy-Z*.10),(cx+Z*.08,cy-Z*.36)))
        a0=Z*.235; a1=Z*.70; r=D(ell(a0,cy-Z*.235,a1,cy+Z*.235,k),ell(a0+w*.78,cy-Z*.235+t*.74,a1-w*.62,cy+Z*.235-t*.74,k)); x=a1-w*.66
        tail=P((x,cy+Z*.225),(x+w*.74,cy+Z*.225),(x+w*.74,cy-Z*.10),[(x+w*.74,cy-Z*.155),(x+w*.90,cy-Z*.165),(x+w*1.05,cy-Z*.165)],[(Z-h-60,cy-Z*.165),(Z-h,cy-Z*.10),(Z-h,cy)],(Z,cy),[(Z,cy-Z*.17),(Z-90,cy-Z*.165-v*1.05),(x+w*1.1,cy-Z*.165-v*1.05)],[(x+w*.4,cy-Z*.165-v*1.05),(x,cy-Z*.19),(x,cy-Z*.09)])
        return U(out_,r,tail)
    def letters(s):
        w,t,xh,c,ov,k=s.w,s.t,s.xh,s.cap,s.ov,s.k; W=s.capw; put=s.put; g=lambda ch:mv(s.g[ch][0],-s.g[ch][0].bounds[0]); wd=lambda p:p.bounds[2]-p.bounds[0]; th=s.bar*.86
        put('ı',s.stem(0,0,xh),s.sb,s.sb); hooked=s.g['j'][0]; put('ȷ',I(hooked,box(-900,-900,900,xh)),0,s.sb)
        a,e,o=g('a'),g('e'),g('o'); ae=mv(e,wd(a)-w*1.0); put('æ',U(D(a,box(wd(a)-w*.45,-50,2000,xh*.10)) if 0 else a,ae),s.rb-4,s.rb-4); put('œ',U(o,mv(e,wd(o)-w*.98)),s.rb,s.rb-4)
        E,A_,O_=g('E'),g('A'),g('O'); x=wd(A_)*.5; lim=x+W*.95
        put('Œ',U(D(O_,box(wd(O_)*.56+W,-60,2000,c+60)),mv(E,wd(O_)*.56)),s.rb+4,30)
        q=W*1.0; AEw=900; put('Æ',U(P((0,0),(W*1.16,0),(W*1.16+(430-W*.3)*.70,c*.70),(430+W*.5,c),(330+W*.0,c)),box(430,0,430+W,c),box(W*1.3,c*.19,460,c*.19+t*.92),mv(E,430)),12,30)
        def cut(p,h,f=1): b=p.bounds; z=w*.36; cx=(b[0]+b[2])/2; n=(h*.60); return U(p,P((b[0]-14*f,-ov-34),(b[0]-14*f+z*2,-ov-34),(b[2]+14*f,h+ov+34),(b[2]+14*f-z*2,h+ov+34)))
        put('ø',cut(o,xh),s.rb-12,s.rb-12); put('Ø',cut(O_,c),s.rb-8,s.rb-8)
        d=g('d'); put('đ',U(d,box(wd(d)-w*2.05,s.asc*.80-th/2,wd(d)+w*.42,s.asc*.80+th/2)),s.rb,26); Dd=U(g('D'),box(-w*.55,c*.5-th/2,W*1.9,c*.5+th/2)); put('Đ',Dd,18,s.rb+2); s.g['Ð']=s.g['Đ']
        h=g('h'); put('ħ',U(h,box(-w*.45,s.asc*.80-th/2,w*1.95,s.asc*.80+th/2)),28,s.sb-6)
        sl=lambda x,y:P((x-w*.62,y-t*.95),(x-w*.62,y-t*.05),(x+w*1.62,y+t*.95),(x+w*1.62,y+t*.05)); put('ł',U(g('l'),sl(0,s.asc*.49)),14,14); put('Ł',U(g('L'),mv(sl(0,c*.49),W*.1)),16,20)
        b=g('b'); put('þ',U(b,box(0,s.desc,w,40)),s.sb,s.rb); Lp,lp=s.lobe(498+(w-140)*.8,c*.18,c*.78,W,t); put('Þ',U(box(0,0,W,c),I(D(Lp,I(lp,box(W,-9,2000,c+9))),box(W*.5,-9,2000,c+9))),s.sb+8,s.rb-8)
        # eth: an o with a curved, crossed ascender
        W0=wd(o); eth=U(o,P((W0,xh*.5),[(W0,xh*1.02),(W0*.74,s.asc-40),(W0*.30,s.asc)],(W0*.16,s.asc-t*.80),[(W0*.50,s.asc-t*1.2),(W0-w*1.05,xh*1.02),(W0-w,xh*.5)]),P((W0*.24,xh+t*.50),(W0*.24,xh+t*1.02),(W0*.96,s.asc-t*.10),(W0*.96,s.asc-t*.62))); put('ð',eth,s.rb,s.rb)
        # sharp s
        R=w+s.nw*1.02; a1=s.asc+ov; l1,l0=s.lobe(R-w*1.35,-ov,xh*.63,w,t); x0=w*1.35; neck=P((0,0),(w,0),(w,s.asc*.70),[(w,a1-t-60*(1-k)),(w+50,a1-t),(w+118,a1-t)],[(w+190,a1-t),(w+205,a1-t-50),(w+205,a1-t-88)],[(w+205,xh*.86),(w+170,xh*.66),(w+40+w*.35,xh*.63)],(w+40+w*.35,xh*.63-t*.5),(w+150+w*.95,xh*.63-t*.5),[(w+190+w*.95,xh*.74),(w+205+w*.96,xh*.90),(w+205+w*.96,a1-t-90)],[(w+205+w*.96,a1-70),(w+240,a1),(w+118,a1)],[(60,a1),(0,a1-90),(0,s.asc*.70)])
        put('ß',U(neck,mv(D(l1,l0,box(-50,-60,w*.30,t-ov+20)),x0+6),box(x0+6+w*.29,-ov,x0+6+w*.5,t-ov)),s.sb,s.rb-4)
    def accents(s):
        w,t,xh,c,k=s.w,s.t,s.xh,s.cap,s.k; h=128; a=w*.60
        mk={'grave':P((-a*1.55,h),(-a*.05,h),(a*1.05,0),(-a*.10,0)),'dieresis':U(*[s.tile(x,6,w*.86) for x in (-w*.66,w*.66)]),'dotaccent':s.tile(0,4,w*.98),'macron':box(-w*1.25,22,w*1.25,22+t*.74)}
        mk['acute']=xf(mk['grave'],(-1,0,0,1,0,0)); mk['circumflex']=P((-w*1.28,0),(-w*.48,h),(w*.48,h),(w*1.28,0),(w*.46,0),(0,h*.56),(-w*.46,0)); mk['caron']=xf(mk['circumflex'],(1,0,0,-1,0,h)); mk['hungarumlaut']=U(mv(mk['acute'],-w*.55),mv(mk['acute'],w*.62))
        mk['ring']=mv(D(ell(-w*.88,0,w*.88,w*1.66,k),ell(-w*.34,w*.50,w*.34,w*1.16,k)),0,-14); mk['breve']=P((-w*1.16,h+4),(-w*.42,h+4),[(-w*.40,h*.62),(-w*.25,h*.56),(0,h*.56)],[(w*.25,h*.56),(w*.40,h*.62),(w*.42,h+4)],(w*1.16,h+4),[(w*1.12,h*.22),(w*.62,-10),(0,-10)],[(-w*.62,-10),(-w*1.12,h*.22),(-w*1.16,h+4)])
        mk['tilde']=stroke((-w*1.20,14),[[(-w*1.14,h*.80),(-w*.75,h*.98),(-w*.34,h*.72)],[(-w*.1,h*.60),(w*.1,h*.40),(w*.34,h*.28)],[(w*.75,h*.02),(w*1.14,h*.20),(w*1.20,h-14)]],[t*.70,t*.76,t*.76,t*.70],cut0=0,cut1=0)
        ced=stroke((0,20),[(0,-46),[(w*.55,-52),(w*.72,-92),(w*.52,-136)],[(w*.34,-172),(-w*.10,-186),(-w*.62,-160)]],[w*.50,w*.50,w*.56,t*.62]); og=stroke((0,20),[[(-w*.55,-30),(-w*.72,-90),(-w*.42,-134)],[(-w*.22,-162),(w*.10,-164),(w*.42,-146)]],[w*.50,w*.60,t*.58]); cm=mv(xf(s.g[','][0],(.84,0,0,.84,0,0)),0); cb=cm.bounds; cbelow=mv(cm,-(cb[0]+cb[2])/2,-90-cb[3])
        names={'À':'Agrave','x':0}
        import unicodedata as ud
        M={0x300:'grave',0x301:'acute',0x302:'circumflex',0x303:'tilde',0x308:'dieresis',0x30a:'ring',0x30c:'caron',0x304:'macron',0x306:'breve',0x307:'dotaccent',0x30b:'hungarumlaut'}
        for cp in [*range(0xc0,0x180),0x218,0x219,0x21a,0x21b,0x1e9e]:
            ch=chr(cp); d=ud.decomposition(ch).split()
            if ch in s.g or len(d)!=2 or d[0][0]=='<': continue
            b,m=chr(int(d[0],16)),int(d[1],16)
            if b not in s.g: continue
            low=b.islower(); base=b
            if m==0x307 and b=='i': continue
            if m in M and b in 'ij': base={'i':'ı','j':'ȷ'}[b]
            p,adv=s.g[base]; bb=p.bounds; cx=(bb[0]+bb[2])/2
            if b=='j': cx=bb[2]-w/2
            if b in 'dtlL' and m==0x30c:   # a caron beside a tall letter is a comma
                q=xf(s.g['’'][0],(.84,0,0,.84,0,0)); qb=q.bounds; x=bb[2]+14; top=s.asc if b!='L' else c
                if b=='t': top=s.asc
                if b=='L': x=w*1.9
                q=mv(q,x-qb[0],top-qb[3]); s.g[ch]=(U(p,q),max(adv,q.bounds[2]+14)); continue
            if m in M:
                top=(s.asc if b in 'hlbdkf' else xh) if low else c; top+=44 if low else 38
                if b in 'E': cx+=0
                if b in 'hk': cx=w*.5+s.sb
                if b in 'l': cx=bb[0]+w*.5
                z=mk[M[m]]; zb=z.bounds; shift={'grave':-w*.10,'acute':w*.10,'hungarumlaut':0}.get(M[m],0); q=mv(z,cx+shift,top)
                if b in 'iIl' :   # narrow letters: give wide accents room on both sides
                    qb=q.bounds; l=max(0,24-qb[0]); r=max(0,qb[2]+24-adv); s.g[ch]=(mv(U(p,q),l),adv+l+r); continue
                s.g[ch]=(U(p,q),adv); continue
            if m==0x327 and b in 'cCsStT': s.g[ch]=(U(p,mv(ced,cx,0)),adv)
            elif m==0x327 and b=='g': 
                q=xf(cbelow,(-1,0,0,-1,0,0)); q=mv(q,0,xh+44-q.bounds[1]); s.g[ch]=(U(p,mv(q,cx)),adv)
            elif m in (0x327,0x326): s.g[ch]=(U(p,mv(cbelow,cx,0)),adv)
            elif m==0x328: s.g[ch]=(U(p,mv(og,bb[2]-w*.55 if b not in 'iIuUeE' else (bb[2]-w*.5 if b in 'iI' else cx+w*.6),0)),adv)
        s.g['ẞ']=s.g['ß']; del s.g['ẞ']
        s.marks=mk
