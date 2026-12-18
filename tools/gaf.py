import zlib,struct
class B:
    def __init__(s,b): s.b=b;s.p=0
    def r(s,f):
        n=struct.calcsize('<'+f);v=struct.unpack_from('<'+f,s.b,s.p);s.p+=n;return v if len(v)>1 else v[0]
    def st(s): n=s.r('H');v=s.b[s.p:s.p+n];s.p+=n;return v.decode('utf8','replace')
def tags(b,end):
    while b.p<end:
        t,l=b.r('HI');p=b.p;yield t,l;b.p=p+l
def frames(b,v2):
    n=b.r('I');e=n;out=[]
    for _ in range(n):
        fn=b.r('I');ch=1;act=0
        if v2: ch,act=b.r('BB')
        objs=[]
        if ch:
            for _ in range(b.r('I')):
                hc,hm,he=b.r('BBB');i,z=b.r('Ii');al,a,bb,c,d,tx,ty=b.r('7f')
                o=dict(id=i,z=z,al=al,m=(a,bb,c,d,tx,ty))
                if hc: o['ct']=b.r('7f')
                if he:
                    o['fx']=[]
                    for _ in range(b.r('B')):
                        t=b.r('I')
                        if t==0:o['fx'].append((t,)+b.r('I5fBB'))
                        elif t==1:o['fx'].append((t,)+b.r('2f'))
                        elif t==2:o['fx'].append((t,)+b.r('I3fBB'))
                        elif t==6:o['fx'].append((t,)+b.r('20f'))
                        else: raise Exception('fx %d'%t)
                if hm:o['mask']=b.r('I')
                objs.append(o)
        if act:
            for _ in range(b.r('I')): t=b.r('I');b.st();n2=b.r('I');b.p+=n2
        out.append((fn,objs if ch else None))
    return out
def atlas(b,ver):
    sc=b.r('f');srcs={}
    for _ in range(b.r('B')):
        i=b.r('I');srcs[i]=[(b.st(),b.r('f')) for _ in range(b.r('B'))]
    els={}
    for _ in range(b.r('I')):
        px,py,ox,oy=b.r('4f');s=1.
        if ver<3:s=b.r('f')
        w,h,ai,ei=b.r('ffII')
        g=None
        if ver>1 and b.r('B'): g=b.r('4f')
        sx=sy=s;rot=0
        if ver>2: sx,sy=b.r('ff');rot=b.r('B');b.st()
        els[ei]=dict(p=(px,py),o=(ox,oy),s=(sx,sy),w=w,h=h,a=ai,rot=rot,g=g)
    return dict(scale=sc,src=srcs,el=els)
def parse(raw):
    sig=raw[:4];b=B(raw);b.p=4;ma,mi,ln=b.r('BBI')
    if sig[:3] in(b'CAG',): b=B(zlib.decompress(raw[b.p:]))
    G=dict(ver=(ma,mi),tl={},seen={})
    if ma>=4:
        G['scales']=[b.r('f') for _ in range(b.r('I'))];G['csf']=[b.r('f') for _ in range(b.r('I'))]
        root=dict(atl=[],ob={},mk={},fr=None,seq=[],parts={});G['tl'][0]=root
    else:
        fc=b.r('H');G['b']=b.r('4f');G['pv']=b.r('2f');root=dict(atl=[],ob={},mk={},fr=None,seq=[],parts={},n=fc);G['tl'][0]=root
    def body(T,end):
        for t,l in tags(b,end):
            G['seen'][t]=G['seen'].get(t,0)+1
            if t in(1,8,15):T['atl'].append(atlas(b,{1:1,8:2,15:3}[t]))
            elif t in(2,3,10,11):
                D=T['mk' if t in(2,11) else 'ob']
                for _ in range(b.r('I')):
                    i,e=b.r('II');D[i]=(e,b.r('H') if t>9 else 0)
            elif t in(4,12):T['fr']=frames(b,t==12)
            elif t==6:T['seq']=[(b.st(),)+b.r('HH') for _ in range(b.r('I'))]
            elif t==9:G['stage']=b.r('BIHH')
            elif t==13:
                e2=b.p+l;i,n=b.r('II');bn=b.r('4f');pv=b.r('2f');has=b.r('B');lk=b.st() if has else ''
                N=dict(atl=[],ob={},mk={},fr=None,seq=[],parts={},n=n,bn=bn,pv=pv,link=lk);G['tl'][i]=N;body(N,e2)
    body(root,len(b.b));return G
