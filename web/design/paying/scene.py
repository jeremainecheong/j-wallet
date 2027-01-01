"""The paying scene. usage: scene.py OUT WIDTH HEIGHT SAMPLES CAM T [layer]"""
import os, bpy, sys, math, numpy as np
from mathutils import Vector, Matrix, Euler
R=math.radians
D=os.environ.get('PAYING_DIR',os.path.dirname(os.path.abspath(__file__)))+'/'
def srgb(h):
    c=[int(h[i:i+2],16)/255 for i in (1,3,5)]
    return tuple((x/12.92 if x<=.04045 else ((x+.055)/1.055)**2.4) for x in c)+(1,)
bpy.ops.wm.read_factory_settings(use_empty=True)
S=bpy.context.scene
def link(o,parent=None):
    S.collection.objects.link(o)
    if parent:o.parent=parent
    return o
def empty(name,parent=None):
    return link(bpy.data.objects.new(name,None),parent)
def mat(name,color,rough=.5,metal=0,coat=0,coat_r=.05,sheen=0,spec=.5):
    m=bpy.data.materials.new(name);m.use_nodes=True
    b=m.node_tree.nodes['Principled BSDF'];i=b.inputs
    i['Base Color'].default_value=srgb(color);i['Roughness'].default_value=rough;i['Metallic'].default_value=metal
    i['Coat Weight'].default_value=coat;i['Coat Roughness'].default_value=coat_r;i['Sheen Weight'].default_value=sheen;i['Specular IOR Level'].default_value=spec
    return m
def imgmat(name,path,rough=.35,emit=0,coat=.3):
    m=mat(name,'#000000',rough,coat=coat);t=m.node_tree;b=t.nodes['Principled BSDF']
    im=t.nodes.new('ShaderNodeTexImage');im.image=bpy.data.images.load(D+path);im.extension='EXTEND';im.interpolation='Cubic';im.name='IMG'
    
    if emit:
        b.inputs['Specular IOR Level'].default_value=0;b.inputs['Coat Weight'].default_value=.02
        t.links.new(im.outputs['Color'],b.inputs['Emission Color']);b.inputs['Emission Strength'].default_value=emit
    else:t.links.new(im.outputs['Color'],b.inputs['Base Color'])
    return m
def rr(w,h,r,n=14):
    pts=[]
    for cx,cy,a0 in((w/2-r,h/2-r,0),(-w/2+r,h/2-r,90),(-w/2+r,-h/2+r,180),(w/2-r,-h/2+r,270)):
        for k in range(n+1):
            a=R(a0+90*k/n);pts.append((cx+r*math.cos(a),cy+r*math.sin(a)))
    return pts
def slab(name,pts,thick,bevel,m,parent=None,res=5,z=0):
    c=bpy.data.curves.new(name,'CURVE');c.dimensions='2D';c.fill_mode='BOTH'
    # the bevel grows outward, so the outline is drawn in by it
    s=c.splines.new('POLY');s.points.add(len(pts)-1);s.use_cyclic_u=True
    for p,(x,y) in zip(s.points,pts):p.co=(x,y,0,1)
    c.offset=-bevel;c.extrude=max(thick/2-bevel,1e-4);c.bevel_depth=bevel;c.bevel_resolution=res
    o=link(bpy.data.objects.new(name,c),parent)
    dg=bpy.context.evaluated_depsgraph_get();me=bpy.data.meshes.new_from_object(o.evaluated_get(dg));bpy.data.objects.remove(o)
    for p in me.polygons:p.use_smooth=abs(p.normal.z)<.999
    co=np.array([v.co[:2] for v in me.vertices]);lo=co.min(0);sp=np.ptp(co,0);uv=me.uv_layers.active or me.uv_layers.new()
    for l in me.loops:uv.data[l.index].uv=(co[l.vertex_index]-lo)/sp
    o=link(bpy.data.objects.new(name,me),parent);me.materials.clear();me.materials.append(m);o.location.z=z
    return o

