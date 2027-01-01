"""The headline typeface, drawn for jwallet: public/fonts/jwallet-display.woff2 (the site and our emails) and wordmark.svg. The
few letters of the offline page's headline go into that page itself (offline), because nothing can be fetched from there. Papers
take the bold: invoices as a font (lib/invoices/fonts), and a statement, which is made on the customer's own device, as shapes
(shapes, lib/letters.ts).

    pip install fonttools brotli skia-pathops numpy && python3 build.py

No other font is in it: every outline is worked out from numbers in letters.py and alphabet.py. This file draws the face at
three weights, checks that the drawings match node for node, measures the kerning, and writes one variable font (600 to 800).
EM sets how large the letters look at a given font size: at 1140 a headline is as wide as the same words in Hanken Grotesk
semibold with -0.03em tracking, so either face fits wherever the other does. Look at every glyph after a change: booleans can go
wrong without an error."""
import sys,math
from alphabet import *
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPointPen, TTGlyphPen
from fontTools.cu2qu import curves_to_quadratic
from fontTools.feaLib.builder import addOpenTypeFeaturesFromString
from fontTools.designspaceLib import DesignSpaceDocument, AxisDescriptor, SourceDescriptor, InstanceDescriptor
from fontTools import varLib, agl
NAME='Jwallet Display'; WTS=(600,700,800)
def contours(p,eps):
    out=[];cur=None
    for v,a in p:
        if v==PathVerb.MOVE: start=pos=a[0]; cur=[]
        elif v==PathVerb.LINE: cur.append([pos,a[0]]); pos=a[0]
        elif v==PathVerb.QUAD: q=a; cur.append([pos,tuple(pos[i]+2/3*(q[0][i]-pos[i]) for i in (0,1)),tuple(q[1][i]+2/3*(q[0][i]-q[1][i]) for i in (0,1)),q[1]]); pos=q[1]
        elif v==PathVerb.CUBIC: cur.append([pos,*a]); pos=a[2]
        elif v==PathVerb.CLOSE:
            if math.dist(pos,start)>1e-3: cur.append([pos,start])
            out.append(cur)
    res=[]
    for c in out:
        ch=True
        while ch and len(c)>2:
            ch=False
            for i,s in enumerate(c):                    # specks the booleans leave behind
                if math.dist(s[0],s[-1])<eps and (len(s)==2 or math.dist(s[0],s[1])+math.dist(s[1],s[2])<eps*3):
                    n=c[(i+1)%len(c)]; d=(s[0][0]-n[0][0],s[0][1]-n[0][1]); n[0]=s[0]
                    if len(n)==4: n[1]=(n[1][0]+d[0],n[1][1]+d[1])
                    c.pop(i); ch=True; break
                n=c[(i+1)%len(c)]
                if len(s)==len(n)==2:                   # two halves of one straight line
                    a,b,d=s[0],s[1],n[1]; cr=(b[0]-a[0])*(d[1]-a[1])-(b[1]-a[1])*(d[0]-a[0]); dot=(b[0]-a[0])*(d[0]-b[0])+(b[1]-a[1])*(d[1]-b[1])
                    if dot>0 and abs(cr)/max(math.dist(a,d),1)<.35: s[1]=d; c.remove(n); ch=True; break
        ar=sum(s[0][0]*s[-1][1]-s[-1][0]*s[0][1] for s in c)/2
        if abs(ar)>40: res.append(c)
    return res
def area(c): return sum(s[0][0]*s[-1][1]-s[-1][0]*s[0][1] for s in c)/2
def cen(c): n=len(c); return (sum(s[0][0] for s in c)/n,sum(s[0][1] for s in c)/n)
def match(ref,c):
    """c's contours and starting points put in the order of ref; None if the drawings differ"""
    if len(ref)!=len(c): return None
    left=list(c);out=[]
    for r in ref:
        cand=[x for x in left if len(x)==len(r) and area(x)*area(r)>0]
        if not cand: return None
        best=None
        for x in cand:
            for k in range(len(x)):
                y=x[k:]+x[:k]
                if [len(s) for s in y]!=[len(s) for s in r]: continue
                e=sum(math.dist(a[0],b[0])**2 for a,b in zip(y,r))
                if best is None or e<best[0]: best=(e,y,x)
        if not best: return None
        out.append(best[1]); left.remove(best[2])
    return out
