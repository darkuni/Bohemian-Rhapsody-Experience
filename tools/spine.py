import json,math
def curve(k,t):
    c=k.get('curve')
    if c=='stepped': return 0.
    if not c: return t
    x1,y1,x2,y2=c;lo,hi=0.,1.
    for _ in range(18):
        m=(lo+hi)/2;x=3*(1-m)**2*m*x1+3*(1-m)*m*m*x2+m**3
        if x<t: lo=m
        else: hi=m
    m=(lo+hi)/2;return 3*(1-m)**2*m*y1+3*(1-m)*m*m*y2+m**3
def seg(ks,t):
    if t<ks[0].get('time',0): return None
    for i in range(len(ks)-1):
        if t<ks[i+1].get('time',0):
            a=ks[i].get('time',0);return ks[i],ks[i+1],curve(ks[i],(t-a)/(ks[i+1]['time']-a))
    return ks[-1],ks[-1],0.
def atlas(txt):
    pages=[];cur=None;r=None
    for l in txt.split('\n'):
        if not l.strip(): cur=None;continue
        if cur is None: cur=dict(name=l.strip(),regs={});pages.append(cur);r=None;continue
        if ':' in l:
            k,v=[x.strip() for x in l.split(':',1)]
            if r is None: cur[k]=v
            else: r[k]=v
        else: r={};cur['regs'][l.strip()]=r
    out={}
    for pi,p in enumerate(pages):
        W,H=map(int,p['size'].split(','))
        for n,r in p['regs'].items():
            x,y=map(int,r['xy'].split(','));w,h=map(int,r['size'].split(','));ow,oh=map(int,r['orig'].split(','));ox,oy=map(int,r['offset'].split(','))
            out[n]=dict(p=pi,x=x,y=y,w=w,h=h,ow=ow,oh=oh,ox=ox,oy=oy,rot=r['rotate']=='true',W=W,H=H)
    return out,[p['name'] for p in pages]