# ---- leather
def leather(name,c1,c2,scale=95,bump=.32,rough=.42):
    m=mat(name,c1,rough,coat=.18,coat_r=.32,sheen=.12);t=m.node_tree;N=t.nodes;L=t.links;b=N['Principled BSDF']
    tc=N.new('ShaderNodeTexCoord')
    w=N.new('ShaderNodeTexNoise');w.inputs['Scale'].default_value=scale*.5;w.inputs['Detail'].default_value=3
    mixv=N.new('ShaderNodeMix');mixv.data_type='VECTOR';mixv.inputs[0].default_value=.018
    L.new(tc.outputs['Object'],w.inputs['Vector']);L.new(tc.outputs['Object'],mixv.inputs[4]);L.new(w.outputs['Color'],mixv.inputs[5])
    v=N.new('ShaderNodeTexVoronoi');v.feature='SMOOTH_F1';v.inputs['Scale'].default_value=scale;v.inputs['Smoothness'].default_value=.35
    L.new(mixv.outputs[1],v.inputs['Vector'])
    f=N.new('ShaderNodeTexNoise');f.inputs['Scale'].default_value=scale*5;f.inputs['Detail'].default_value=4;L.new(tc.outputs['Object'],f.inputs['Vector'])
    ad=N.new('ShaderNodeMath');ad.operation='MULTIPLY_ADD';ad.inputs[1].default_value=-1.0;L.new(v.outputs['Distance'],ad.inputs[0])
    fm=N.new('ShaderNodeMath');fm.operation='MULTIPLY';fm.inputs[1].default_value=.22;L.new(f.outputs['Fac'],fm.inputs[0]);L.new(fm.outputs[0],ad.inputs[2])
    bu=N.new('ShaderNodeBump');bu.inputs['Strength'].default_value=bump;bu.inputs['Distance'].default_value=.0045;L.new(ad.outputs[0],bu.inputs['Height']);L.new(bu.outputs[0],b.inputs['Normal'])
    big=N.new('ShaderNodeTexNoise');big.inputs['Scale'].default_value=2.4;big.inputs['Detail'].default_value=5;L.new(tc.outputs['Object'],big.inputs['Vector'])
    cr=N.new('ShaderNodeValToRGB');cr.color_ramp.elements[0].position=.35;cr.color_ramp.elements[1].position=.7;cr.color_ramp.elements[0].color=srgb(c2);cr.color_ramp.elements[1].color=srgb(c1)
    L.new(big.outputs['Fac'],cr.inputs[0]);L.new(cr.outputs[0],b.inputs['Base Color'])
    return m