def quads(sets):
    """the same contour at each weight -> TrueType points with matching counts"""
    pts=[[] for _ in sets]
    for segs in zip(*sets):
        if len(segs[0])==2:
            for p,s in zip(pts,segs): p.append((s[0],True))
        else:
            for p,q in zip(pts,curves_to_quadratic(segs,[.9]*len(segs))):
                p.append((q[0],True)); p.extend((z,False) for z in q[1:-1])
    return pts
def gname(ch):
    if len(ch)>1: return gname(ch[0])+ch[1:]
    return agl.UV2AGL.get(ord(ch),'uni%04X'%ord(ch))
# --- kerning, measured: how much white stands between two outlines, held against n beside n and o beside o
def profile(p,N=26,y0=-200,y1=790):
    st=(y1-y0)/N; L=[None]*N;R=[None]*N
    for c in contours(p,.5):
        for s in c:
            a=np.array(s,float); q=_b(a) if len(s)==4 else a[0]+(a[1]-a[0])*np.linspace(0,1,40)[:,None]
            for x,y in q:
                i=int((y-y0)/st)
                if 0<=i<N:
                    L[i]=x if L[i] is None else min(L[i],x); R[i]=x if R[i] is None else max(R[i],x)
    return L,R
def _b(c): t=np.linspace(0,1,40); u=1-t; return (u**3)[:,None]*c[0]+(3*u*u*t)[:,None]*c[1]+(3*u*t*t)[:,None]*c[2]+(t**3)[:,None]*c[3]
def kerns(F,groups):
    pr={k:profile(F.g[k][0]) for k in groups}; cap=170
    def gap(a,b):
        R=pr[a][1];L=pr[b][0];adv=F.g[a][1]; r=[adv-x if x is not None else None for x in R]
        # rows where either has nothing count as open, within the band both letters share
        ys=[i for i in range(len(L)) if (r[i] is not None or L[i] is not None)]; lo=max(min(i for i in ys if z[i] is not None) for z in (r,L)); hi=min(max(i for i in ys if z[i] is not None) for z in (r,L))
        rows=range(lo,hi+1) if hi>=lo else []
        v=[min((r[i] if r[i] is not None else cap),cap)+min((L[i] if L[i] is not None else cap),cap) for i in rows]
        m=[r[i]+L[i] for i in range(len(L)) if r[i] is not None and L[i] is not None]
        near=[x+y for i,x in enumerate(r) if x is not None for j in (i,) if 0<=j<len(L) and L[j] is not None for y in [L[j]]]
        return (sum(v)/len(v) if v else 200),(min(near) if near else 200)
    base=(gap('n','n')[0]+gap('o','o')[0])/2+14; out={}
    for a in groups:
        for b in groups:
            g,mn=gap(a,b); k=0
            if g>base: k=-(g-base)*.72
            k=max(k,-112); caps=a.isupper() and b.isupper(); k=max(k,(84 if caps else 60)-mn)                # never closer than this at the nearest point
            if a in ',.' or b in ',.': k=max(k,-80)
            if a.isdigit() and b.isdigit(): k=max(min(k,0),-14)
            if k>0 and mn>34 and not caps: k=0
            k=round(k/2)*2
            if abs(k)>=8: out[a,b]=k
    return out
CACHE={};far=[]
def near(w):
    if w not in CACHE: CACHE[w]=Full(w); CACHE[w].build()
    return CACHE[w]
