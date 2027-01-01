"""Card faces: folds of satin laid over each other, every edge the one curve in the jwallet logo."""
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter
W,H=1712,1080
def lin(h):return np.array([int(h[i:i+2],16)/255 for i in(1,3,5)])**2.2
y,x=np.mgrid[0:H,0:W].astype(float);u=x/W;v=y/H
def curve(u,sag,skew=1.25):return sag*np.sin(np.pi*np.clip(u,0,1)**skew)
def art(name,base,folds,seed,tilt=-.12):
    r=np.random.default_rng(seed);img=np.ones((H,W,3))*lin(base[0])*(1-v[...,None])+lin(base[1])*v[...,None]
    grain=gaussian_filter(r.normal(size=(H,W)),(.6,14));grain/=grain.std()
    for k,(at,sag,light,dark,rim) in enumerate(folds):
        d=v-(at+curve((u+.03)/1.06,sag)+tilt*(u-.5));                # distance below this fold's edge
        sh=np.clip(1-np.abs(d+.0)/.10,0,1)**2*(d<0)*.55;img*=1-sh[...,None]
        q=np.clip(d/.62,0,1);sweep=.5+.5*np.sin(2.6*u+1.1*k+3.5*q)
        c=lin(light)*((1-q)**1.5)[...,None]+lin(dark)*(1-(1-q)**1.5)[...,None]
        c=c*(.82+.36*sweep)[...,None]
        edge=np.exp(-(d/.0045)**2)+.35*np.exp(-np.clip(d,0,9)/.028);c=c+lin(rim)*(edge*(.25+.75*sweep))[...,None]*.7
        a=np.clip(d*H/1.6+.5,0,1)[...,None];img=img*(1-a)+c*a
    img=np.clip(img*(1+grain[...,None]*.012),0,1)**(1/2.2)
    Image.fromarray((img*255+r.uniform(-.5,.5,img.shape)).clip(0,255).astype('uint8')).save(f'tex/silk_{name}.png')
art('pay',('#4a0a22','#4f0b25'),[(.47,.20,'#9c1547','#570a28','#ff9db6'),(.62,.20,'#d42d63','#7a0f37','#ffc0cf'),(.77,.20,'#f7769a','#b81a50','#ffe3e8')],3)