def panel(name,W,H,r,top,thick,m,parent,z,bulge=0,groove=.05,nx=300,ny=220,thread=None,seam_top=True):
    """A cut of leather: rounded edges, a stitched groove, and a swell where the cards push from behind."""
    u=np.linspace(-1,1,nx);v=np.linspace(0,1,ny);U,V=np.meshgrid(u,v)
    yb=-H/2
    def half(y):
        d=np.clip(r-(y-yb),0,r);return W/2-r+np.sqrt(np.maximum(r*r-d*d,0))
    ytop=top(U*W/2);v2=V**1.0
    Y=yb+(ytop-yb)*v2;X=U*half(Y)
    bnd=np.concatenate([np.c_[X[:,0],Y[:,0]],np.c_[X[-1],Y[-1]],np.c_[X[::-1,-1],Y[::-1,-1]],np.c_[X[0,::-1],Y[0,::-1]]])
    P=np.c_[X.ravel(),Y.ravel()];dist=np.full(len(P),9.)
    for k in range(0,len(bnd)):
        dist=np.minimum(dist,np.hypot(P[:,0]-bnd[k,0],P[:,1]-bnd[k,1]))
    dist=dist.reshape(X.shape)
    e=np.clip(dist/.028,0,1);Z=thick*(.25+.75*np.sqrt(1-(1-e)**2))
    from scipy.ndimage import gaussian_filter
    q=np.clip(dist/.3,0,1);Z+=bulge*gaussian_filter(q*q*(3-2*q),14,mode='nearest')*(.55+.45*V)
    if groove:Z-=.007*np.exp(-((dist-groove)/.008)**2)
    n=nx*ny;verts=np.c_[X.ravel(),Y.ravel(),Z.ravel()]
    low=np.c_[X.ravel(),Y.ravel(),np.zeros(n)]
    idx=np.arange(n).reshape(ny,nx);q=np.stack([idx[:-1,:-1],idx[:-1,1:],idx[1:,1:],idx[1:,:-1]],-1).reshape(-1,4)
    ring=np.concatenate([idx[0,:-1],idx[:-1,-1],idx[-1,:0:-1],idx[:0:-1,0]])
    side=[(int(a),int(a)+n,int(b)+n,int(b)) for a,b in zip(ring,np.roll(ring,-1))]
    me=bpy.data.meshes.new(name);me.from_pydata(np.concatenate([verts,low]).tolist(),[],[tuple(map(int,f)) for f in q]+[tuple(int(i)+n for i in f[::-1]) for f in q]+side);me.update()
    for p in me.polygons:p.use_smooth=True
    me.materials.append(m);o=link(bpy.data.objects.new(name,me),parent);o.location.z=z
    if thread:
        # stitches: short waxed threads along a line inside the edge
        g=groove;t=np.linspace(0,1,400);pts=[]
        yl=yb+r;tl=float(top(np.array([-W/2+g]))[0]);tr=float(top(np.array([W/2-g]))[0])
        pts+=[(-W/2+g,y) for y in np.linspace(tl-g*.9,yl,200)]
        rg=r-g;pts+=[(-W/2+r+rg*math.cos(a),yl+rg*math.sin(a)) for a in np.linspace(math.pi,1.5*math.pi,60)]
        pts+=[(x,yb+g) for x in np.linspace(-W/2+r,W/2-r,200)]
        pts+=[(W/2-r+rg*math.cos(a),yl+rg*math.sin(a)) for a in np.linspace(1.5*math.pi,2*math.pi,60)]
        pts+=[(W/2-g,y) for y in np.linspace(yl,tr-g*.9,200)]
        if seam_top:pts+=[(x,float(top(np.array([x]))[0])-g*1.05) for x in np.linspace(W/2-g,-W/2+g,300)]
        pts=np.array(pts);seg=np.r_[0,np.cumsum(np.hypot(*np.diff(pts,axis=0).T))]
        stitch=bpy.data.meshes.new(name+'st')
        import bmesh;bm=bmesh.new();bmesh.ops.create_uvsphere(bm,u_segments=10,v_segments=8,radius=1);bm.to_mesh(stitch);bm.free()
        for p in stitch.polygons:p.use_smooth=True
        stitch.materials.append(thread)
        from scipy.interpolate import griddata
        def height(x,y):
            k=np.argmin((X-x)**2+(Y-y)**2);return Z.ravel()[k]
        s=.02
        while s<seg[-1]:
            x=np.interp(s,seg,pts[:,0]);y=np.interp(s,seg,pts[:,1]);x2=np.interp(s+.004,seg,pts[:,0]);y2=np.interp(s+.004,seg,pts[:,1])
            q=link(bpy.data.objects.new('s',stitch),o);q.location=(x,y,height(x,y)+.0016);q.rotation_euler=(0,0,math.atan2(y2-y,x2-x)+.14);q.scale=(.0088,.0027,.0027);s+=.0215
    return o

L1=leather('L1',os.environ.get('L1A','#8f9d86'),os.environ.get('L1B','#78876f'),190,.38,.4);L2=leather('L2',os.environ.get('L2A','#69785f'),os.environ.get('L2B','#5a6851'),210,.3,.45);THREAD=mat('thread','#f3efe0',.6,sheen=.4)
EDGE=mat('edge','#4e5c48',.35)
def curve(x,W=1.06,H=.7,sag=.10):
    # the logo's one curve
    k=np.clip((x/W+.5),0,1);return H/2-sag*np.sin(np.pi*k**1.25)