def main(out,em=1000):
    UP,DN=round(em*1090/1170),round(em*320/1170)   # the same line box as the face it replaces, so no page moves
    import unicodedata as ud
    Fs=[Full(w) for w in WTS]; [f.build() for f in Fs]; keys=list(Fs[1].g); data={};bad=[]
    for ch in keys:
        sets=None
        for eps in (1.5,2.5,4,6):
            cs=[contours(f.g[ch][0],eps) for f in Fs]; a=match(cs[1],cs[0]); b=match(cs[1],cs[2])
            if a and b: sets=(a,cs[1],b); break
        if not sets:   # a corner appears or vanishes between two weights: go as far as the drawing stays the same, then carry on in a straight line
            for eps in (2.5,1.5,4,6):
                mid=contours(Fs[1].g[ch][0],eps); ends=[]
                for side in (-1,1):
                    for d in (100,90,80,65,50,35,20,10):
                        m=match(mid,contours(near(700+side*d).g[ch][0],eps))
                        if m: ends.append([[[tuple(q[i]+(p[i]-q[i])*100/d for i in (0,1)) for p,q in zip(x,y)] for x,y in zip(c,r)] for c,r in zip(m,mid)]); far.append((ch,side*d)); break
                if len(ends)==2: sets=(ends[0],mid,ends[1]); break
        if not sets: bad.append(ch); cs=[contours(f.g[ch][0],3) for f in Fs]; print('differs',ch,[[len(c) for c in x] for x in cs]); continue
        data[ch]=[quads(t) for t in zip(*sets)]
    if bad: raise SystemExit('fix '+' '.join(bad))
    print('carried on:',' '.join(f'{c}{d:+}' for c,d in far if abs(d)<100)); small={}
    for ch in keys:                                     # accented letters kern like their base
        if len(ch)>1: continue
        d=ud.normalize('NFD',ch)[0]; small.setdefault(d if d in Fs[1].g else ch,[]).append(ch)
    small['i']=[c for c in small['i']]; grp=[b for b in small if b not in '|_\u00ad©®™°%#@&*^~`<>=+×÷→↑←↓{}[]\\•·…' and b in Fs[1].g]
    K=kerns(Fs[1],grp); import pathlib; (pathlib.Path(__file__).resolve().parent/'wordmark.svg').write_text(wordmark(Fs[1],K)); print(len(keys),'glyphs',len(K),'kerns'); nm=gname
    order=['.notdef','space','uni00A0']+[nm(c) for c in keys]
    fea='languagesystem DFLT dflt;\nlanguagesystem latn dflt;\n'
    fea+='feature tnum {\n'+''.join(f'  sub {nm(d)} by {nm(d)}.tnum;\n' for d in '0123456789')+'} tnum;\n'
    used={x for p in K for x in p}
    for b in used: fea+=f'@k{ord(b)} = [{" ".join(nm(c) for c in small[b])}];\n'
    fea+='feature kern {\n'+''.join(f'  pos @k{ord(a)} @k{ord(b)} {v};\n' for (a,b),v in K.items())+'} kern;\n'
    ds=DesignSpaceDocument(); ax=AxisDescriptor(); ax.tag,ax.name,ax.minimum,ax.default,ax.maximum='wght','Weight',600,700,800; ds.addAxis(ax)
    for i,F in enumerate(Fs):
        fb=FontBuilder(1000,isTTF=True); fb.setupGlyphOrder(order); cm={ord(c):nm(c) for c in keys if len(c)==1}; cm.update({32:'space',0xa0:'uni00A0',0x2010:nm('-'),0x2011:nm('-'),0x2bc:nm('’')}); fb.setupCharacterMap(cm)
        gl={};mx={}; sp=round(F.w*1.2+48)
        for n in ('space','uni00A0'): gl[n]=TTGlyphPen(None).glyph(); mx[n]=(sp,0)
        pen=TTGlyphPen(None); pen.moveTo((60,0));pen.lineTo((60,705));pen.lineTo((460,705));pen.lineTo((460,0));pen.closePath(); gl['.notdef']=pen.glyph(); mx['.notdef']=(520,60)
        for ch in keys:
            pp=TTGlyphPointPen(None)
            for con in data[ch]:
                pts=con[i]; pts=[pts[0]]+pts[1:][::-1]   # TrueType turns the other way
                pp.beginPath()
                for (x,y),on in pts: pp.addPoint((round(x),round(y)),'qcurve' if on else None)
                pp.endPath()
            g=pp.glyph(); gl[nm(ch)]=g; xs=[z[0] for z in g.coordinates]; adv=F.g[ch][1]+(F.track if not ch.endswith('.tnum') and F.g[ch][1]!=F.fw else F.track); mx[nm(ch)]=(max(0,round(adv)),min(xs) if xs else 0)
        fb.setupGlyf(gl); fb.setupHorizontalMetrics(mx); fb.setupHorizontalHeader(ascent=UP,descent=-DN)
        fb.setupNameTable({'familyName':NAME,'styleName':'Bold','fullName':NAME,'psName':'JwalletDisplay','version':'Version 1.000','uniqueFontIdentifier':'JwalletDisplay-1.000','designer':'Drawn for jwallet','copyright':'Copyright 2027 jwallet.'})
        fb.setupOS2(version=4,sTypoAscender=UP,sTypoDescender=-DN,sTypoLineGap=0,usWinAscent=UP,usWinDescent=DN,sxHeight=530,sCapHeight=705,usWeightClass=WTS[i],fsSelection=1<<7,achVendID='JWAL'); fb.setupPost(keepGlyphNames=False)
        addOpenTypeFeaturesFromString(fb.font,fea)
        s=SourceDescriptor(); s.font=fb.font; s.location={'Weight':WTS[i]}; s.name=str(WTS[i]); ds.addSource(s)
    for w,n in zip(WTS,('SemiBold','Bold','ExtraBold')):
        x=InstanceDescriptor(); x.location={'Weight':w}; x.styleName=n; x.familyName=NAME; ds.addInstance(x)
    vf,_,_=varLib.build(ds)
    for g in vf['glyf'].glyphs.values():
        if getattr(g,'numberOfContours',0)>0: pass
    from fontTools.ttLib.tables._g_a_s_p import table__g_a_s_p
    vf['head'].unitsPerEm=em; vf.flavor='woff2'; vf.save(out); import os; print(os.path.getsize(out),'bytes')