col=lambda s:[int(s[i:i+2],16)/255 for i in(0,2,4,6)]
def bake(j,atl,anim,fps,scale=.01,skin='default'):
    A=j['animations'].get(anim) or {};dur=0.
    def walk(o):
        nonlocal dur
        if isinstance(o,dict):
            if 'time' in o: dur=max(dur,o['time'])
            for v in o.values(): walk(v)
        elif isinstance(o,list):
            for v in o: walk(v)
    walk(A);n=max(1,int(round(dur*fps)));out=[]
    for f in range(n):
        t=f/n*dur if n>1 else 0;W={}
        for b in j['bones']:
            x,y,r,sx,sy=b.get('x',0),b.get('y',0),b.get('rotation',0),b.get('scaleX',1),b.get('scaleY',1)
            T=(A.get('bones')or{}).get(b['name'],{})
            for k,ks in T.items():
                s=seg(ks,t)
                if not s: continue
                a,c,u=s
                if k=='rotate':
                    d=(c.get('angle',0)-a.get('angle',0)+180)%360-180;r+=a.get('angle',0)+d*u
                elif k=='translate': x+=a.get('x',0)+(c.get('x',0)-a.get('x',0))*u;y+=a.get('y',0)+(c.get('y',0)-a.get('y',0))*u
                elif k=='scale': sx*=a.get('x',1)+(c.get('x',1)-a.get('x',1))*u;sy*=a.get('y',1)+(c.get('y',1)-a.get('y',1))*u
            R=math.radians(r);la,lb,lc,ld=math.cos(R)*sx,-math.sin(R)*sy,math.sin(R)*sx,math.cos(R)*sy
            if b.get('parent'):
                pa,pb,pc,pd,px,py=W[b['parent']];W[b['name']]=(pa*la+pb*lc,pa*lb+pb*ld,pc*la+pd*lc,pc*lb+pd*ld,pa*x+pb*y+px,pc*x+pd*y+py)
            else: W[b['name']]=(la,lb,lc,ld,x,y)
        order=list(range(len(j['slots'])))
        do=A.get('drawOrder') or A.get('draworder')
        if do:
            s=[k for k in do if k.get('time',0)<=t]
            if s and s[-1].get('offsets'):
                N=len(order);new=[-1]*N;idx={x['name']:i for i,x in enumerate(j['slots'])};un=[];oi=0
                for o in s[-1]['offsets']:
                    si=idx[o['slot']]
                    while oi!=si: un.append(oi);oi+=1
                    new[oi+o['offset']]=oi;oi+=1
                un+=range(oi,N)
                for i in range(N-1,-1,-1):
                    if new[i]==-1:new[i]=un.pop()
                order=new
        V=[];U=[];C=[];P=[];I=[]
        for si in order:
            sl=j['slots'][si];an=sl.get('attachment');c=col(sl.get('color','ffffffff'));T=(A.get('slots')or{}).get(sl['name'],{})
            if 'attachment' in T:
                for k in T['attachment']:
                    if k.get('time',0)<=t: an=k['name']
            if 'color' in T:
                s=seg(T['color'],t)
                if s: p,q=col(s[0]['color']),col(s[1]['color']);c=[a+(b-a)*s[2] for a,b in zip(p,q)]
            if not an: continue
            at=j['skins'][skin].get(sl['name'],{}).get(an)
            if not at: continue
            rg=atl.get(at.get('path') or at.get('name') or an)
            if not rg: continue
            if 'color' in at: c=[a*b for a,b in zip(c,col(at['color']))]
            a,b,cc,d,wx,wy=W[sl['bone']];ty=at.get('type','region');pw,ph=(rg['h'],rg['w']) if rg['rot'] else (rg['w'],rg['h'])
            if ty=='region':
                R=math.radians(at.get('rotation',0));sx,sy=at.get('scaleX',1),at.get('scaleY',1);w,h=at['width'],at['height']
                kx,ky=w/rg['ow']*sx,h/rg['oh']*sy
                x0=-w/2*sx+rg['ox']*kx;y0=-h/2*sy+rg['oy']*ky;x1=x0+rg['w']*kx;y1=y0+rg['h']*ky
                co,s_=math.cos(R),math.sin(R);loc=[(x*co-y*s_+at.get('x',0),x*s_+y*co+at.get('y',0)) for x,y in((x0,y0),(x0,y1),(x1,y1),(x1,y0))]
                u0,v0,u1,v1=rg['x']/rg['W'],rg['y']/rg['H'],(rg['x']+pw)/rg['W'],(rg['y']+ph)/rg['H']
                uv=[(u0,v1),(u0,v0),(u1,v0),(u1,v1)] if not rg['rot'] else [(u1,v1),(u0,v1),(u0,v0),(u1,v0)]
                tri=[0,1,2,0,2,3]
            elif ty=='mesh':
                vs=list(at['vertices']);assert len(vs)==len(at['uvs'])
                df=((A.get('deform')or{}).get(skin)or{}).get(sl['name'],{}).get(an)
                if df:
                    s=seg(df,t)
                    if s:
                        def ex(k):
                            o=[0.]*len(vs);q=k.get('offset',0);v=k.get('vertices',[]);o[q:q+len(v)]=v;return o
                        p,q=ex(s[0]),ex(s[1]);vs=[v+x+(y-x)*s[2] for v,x,y in zip(vs,p,q)]
                loc=list(zip(vs[::2],vs[1::2]));uv=[]
                for u,v in zip(at['uvs'][::2],at['uvs'][1::2]):
                    uv.append(((rg['x']+u*rg['w'])/rg['W'],(rg['y']+v*rg['h'])/rg['H']) if not rg['rot'] else ((rg['x']+v*rg['h'])/rg['W'],(rg['y']+rg['w']-u*rg['w'])/rg['H']))
                tri=at['triangles']
            else: continue
            o=len(V);V+=[((a*x+b*y+wx)*scale,(cc*x+d*y+wy)*scale) for x,y in loc];U+=uv;C+=[c]*len(loc);P+=[rg['p']]*len(loc);I+=[o+i for i in tri]
        out.append((V,U,C,P,I))
    return out,(n/dur if dur else fps)