LOGO='M36 33C40.89 33 45.59 32.22 50 30.78L50 39.51C50 45.26 46.76 48.5 41.01 48.5L22.99 48.5C17.24 48.5 14 45.26 14 39.51L14 27.27C20.5 30.92 28.01 33 36 33ZM22.99 15.5L41.01 15.5C46.76 15.5 50 18.74 50 24.49L50 26.55C45.63 28.13 40.92 29 36 29C27.95 29 20.45 26.68 14.12 22.68C14.74 18.06 17.87 15.5 22.99 15.5Z'
def foil(front,parent,size=.095,at=(.385,-.16)):
    """The logo pressed into the leather a shade darker."""
    import re
    c=bpy.data.curves.new('foil','CURVE');c.dimensions='2D';c.fill_mode='BOTH';c.extrude=.002;c.bevel_depth=.0012
    for sub in LOGO.split('Z')[:-1]:
        pts=[]
        for cmd,arg in re.findall(r'([MLC])([^MLCZ]*)',sub):
            n=[float(q) for q in arg.split()];n=list(zip(n[::2],n[1::2]))
            if cmd!='C':pts.append(n[0]);continue
            a=pts[-1]
            for k in range(1,15):
                t=k/14;pts.append(tuple((1-t)**3*a[i]+3*(1-t)**2*t*n[0][i]+3*(1-t)*t*t*n[1][i]+t**3*n[2][i] for i in(0,1)))
        sp=c.splines.new('POLY');sp.points.add(len(pts)-1);sp.use_cyclic_u=True
        for q,(x,y) in zip(sp.points,pts):q.co=((x-32)/36*size,-(y-32)/36*size,0,1)
    import os;c.materials.append(mat('foil',os.environ.get('FOIL','#45564a'),float(os.environ.get('FR','.35')),metal=float(os.environ.get('FM','.2')),coat=.4))
    o=link(bpy.data.objects.new('foil',c));dg=bpy.context.evaluated_depsgraph_get();me=bpy.data.meshes.new_from_object(o.evaluated_get(dg));bpy.data.objects.remove(o)
    o=link(bpy.data.objects.new('foil',me),front);g=np.array([v.co[:] for v in front.data.vertices[:300*220]])
    for v in me.vertices:
        x,y=v.co.x+at[0],v.co.y+at[1];d=np.hypot(g[:,0]-x,g[:,1]-y);k=np.argsort(d)[:4];v.co=(x,y,float(g[k,2].mean())+v.co.z*.5+.0006)
def chip(card):
    m=mat('chip','#dfe2de',.34,metal=.45,spec=.8,coat=.4);d=mat('chipline','#2b3038',.6)
    c=empty('chip',card);c.location=(-.315,.045,.0125)
    slab('chip',rr(.128,.1,.02),.004,.0018,m,c,res=4)
    def line(w,h,x,y):
        l=slab('l',[(w/2,h/2),(-w/2,h/2),(-w/2,-h/2),(w/2,-h/2)],.0006,.0002,d,c,res=0,z=.0021);l.location.x=x;l.location.y=y
    t=.0017
    for x in(-.024,.024):line(t,.056,x,0)
    for y in(-.028,.028):line(.048,t,0,y)
    for x in(-.044,.044):
        for y in(-.017,.017):line(.04,t,x,y)
    for y in(-.039,.039):line(t,.022,0,y)
def wallet(parent,out):
    w=empty('wallet',parent)
    panel('back',1.08,.80,.10,lambda x:np.full_like(x,.40)+.0,.035,L2,w,0,thread=THREAD,groove=.04)
    names=['comb','books','fern','pay']
    cards=[]
    for i,n in enumerate(names):
        m=imgmat(n,f'tex/{n}.png' if n!='fern' else 'tex/fern_1.png',{'comb':.7,'books':.6,'fern':.42,'pay':.3}[n],coat={'pay':.35}.get(n,.03))
        c=slab(n,rr(.856,.54,.036),.012,.0035,m,w,res=3);k=out[i]
        c.location=((-.012,.016,-.008,.01)[i],-.07+k,.045+i*.0135);c.rotation_euler=(R(.0),0,R((2.2,-1.6,1.1,-.5)[i]));cards.append(c)
        if n=='pay':chip(c)
        # one light stripe under every card is the pocket's lining
    f=panel('front',1.08,.72,.10,lambda x:curve(x),.045,L1,w,.105,bulge=.03,thread=THREAD,groove=.045);f.location.y=-.04
    sidefill=slab('spine',[(x*1.0,y) for x,y in rr(1.05,.66,.09)],.1,.03,L2,w,z=.06);sidefill.location.y=-.075
    foil(f,w,at=(-.36,-.16) if 'tall' in sys.argv else (.385,-.16))
    return w,cards