def wordmark(F,K):
    F=Full(700); F.logo=True; F.build(); K={**K,**kerns(F,list('jwaletno'))}   # spaced with its own dot
    """the name, set in the face at 700 and kept as one drawing, 1000 to the em"""
    x=0;o=Path();t='jwallet'
    for i,ch in enumerate(t):
        mv(F.g[ch][0],x).draw(o.getPen(glyphSet=None)); x+=F.g[ch][1]+F.track+K.get((ch,t[i+1:i+2]),0)
    a,_,c,d=o.bounds; o=xf(o,(1,0,0,1,-a,-d)); _,y,w,_=o.bounds
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w:.0f} {-y:.0f}"><path fill="#455d49" d="{svg(o,1)}"/></svg>\n'
def bold(face):
    from fontTools.ttLib import TTFont
    from fontTools.varLib.instancer import instantiateVariableFont
    return instantiateVariableFont(TTFont(face,recalcTimestamp=False),{'wght':700})
def paper(face,out): f=bold(face); f.flavor=None; f.save(out); print(out.name,out.stat().st_size,'bytes')
def shapes(face,out):
    """a statement's own words as a PDF draws shapes: the months, amounts and the logo, in font units with y going up"""
    import calendar,json,re
    from fontTools.pens.basePen import BasePen
    from fontTools.svgLib.path import parse_path
    class Draw(BasePen):
        def __init__(s,gs,up=1,top=0): super().__init__(gs); s.o=[]; s.f=lambda p: '%d %d'%(round(p[0]),round(top+up*p[1]))
        def _moveTo(s,p): s.o.append(s.f(p)+' m')
        def _lineTo(s,p): s.o.append(s.f(p)+' l')
        def _curveToOne(s,a,b,c): s.o.append(' '.join(map(s.f,(a,b,c)))+' c')
        def _closePath(s): s.o.append('h')
    f=bold(face); gs=f.getGlyphSet(); cm=f.getBestCmap(); months=calendar.month_name[1:]
    t=f['GPOS'].table; pairs=[t.LookupList.Lookup[i] for i in next(r.Feature for r in t.FeatureList.FeatureRecord if r.FeatureTag=='kern').LookupListIndex]
    def kern(a,b):
        a,b=cm[ord(a)],cm[ord(b)]
        for look in pairs:
            for st in look.SubTable:
                st=getattr(st,'ExtSubTable',st)
                if a not in st.Coverage.glyphs: continue
                if st.Format==1:
                    for r in st.PairSet[st.Coverage.glyphs.index(a)].PairValueRecord:
                        if r.SecondGlyph==b: return r.Value1.XAdvance
                else:
                    v=st.Class1Record[st.ClassDef1.classDefs.get(a,0)].Class2Record[st.ClassDef2.classDefs.get(b,0)].Value1
                    if v and getattr(v,'XAdvance',0): return v.XAdvance
        return 0
    letters={}
    for ch in sorted(set(''.join(months)+' 0123456789$€£¥.,-−')):
        pen=Draw(gs); gs[cm[ord(ch)]].draw(pen); letters[ch]=[round(gs[cm[ord(ch)]].width),' '.join(pen.o)]
    kerns={m[i:i+2]:k for m in months for i in range(len(m)-1) if (k:=kern(m[i],m[i+1]))}
    mark=(out.parents[1]/'design/type/wordmark.svg').read_text(); w,h=map(int,re.search(r'viewBox="0 0 (\d+) (\d+)"',mark).groups()); pen=Draw(None,-1,h); parse_path(re.search(r' d="([^"]+)"',mark)[1],pen)
    out.write_text('// Made by design/type/build.py: our bold letters and the logo, as a PDF draws shapes (y goes up).\n'
        +f"export const EM = {f['head'].unitsPerEm};\n"+f'export const LOGO = {{ width: {w}, height: {h}, shape: {json.dumps(" ".join(pen.o))} }};\n'
        +'// How far each moves the next one on, and what it looks like.\nexport const LETTERS: Record<string, readonly [number, string]> = {\n'+''.join(f'  {json.dumps(c,ensure_ascii=False)}: [{a}, {json.dumps(o)}],\n' for c,(a,o) in letters.items())+'};\n'
        +'export const KERNS: Record<string, number> = '+json.dumps(kerns).replace('{','{ ').replace('}',' }')+';\n'); print(out.name,out.stat().st_size,'bytes',len(letters),'letters',kerns)