BLACK=mat('black','#0a0b0d',.28,coat=.6);BODY=mat('body','#1d2126',.36,coat=.25,coat_r=.25);KEY=mat('key','#2b3038',.4,coat=.2,coat_r=.3)
METAL=mat('metal','#4a4c50',.28,metal=1);GLASS=mat('glass','#030405',.05,coat=1)
def phone(parent,tex):
    p=empty('phone',parent)
    slab('frame',rr(.755,1.56,.125),.082,.022,METAL,p,res=8)
    slab('bezel',rr(.735,1.54,.115),.006,.002,GLASS,p,z=.041)
    s=slab('pscreen',rr(.70,1.505,.098),.002,.0006,imgmat('pscreen',tex,.6,emit=1.0,coat=.03),p,res=1,z=.0455)
    for y,h in((.38,.14),(.2,.14)):
        b=slab('btn',rr(h,.03,.014),.02,.005,METAL,p);b.rotation_euler=(0,R(-90),R(90));b.location=(-.384,y,0)
    return p
def terminal(parent,tex):
    """The shop's till: a tablet leaning on its stand."""
    t=empty('terminal',parent);body=mat('till','#1b1d20',.34,metal=.6);foot=mat('foot','#222529',.4,metal=.5)
    slab('tbody',rr(1.56,1.12,.09),.07,.02,body,t,res=8,z=.035)
    slab('tglass',rr(1.53,1.09,.078),.006,.002,GLASS,t,z=.071)
    slab('tscreen',rr(1.42,.974,.03),.002,.0006,imgmat('tscreen',tex,.6,emit=1.0),t,res=1,z=.0755)
    k=slab('foot',rr(.7,.5,.08),.08,.03,foot,t,res=6,z=-.2);k.rotation_euler=(R(-24),0,0);k.location.y=-.35
    return t
WAVE=mat('wave','#ff9db6',.5);WAVE.node_tree.nodes['Principled BSDF'].inputs['Emission Color'].default_value=srgb('#ff9db6');WAVE.node_tree.nodes['Principled BSDF'].inputs['Emission Strength'].default_value=1
INK=mat('ink','#ffdbe4',.5);DARK=mat('dark','#3a0719',.5);KX=mat('kx','#9c1a43',.38,coat=.3);KOK=mat('kok','#f59db4',.38,coat=.3)
FONT=bpy.data.fonts.load(D+'hk.ttf')

def light(name,loc,size,energy,color,target=(0,0,0),sy=None):
    l=bpy.data.lights.new(name,'AREA');l.shape='RECTANGLE';l.size=size;l.size_y=sy or size;l.energy=energy;l.color=srgb(color)[:3]
    o=link(bpy.data.objects.new(name,l));o.location=loc;o.rotation_euler=(Vector(target)-Vector(loc)).to_track_quat('-Z','Y').to_euler();return o
def smooth(a,b,t):
    x=min(1,max(0,(t-a)/(b-a)));return 1-(1-x)**3
def window():
    import random
    r=random.Random(5)
    l=bpy.data.lights.new('sun','SUN');l.energy=float(os.environ.get('SUN','3.5'));l.angle=R(3.4);l.color=srgb('#fff7ec')[:3]
    o=link(bpy.data.objects.new('sun',l));d=Vector((.86,-.62,-1.0)).normalized();o.rotation_euler=d.to_track_quat('-Z','Y').to_euler()
    f=mat('frame','#000000');root=empty('win');at=Vector((.6,.1,0))-d*9;root.location=at;root.rotation_euler=d.to_track_quat('-Z','Y').to_euler()
    def bar(x,y,w,h):
        m=slab('bar',[(w/2,h/2),(-w/2,h/2),(-w/2,-h/2),(w/2,-h/2)],.02,.001,f,root,res=0);m.location=(x,y,0);m.visible_camera=False;m.visible_glossy=False;m.visible_diffuse=False
    for k in(-1,0,1):bar(k*3.4+float(os.environ.get("OX","-1.2")),0,.18,12)
    for k in(-1,0,1):bar(0,k*3.6+float(os.environ.get("OY","1.2")),12,.16)
    for k in(-1,1):bar(k*7.2,0,8,20);bar(0,k*7.5,20,8)
def build(cam):
    root=empty('root')
    g=mat('ground',os.environ.get('G','#b6bfbb'),.6,coat=.0,spec=.35);bpy.ops.mesh.primitive_plane_add(size=60);bpy.context.object.data.materials.append(g)
    nt=g.node_tree;b=nt.nodes['Principled BSDF'];tc=nt.nodes.new('ShaderNodeTexCoord');n=nt.nodes.new('ShaderNodeTexNoise');n.inputs['Scale'].default_value=220;n.inputs['Detail'].default_value=2;nt.links.new(tc.outputs['Object'],n.inputs['Vector']);bu=nt.nodes.new('ShaderNodeBump');bu.inputs['Strength'].default_value=.05;bu.inputs['Distance'].default_value=.004;nt.links.new(n.outputs['Fac'],bu.inputs['Height']);nt.links.new(bu.outputs[0],b.inputs['Normal'])
    w,cards=wallet(root,[0,0,0,0]);tm=terminal(root,'tex/reader_0.png');ph=phone(root,'tex/phone_0.png')
    L=LAY[cam]
    for o,key in((w,'w'),(tm,'t'),(ph,'p')):
        x,y,z,rx,ry,rz,sc=L[key];o.location=(x,y,z);o.rotation_euler=(R(rx),R(ry),R(rz));o.scale=(sc,)*3
    light('key',(-3.2,3.4,4.6),1.1,float(os.environ.get('KL','50')),'#fff6ea',(1,-.4,0));light('back',(.6,4.6,3.2),2.4,95,'#ffffff',(1,-.4,0))
    light('rim',(4.2,.6,1.4),.5,60,'#fff',(1.4,0,.3),3) if 0 else light('rim',(4.2,.6,1.4),.5,95,'#ffffff',(1.4,0,.3),3)
    light('front',(.6,-4.4,4.2),3.4,70,'#f2f6ff',(1,-.4,0)).visible_glossy=cam!='counter'
    W=bpy.data.worlds.new('w');S.world=W;W.use_nodes=True;W.node_tree.nodes['Background'].inputs[0].default_value=srgb('#f2f5fa');W.node_tree.nodes['Background'].inputs[1].default_value=float(os.environ.get('WL','.34'))
    c=bpy.data.cameras.new('c');co=link(bpy.data.objects.new('c',c));S.camera=co;loc,tg,lens,shift=L['cam'];co.location=loc;co.rotation_euler=(Vector(tg)-Vector(loc)).to_track_quat('-Z','Y').to_euler();c.lens=lens;c.shift_x,c.shift_y=shift
    c.dof.use_dof=True;c.dof.focus_distance=(Vector(L['focus'])-Vector(loc)).length;c.dof.aperture_fstop=L.get('f',.9)
    window()
    pulse=light('tap',(0,0,0),.5,0,'#ff8fb0');pulse.parent=root;pulse.visible_glossy=False
    imgs={n:bpy.data.materials[n].node_tree.nodes['IMG'].image for n in('pscreen','tscreen','fern')}
    PARTS.update(card=(cards[-1],[(-.412,.262),(.412,.262),(.412,.150),(-.412,.150)]),phone=(ph,[(-.36,.77),(.36,.77),(.36,-.77),(-.36,-.77)]),till=(tm,[(-.71,.487),(.71,.487),(.71,-.487),(-.71,-.487)]))
    base=[c.location.copy() for c in cards];P=ph.location.copy();PR=ph.rotation_euler.copy()
    def apply(T):
        SP=float(os.environ.get('SP','.165' if cam=='wide' else '.155'));J=.44 if cam=='wide' else .42;outs=[.02+smooth(0,1.4,T)*(J+3*SP),.015+smooth(.1,1.55,T)*(J+2*SP),.01+smooth(.2,1.7,T)*(J+SP),smooth(.3,1.85,T)*J]
        for c,b0,o in zip(cards,base,outs):c.location=b0+Vector((0,o,0))
        k=1-smooth(.1,1.45,T);dip=math.exp(-((T-1.55)/.16)**2)
        ph.location=P+Vector((1.1*k-.03*dip,-.2*k+.03*dip,.6*k-.05*dip));ph.rotation_euler=Euler((PR.x+.35*k,PR.y-.3*k,PR.z-.45*k))
        pulse.location=(tm.location.x+.45,tm.location.y+.1,.5);pulse.data.energy=0*max(0,min(1,(T-1.48)/.08))*max(0,1-(T-1.56)/.55)
        c=co.data;c.lens=lens*(.965+.035*smooth(0,2.6,T))
        for n,f in(('pscreen','phone'),('tscreen','reader'),('fern','fern')):imgs[n].filepath=D+('tex/till_real.png' if n=='tscreen' and cam=='counter' else f'tex/seq/{f}_{frame(T):03d}.png');imgs[n].reload()
    return apply