def offline(face,page):
    """the letters of the page's headline at 700, as a font inside the page"""
    import base64,io,re
    from fontTools import subset
    html=page.read_text(); words=re.search(r'<h1>(.*?)</h1>',html)[1]
    f=bold(face); o=subset.Options(layout_features=['kern'],name_IDs=[1],notdef_outline=False,desubroutinize=True)
    s=subset.Subsetter(o); s.populate(text=words); s.subset(f); f.flavor='woff2'; b=io.BytesIO(); f.save(b)
    html,n=re.subn(r'(font-family: "Jwallet Display"; [^}]*?url\(data:font/woff2;base64,)[^)]*',lambda m:m[1]+base64.b64encode(b.getvalue()).decode(),html)
    if n!=1: raise SystemExit('no place for the headline\'s letters in '+str(page))
    page.write_text(html); print(words,len(b.getvalue()),'bytes')
if __name__=='__main__':
    import pathlib; here=pathlib.Path(__file__).resolve().parent; site=here.parents[1]/'public'
    face=sys.argv[1] if len(sys.argv)>1 else str(site/'fonts/jwallet-display.woff2')
    main(face,1140); offline(face,site/'offline.html'); paper(face,site.parent/'lib/invoices/fonts/jwallet-display.ttf'); shapes(face,site.parent/'lib/letters.ts')