FPS=25
PARTS={}  # what can be drawn again by itself (BORDER): an object, and the corners of the place on it
def part(name):
    from bpy_extras.object_utils import world_to_camera_view as see
    bpy.context.view_layer.update();o,pts=PARTS[name];v=[see(S,S.camera,o.matrix_world@Vector((x,y,.05))) for x,y in pts];xs,ys=[a.x for a in v],[1-a.y for a in v];m=.012
    return [min(1,max(0,a)) for a in(min(xs)-m,min(ys)-m,max(xs)+m,max(ys)+m)]
def frame(T):return max(0,min(65,round(T*FPS))-36)
LAY={
 'tall':{'w':(-.10,-.80,.25,6,0,3,1.44),'t':(0,9,0,0,0,0,1),'p':(.50,-.52,1.05,10,0,-7,.80),'cam':((0,-2.2,7.2),(0,.62,.1),58,(0,.108)),'focus':(0,-.1,.4),'f':1.5},
 'counter':{'w':(-9,-9,.2,8,0,14,1.35),'t':(1.22,-.02,.62,26,0,-5,1.72),'p':(-9,9,.5,0,0,0,.86),'cam':((.25,-2.9,5.6),(.25,.02,.3),46,(0,0)),'focus':(1.1,0,.8),'f':2.5},
 'wide':{'w':(.90,float(os.environ.get('WY','-.88')),.2,8,0,6,1.80),'t':(2.36,float(os.environ.get('TY','.70')),.42,24,0,-7,.92),'p':(2.13,-.66,.95,14,-6,-9,.84),'cam':((.42,-2.3,6.2),(.42,.06,.1),47,(0,0)),'focus':(.9,-.1,.8),'f':.7},
}
def layers(out,part,w,h):
    S.render.film_transparent=True;W0,FH=1.08,.90
    r=empty('r');BH=FH+.14
    if part=='back':panel('back',W0,BH,.13,lambda x:np.full_like(x,BH/2),.035,L2,r,0,thread=THREAD,groove=.04)
    else:panel('front',W0,FH,.13,lambda x:curve(x,1.08,FH,.085),.05,L1,r,.1,bulge=.05,thread=THREAD,groove=.042,ny=300)
    light('key',(-1.9,2.6,3.0),1.6,float(os.environ.get('LK','70')),'#fffaf0',(0,0,0));light('fill',(1.5,-2.2,3.6),2.6,float(os.environ.get('LF','26')),'#eef4ff',(0,0,0))
    W=bpy.data.worlds.new('w');S.world=W;W.use_nodes=True;W.node_tree.nodes['Background'].inputs[0].default_value=srgb('#dfe6e2');W.node_tree.nodes['Background'].inputs[1].default_value=float(os.environ.get('LW','.5'))
    c=bpy.data.cameras.new('c');co=link(bpy.data.objects.new('c',c));S.camera=co;co.location=(0,0,5);c.type='ORTHO';c.ortho_scale=1.32
    S.render.engine='CYCLES';S.cycles.samples=int(os.environ.get('LS','64'));S.cycles.use_denoising=True;S.render.resolution_x=w;S.render.resolution_y=h;S.view_settings.view_transform='Khronos PBR Neutral';S.render.image_settings.color_mode='RGBA';S.render.filepath=out;bpy.ops.render.render(write_still=True)
if __name__=='__main__' and sys.argv[2] in('back','front'):
    layers(sys.argv[1],sys.argv[2],int(sys.argv[3]) or 1320,int(sys.argv[3]) or 1320);sys.exit()
def hide(out,w,h):
    """A plain piece of the leather, to lie behind words: lit from the top right, darker to the bottom left."""
    bpy.ops.mesh.primitive_plane_add(size=6);bpy.context.object.data.materials.append(L1)
    light('key',(-1.5,1.3,1.9),1.2,float(os.environ.get('LK','30')),'#fffaf0',(0,0,0));light('fill',(1.6,-1.6,3),2.4,float(os.environ.get('LF','18')),'#eef4ff',(0,0,0))
    W=bpy.data.worlds.new('w');S.world=W;W.use_nodes=True;W.node_tree.nodes['Background'].inputs[0].default_value=srgb('#dfe6e2');W.node_tree.nodes['Background'].inputs[1].default_value=float(os.environ.get('LW','.6'))
    c=bpy.data.cameras.new('c');co=link(bpy.data.objects.new('c',c));S.camera=co;co.location=(0,0,5);c.type='ORTHO';c.ortho_scale=2.0
    S.render.engine='CYCLES';S.cycles.samples=32;S.cycles.use_denoising=True;S.render.resolution_x=w;S.render.resolution_y=h;S.view_settings.view_transform='Khronos PBR Neutral';S.render.filepath=out;bpy.ops.render.render(write_still=True)
if __name__=='__main__' and sys.argv[2]=='hide':
    hide(sys.argv[1],1800,1200);sys.exit()
if __name__=='__main__':
    # OUT may hold a %03d; T is one time, or FROM:TO in frames
    out,Wd,Hd,spp,cam,T=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]),int(sys.argv[4]),sys.argv[5],sys.argv[6]
    ap=build(cam)
    S.render.engine='CYCLES';S.cycles.samples=spp;S.cycles.use_denoising=True;S.cycles.denoiser='OPENIMAGEDENOISE';S.cycles.max_bounces=6;S.cycles.caustics_reflective=False;S.render.use_persistent_data=True
    S.render.resolution_x=Wd;S.render.resolution_y=Hd;S.view_settings.view_transform='Khronos PBR Neutral';S.view_settings.exposure=.18
    import time,os
    BORDER=os.environ.get('BORDER')  # draw one part only, and its place from the top left into places.txt (again.py lays it over the old picture)
    def crop():
        x0,y0,x1,y1=part(BORDER);r=S.render;r.use_border=True;r.use_crop_to_border=True;r.border_min_x,r.border_max_x,r.border_min_y,r.border_max_y=x0,x1,1-y1,1-y0
        return x1-x0>.01 and y1-y0>.01,(x0,y0,x1,y1)
    for f in (range(*map(int,T.split(':'))) if ':' in T else [None]):
        p=out if f is None else out%f
        if f is not None and os.path.exists(p):continue
        t=time.time();ap(float(T) if f is None else f/FPS);S.render.filepath=p
        if BORDER:
            seen,at=crop()
            if not seen:continue
            with open(os.path.join(os.path.dirname(p) or '.','places.txt'),'a') as places:print(os.path.basename(p),*(round(a,6) for a in at),file=places)
        bpy.ops.render.render(write_still=True);print('FRAME',f,round(time.time()-t,1),flush=True)
