import sys,json,struct,math,shutil,collections,glob;import os;sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from uy import *;import gaf,spine,numpy as np
from PIL import Image
Image.MAX_IMAGE_PIXELS=None
OUT=os.path.abspath(os.path.join(os.path.dirname(__file__),'..'))+'/';D=OUT+'data/'
for x in('data','tex','media'): os.makedirs(OUT+x,exist_ok=True)
G=guids();S=cached(R+'BRIX/Scenes/main.unity')
BIN=open(D+'geo.bin','wb')
def wr(a): o=BIN.tell();b=a.tobytes();BIN.write(b);BIN.write(b'\0'*(-len(b)%4));return [o,len(b)]
v3=lambda p:[p['x'],p['y'],-p['z']]
qt=lambda q:[-q['x'],-q['y'],q['z'],q['w']]
# ---------- textures
TEX={}
def tex(ref):
    p=G.get((ref or {}).get('guid'))
    if not p: return None
    if p not in TEX:
        TEX[p]=re.sub(r'[^\w-]','_',os.path.basename(p)[:-4])+'_%d'%len(TEX)
        if p.endswith('.png'): shutil.copy(p,OUT+'tex/'+TEX[p]+'.png')
    return TEX[p]
def shader(r):
    p=G.get((r or {}).get('guid'))
    if p: return re.search(r'Shader "([^"]+)"',open(p).read())[1]
    return 'builtin%s'%(r or {}).get('fileID')
MATS={}
def mat(ref):
    g=(ref or {}).get('guid');p=G.get(g)
    if not p: return 'sprite' if (ref or {}).get('fileID')in(10754,10301) else None
    if g not in MATS:
        t=open(p).read();y=list(load(p).values())[0][1];M=dict(name=y['m_Name'],shader=shader(y['m_Shader']),q=y['m_CustomRenderQueue'],tex={},f={},c={});MATS[g]=M
        a,b=t.split('m_Floats:')[0],t.split('m_Floats:')[1]
        for m in re.finditer(r'name: (\w+)\s+second:\s+m_Texture: \{([^}]*)\}\s+m_Scale: \{x: ([^,]+), y: ([^}]+)\}\s+m_Offset: \{x: ([^,]+), y: ([^}]+)\}',a):
            gg=re.search(r'guid: (\w+)',m[2]);M['tex'][m[1]]=[tex({'guid':gg[1]}) if gg else None]+[float(m[i]) for i in(3,4,5,6)]
        fl,co=b.split('m_Colors:')
        for m in re.finditer(r'name: (\w+)\s+second: (\S+)',fl): M['f'][m[1]]=float(m[2])
        for m in re.finditer(r'name: (\w+)\s+second: \{r: ([^,]+), g: ([^,]+), b: ([^,]+), a: ([^}]+)\}',co): M['c'][m[1]]=[float(m[i]) for i in range(2,6)]
    return g
# ---------- meshes
MESH={};RAW={}
def rawmesh(p):
    if p in RAW: return RAW[p]
    t=open(p).read();b=re.split(r'^--- .*\n',t,flags=re.M)[1];m=yaml.load(b,getattr(yaml,'CBaseLoader',yaml.BaseLoader))['Mesh']
    vd=m['m_VertexData'];n=int(vd['m_VertexCount']);data=bytes.fromhex(vd.get('_typelessdata') or '');ch=vd['m_Channels']
    if int(m['m_MeshCompression']) or not data: print('COMPRESSED?',p,m['m_MeshCompression'],n)
    sz={0:4,1:2,2:1,11:4};st=collections.defaultdict(int)
    for c in ch:
        d=int(c['dimension'])&15
        if d: st[int(c['stream'])]=max(st[int(c['stream'])],int(c['offset'])+d*sz[int(c['format'])] if int(c['format'])!=2 else int(c['offset'])+4)
    off={};o=0
    for s in sorted(st): off[s]=o;o+=n*st[s];o=(o+15)&~15
    def get(i):
        c=ch[i];d=int(c['dimension'])&15
        if not d: return None
        s=int(c['stream']);f=int(c['format']);B=off[s]+int(c['offset']);dt={0:'<f4',1:'<f2',2:'u1'}[f]
        if f==2: d=4
        return np.ndarray((n,d),dt,data,B,(st[s],sz[f])).astype('f4')/(255 if f==2 else 1)
    r=dict(v=get(0),uv=get(3),col=get(2),idx=np.frombuffer(bytes.fromhex(m['m_IndexBuffer'] or ''),'<u2').astype('i4'),sub=[(int(s['firstByte'])//2,int(s['indexCount'])) for s in m['m_SubMeshes']],
        bp=[[float(b['e%d%d'%(i,j)]) for i in range(4) for j in range(4)] for b in m['m_BindPose'] or []],skin=m['m_Skin'] or [])
    RAW[p]=r;return r
def mesh(ref,subs=None):
    p=G.get((ref or {}).get('guid'))
    if not p:
        if (ref or {}).get('fileID') and ref.get('guid','').startswith('0000'): return 'builtin%d'%ref['fileID']
        return None
    key=os.path.basename(p)[:-6]+'|'+ref['guid'][:6]+('|'+','.join(map(str,subs)) if subs else '')
    if key in MESH: return key
    r=rawmesh(p);ss=[r['sub'][i] for i in subs] if subs else r['sub'];allI=[r['idx'][a:a+n] for a,n in ss]
    if not len(allI) or not sum(map(len,allI)): return None
    used=np.unique(np.concatenate(allI));mp=np.full(len(r['v']),-1,'i4');mp[used]=np.arange(len(used))
    v=r['v'][used][:,:3]*[1,1,-1];M=dict(n=len(used),v=wr(v.astype('<f4')),aabb=[v.min(0).tolist(),v.max(0).tolist()])
    if r['uv'] is not None: uv=r['uv'][used][:,:2].copy();uv[:,1]=1-uv[:,1];M['uv']=wr(uv.astype('<f4'))
    if r['col'] is not None: M['col']=wr(r['col'][used].astype('<f4'))
    M['sub']=[wr(mp[i].astype('<i4')) for i in allI]   # z flip + godot's clockwise front = same winding
    if r['skin']:
        w=np.array([[float(s['weight[%d]'%k]) for k in range(4)] for s in r['skin']],'f4')[used];b=np.array([[int(s['boneIndex[%d]'%k]) for k in range(4)] for s in r['skin']],'i4')[used]
        M['w']=wr(w.astype('<f4'));M['b']=wr(b.astype('<i4'))
        M['bp']=[]
        for m in r['bp']:
            A=np.array(m).reshape(4,4);F=np.diag([1,1,-1,1]);M['bp'].append((F@A@F)[:3].reshape(-1).tolist())
    MESH[key]=M;return key
# ---------- sprites
SPR={}
def sprite(ref):
    g=(ref or {}).get('guid');p=G.get(g)
    if not p: return None
    key=os.path.basename(p)[:-6]+'|'+g[:6]
    if key in SPR: return key
    t=open(p).read();y=yaml.load(re.split(r'^--- .*\n',t,flags=re.M)[1],getattr(yaml,'CBaseLoader',yaml.BaseLoader))['Sprite'];rd=y['m_RD']
    v=np.array([[float(a['pos'][c]) for c in 'xyz'] for a in rd['vertices']],'f4')
    ix=rd['indices'];ix=np.frombuffer(bytes.fromhex(ix),'<u2').astype('<i4') if isinstance(ix,str) else np.array(ix,'i4')
    tn=tex(rd['texture']);W,H=Image.open(G[rd['texture']['guid']]).size;ut=rd['uvTransform'];k=float(y['m_PixelsToUnits'])
    u=(v[:,0]*float(ut['x'])+float(ut['y']))/W;w=(v[:,1]*float(ut['z'])+float(ut['w']))/H
    v[:,2]=0;rc=y['m_Rect']
    SPR[key]=dict(tex=tn,n=len(v),v=wr(v.astype('<f4')),uv=wr(np.stack([u,1-w],1).astype('<f4')),i=wr(ix.astype('<i4')),sz=[float(rc['width'])/k,float(rc['height'])/k]);return key
# ---------- flipbooks
BOOK={}
def book(name,frs,fps,texs):
    if name in BOOK: return name
    F=[];lo=np.array([1e9,1e9]);hi=-lo;cache={}
    for V,U,C,P,I,MU,MR in frs:
        if not V: F.append([]);continue
        v=np.array(V,'f4');lo=np.minimum(lo,v.min(0));hi=np.maximum(hi,v.max(0))
        v=np.concatenate([v,np.array(P,'f4')[:,None]],1).astype('<f4');key=(v.tobytes(),tuple(map(tuple,C)))
        if key in cache: F.append(cache[key]);continue
        f=[len(V),wr(v),wr(np.array(U,'<f4')),wr(np.array(I,'<i4'))];c=np.array(C,'<f4')
        f.append(wr(c) if (c<.9999).any() else 0)
        f+= [wr(np.array(MU,'<f4')),wr(np.array(MR,'<f4'))] if MU else [0,0]
        cache[key]=f;F.append(f)
    BOOK[name]=dict(fps=fps,tex=texs,f=F,aabb=[lo.tolist(),hi.tolist()]);return name
TBN={os.path.basename(p)[:-4]:g for g,p in G.items() if p.endswith('.png')}
def gafbook(ref,st):
    p=G[ref['guid']];name=os.path.basename(p)[:-6]
    if name in BOOK: return name
    raw=bytes.fromhex(re.search(r'm_AssetData: (\w+)',open(p).read())[1]);A=gaf.parse(raw);T=A['tl'][0]
    if not T['atl']: T=[t for t in A['tl'].values() if t['atl']][0]
    at=min(T['atl'],key=lambda a:abs(a['scale']-st['m_Scale']));ids=sorted(at['src']);texs=[];dim={}
    for i in ids:
        n=at['src'][i][0][0].replace('.png','')
        if n not in TBN: print('NO TEX',name,n);continue
        texs.append(tex({'guid':TBN[n]}));dim[i]=Image.open(G[TBN[n]]).size
    ppu=st['m_PixelsPerUnit'];num=ppu/st['m_Scale'];ob=T['ob'];mk=T['mk'];cur={};frs=[];n=T['n'];fm={f:o for f,o in T['fr']}
    def quad(el,m):
        sx,sy=el['s'][0]*ppu,el['s'][1]*ppu;px,py=el['p'];l,t=-px/sx,py/sy;gw,gh=(el['h'],el['w']) if el['rot'] else (el['w'],el['h']);r,b=l+gw/sx,t-gh/sy
        a,bb,c,d,tx,ty=m;f=lambda x,y:(a*x-c*y+tx/num,-bb*x+d*y-ty/num);W,H=dim[el['a']];u0,v0=el['o'][0]/W,el['o'][1]/H;u1,v1=u0+el['w']/W,v0+el['h']/H
        return [f(l,b),f(l,t),f(r,t),f(r,b)],([(u0,v0),(u1,v0),(u1,v1),(u0,v1)] if el['rot'] else [(u0,v1),(u0,v0),(u1,v0),(u1,v1)])
    for fr in range(1,n+1):
        for o in fm.get(fr) or []: cur[o['id']]=o
        V=[];U=[];C=[];P=[];I=[];MU=[];MR=[];hasm=any('mask' in o for o in cur.values())
        for o in sorted(cur.values(),key=lambda o:o['z']):
            if o['al']<=0 or o['id'] in mk or o['id'] not in ob: continue
            el=at['el'].get(ob[o['id']][0])
            if not el: continue
            q,u=quad(el,o['m']);k=len(V);V+=q;U+=u;ct=o.get('ct');c=[1,1,1,o['al']]
            if ct: c=[ct[1],ct[3],ct[5],o['al']]
            C+=[c]*4;P+=[ids.index(el['a'])]*4;I+=[k,k+1,k+2,k,k+2,k+3]
            if hasm:
                mo=cur.get(o.get('mask'));me=at['el'].get(mk[o['mask']][0]) if mo and o['mask'] in mk else None
                if me:
                    mq,mu=quad(dict(me,rot=0),mo['m']) if not me['rot'] else quad(me,mo['m']);rotm=me['rot'];B=np.array(mq[1]);X=np.array(mq[2])-B;Y=np.array(mq[0])-B;M=np.array([X,Y]).T
                    if abs(np.linalg.det(M))<1e-12: MU+=[(-9,-9)]*4;MR+=[(0,0,0,ids.index(me['a']))]*4;continue
                    Mi=np.linalg.inv(M);u0,v0=mu[1];du,dv=mu[2][0]-u0,mu[0][1]-v0
                    if rotm: u0,v0=mu[0];du,dv=mu[1][0]-u0,mu[3][1]-v0
                    for pt in q: s=Mi@(np.array(pt)-B);MU.append((float(1-s[1]),float(s[0])) if rotm else (float(s[0]),float(s[1])))
                    MR+=[(u0,v0,du,dv)]*4
                else: MU+=[(0,0)]*4;MR+=[(0,0,0,0)]*4
        frs.append((V,U,C,P,I,MU if hasm else None,MR if hasm else None))
    print('gaf',name,n,'tex',texs,flush=True)
    return book(name,frs,st['m_TargetFPS'] or 24,texs)
def spinebook(ref,an):
    a=list(load(G[ref['guid']]).values())[0][1];ats=list(load(G[a['atlasAssets'][0]['guid']]).values())[0][1];atl,pn=spine.atlas(open(G[ats['atlasFile']['guid']]).read())
    j=json.load(open(G[a['skeletonJSON']['guid']]));name='sp_'+os.path.basename(G[ref['guid']])[:-6]+'_'+str(an)
    if name in BOOK: return name
    tx=[]
    for m in ats['materials']: mm=MATS[mat(m)];tx.append(mm['tex']['_MainTex'][0])
    fr,fps=spine.bake(j,atl,an,30,a['scale']);print('spine',name,len(fr),flush=True)
    return book(name,[f+(None,None) for f in fr],fps,tx)
# ---------- animation
CLIP={}
def curve(c,comp):
    ks=c['m_Curve'];T=[k['time'] for k in ks]
    g=lambda o,x:float(str(o[x] if x else o).replace('Infinity','inf'))
    return T,[(g(k['value'],comp),g(k['inSlope'],comp),g(k['outSlope'],comp)) for k in ks]
def ev(T,K,t):
    if t<=T[0]: return K[0][0]
    if t>=T[-1]: return K[-1][0]
    i=np.searchsorted(T,t,'right')-1;h=T[i+1]-T[i];a,b=K[i],K[i+1]
    if not(math.isfinite(a[2]) and math.isfinite(b[1])): return a[0]
    u=(t-T[i])/h;return (2*u**3-3*u*u+1)*a[0]+(u**3-2*u*u+u)*h*a[2]+(-2*u**3+3*u*u)*b[0]+(u**3-u*u)*h*b[1]
def clip(ref):
    p=G.get((ref or {}).get('guid'))
    if not p: return None
    name=os.path.basename(p)[:-5]
    if name in CLIP: return name
    y=cached(p);y=list(y.values())[0][1];s=y['m_AnimationClipSettings'];t0,t1=s['m_StartTime'],s['m_StopTime']
    for kk in('m_RotationCurves','m_PositionCurves','m_ScaleCurves','m_EulerCurves','m_FloatCurves'):
        for x in y.get(kk) or []: t1=max(t1,0 if t1>0 else x['curve']['m_Curve'][-1]['time'])
    L=max(t1-t0,1e-3);fps=30 if L<60 else 20;N=max(2,int(round(L*fps))+1);ts=np.linspace(t0,t1,N);tr=[]
    def smp(c,cs): 
        P=[curve(c,x) for x in cs];return np.array([[ev(T,K,t) for T,K in P] for t in ts])
    def red(a,eps):
        if np.ptp(a,0).max()<eps: return [0]
        keep=[0];i=0
        while i<N-1:
            j=min(i+1,N-1);step=1
            while j+1<N and j-i<40:
                u=((np.arange(i,j+2)-i)/(j+1-i))[:,None]
                if np.abs(a[i]+(a[j+1]-a[i])*u-a[i:j+2]).max()>eps: break
                j+=1
            keep.append(j);i=j
        return keep
    def add(kind,path,a,eps,extra=None):
        k=red(a,eps);tr.append([kind,path or '',wr((ts[k]-t0).astype('<f4')),wr(a[k].astype('<f4')),len(k),extra])
    for x in y['m_RotationCurves'] or []:
        a=smp(x['curve'],'xyzw')*[-1,-1,1,1];a/=np.maximum(np.linalg.norm(a,axis=1,keepdims=True),1e-9)
        for i in range(1,N):
            if (a[i]*a[i-1]).sum()<0:a[i]*=-1
        add('r',x['path'],a,.0006)
    for x in y['m_EulerCurves'] or []:
        e=np.radians(smp(x['curve'],'xyz'));q=[]
        for ex,ey,ez in e:
            cx,sx,cy,sy,cz,sz=math.cos(ex/2),math.sin(ex/2),math.cos(ey/2),math.sin(ey/2),math.cos(ez/2),math.sin(ez/2)
            q.append((-(cy*sx*cz+sy*cx*sz),-(sy*cx*cz-cy*sx*sz),cy*cx*sz-sy*sx*cz,cy*cx*cz+sy*sx*sz))
        a=np.array(q)
        for i in range(1,N):
            if (a[i]*a[i-1]).sum()<0:a[i]*=-1
        add('r',x['path'],a,.0006)
    for x in y['m_PositionCurves'] or []: add('p',x['path'],smp(x['curve'],'xyz')*[1,1,-1],.0008)
    for x in y['m_ScaleCurves'] or []: add('s',x['path'],smp(x['curve'],'xyz'),.0008)
    grp={}
    for x in y['m_FloatCurves'] or []:
        a=x['attribute'];cid=x['classID'];sc=os.path.basename(G.get((x.get('script')or{}).get('guid'),'')).replace('.cs','')
        b,ch=(a.rsplit('.',1)+[None])[:2] if a[-2:] in('.r','.g','.b','.a') else (a,None);grp.setdefault((x['path'],b,cid,sc),{})[ch]=x['curve']
    for (pa,b,cid,sc),cs in grp.items():
        if None in cs: add('f',pa,smp(cs[None],['']),.002,[b,cid,sc])
        else:
            a=np.ones((N,4));has=[]
            for i,ch in enumerate('rgba'):
                if ch in cs: a[:,i]=smp(cs[ch],[''])[:,0];has.append(ch)
            add('c',pa,a,.003,[b,cid,sc,''.join(has)])
    for x in y['m_PPtrCurves'] or []:
        if x['attribute']=='m_Sprite': tr.append(['sp',x['path'] or '',[k['time']-t0 for k in x['curve']],[sprite(k['value']) for k in x['curve']],0,None])
    CLIP[name]=dict(len=L,loop=s['m_LoopTime'],tr=tr,ev=[[e['time']-t0,e['functionName'],e['floatParameter'],e['intParameter']] for e in y['m_Events'] or []]);return name
CTRL={}
def ctrl(ref):
    p=G.get((ref or {}).get('guid'))
    if not p: return None
    name=os.path.basename(p)[:-11]
    if name in CTRL: return name
    c=load(p);root=[v for k,v in c.values() if k=='AnimatorController'][0];Ls=[]
    for ly in root['m_AnimatorLayers']:
        sm=c[ly['m_StateMachine']['fileID']][1];st=[]
        for cs in sm['m_ChildStates']:
            i=cs['m_State']['fileID'];s=c[i][1];tr=[]
            for t in s['m_Transitions']:
                T=c[t['fileID']][1]
                if T['m_DstState']['fileID'] in c: tr.append(dict(to=T['m_DstState']['fileID'],exit=T['m_ExitTime'] if T['m_HasExitTime'] else -1,dur=T['m_TransitionDuration'],fixed=T.get('m_HasFixedDuration',0),cond=[[q['m_ConditionEvent'],q['m_ConditionMode']] for q in T['m_Conditions']]))
            st.append(dict(id=i,name=s['m_Name'],clip=clip(s['m_Motion']),speed=s['m_Speed'],tr=tr))
        Ls.append(dict(st=st,d=sm['m_DefaultState']['fileID'],add=ly['m_BlendingMode'],w=ly['m_DefaultWeight']))
    CTRL[name]=Ls;return name
# ---------- scene graph
SKIP={'GvrEye','GvrHead','GvrPostRender','GvrPreRender','GvrReticle','GvrViewer','StereoController','SetGvrRenderScale','GazeInputModule','GvrAudioListener','FPSCounter','GAFBakedObjectsManager','AtlasAsset'}
def conv(v,d):
    if isinstance(v,dict):
        if 'fileID' in v:
            f=v['fileID']
            if not f: return None
            p=G.get(v.get('guid'))
            if 'guid' in v:
                if p is None: return None
                e=p.rsplit('.',1)[1]
                if e=='mat': return {'$m':mat(v)}
                if '/Sprite/' in p: return {'$s':sprite(v)}
                if e=='png': return {'$t':tex(v)}
                if e=='prefab': return {'$p':prefab(v)}
                if e=='shader': return {'$sh':shader(v)}
                return None
            return {'$r':f} if f in d else None
        k=set(v)-{'serializedVersion'}
        if k=={'x','y','z'}: return {'$v':[v['x'],v['y'],v['z']]}
        if k=={'r','g','b','a'}: return {'$c':[v['r'],v['g'],v['b'],v['a']]}
        return {a:conv(b,d) for a,b in v.items()}
    if isinstance(v,list): return [conv(x,d) for x in v]
    return v
def graph(d):
    gos=[];comps=[]
    ren={}
    for i,(k,v) in d.items():
        if k in('Transform','RectTransform'):
            go=d[v['m_GameObject']['fileID']][1];pos=v['m_LocalPosition']
            gos.append(dict(id=v['m_GameObject']['fileID'],t=i,name=str(go['m_Name']),on=go['m_IsActive'],p=v3(pos),q=qt(v['m_LocalRotation']),s=[v['m_LocalScale'][c] for c in 'xyz'],par=v['m_Father']['fileID'],ord=v.get('m_RootOrder',0),ch=[c['fileID'] for c in v['m_Children']]))
            if k=='RectTransform': gos[-1]['rect']=[v['m_SizeDelta']['x'],v['m_SizeDelta']['y']]
            co=[]
            for c in go['m_Component']:
                cid=list(c.values())[0]['fileID'];ck,cv=d[cid];o=dict(id=cid,k=ck,on=cv.get('m_Enabled',1))
                if ck in('MeshRenderer','SkinnedMeshRenderer'):
                    o['mats']=[mat(m) for m in cv['m_Materials']];o['ord']=cv['m_SortingOrder']
                    sb=cv.get('m_SubsetIndices');mf=[d[list(x.values())[0]['fileID']][1] for x in go['m_Component'] if d[list(x.values())[0]['fileID']][0]=='MeshFilter']
                    if isinstance(sb,(str,int)) and str(sb) not in('None',''):
                        h=str(sb);sb=[struct.unpack('<I',bytes.fromhex(h[a:a+8]))[0] for a in range(0,len(h),8)]
                    if ck=='SkinnedMeshRenderer': o['mesh']=mesh(cv['m_Mesh']);o['bones']=[b['fileID'] for b in cv['m_Bones']]
                    elif mf: o['mesh']=mesh(mf[0]['m_Mesh'],sb or None);o['static']=1 if sb and o['mesh'] and 'Combined' in o['mesh'] else 0
                elif ck=='SpriteRenderer': o['sp']=sprite(cv['m_Sprite']);o['c']=[cv['m_Color'][x] for x in 'rgba'];o['mat']=mat(cv['m_Materials'][0]);o['ord']=cv['m_SortingOrder'];o['flip']=[cv.get('m_FlipX',0),cv.get('m_FlipY',0)]
                elif ck=='Animator': o['ctrl']=ctrl(cv['m_Controller'])
                elif ck=='MonoBehaviour':
                    sc=os.path.basename(G.get(cv['m_Script'].get('guid'),''))[:-3]
                    if not sc and 'm_Sprite' in cv: o['k']='Image';o['sp']=sprite(cv['m_Sprite']);o['c']=[cv['m_Color'][x] for x in 'rgba']
                    elif not sc or sc in SKIP: continue
                    elif sc in('GAFBakedMovieClip','GAFBakedAnimator'): o['k']='Clip';o['book']=gafbook(cv['m_GAFAsset'],cv['m_Settings']);o['auto']=cv['m_Settings']['m_PlayAutomatically'];o['wrap']=cv['m_Settings']['m_WrapMode'];o['po']=[cv['m_Settings']['m_PivotOffset']['x'],cv['m_Settings']['m_PivotOffset']['y']]
                    elif sc=='SkeletonAnimation': o['k']='Spine';o['book']=spinebook(cv['skeletonDataAsset'],cv['_animationName']);o['loop']=cv['loop'];o['ts']=cv['timeScale']
                    else: o['k']=sc;o['f']={a:conv(b,d) for a,b in cv.items() if not a.startswith('m_') or sc=='HorseDemonGazeTrigger' and a in('m_splineMove','m_renderer') or sc=='MediaPlayer'}
                elif ck in('MeshFilter','CanvasRenderer','GUILayer','FlareLayer','AudioListener','Canvas','CanvasGroup','ParticleSystem','AudioSource','Camera','ParticleSystemRenderer'): 
                    if ck not in('AudioSource','Camera','CanvasGroup','ParticleSystem'): continue
                    if ck=='Camera': o['bg']=[cv['m_BackGroundColor'][x] for x in 'rgba']
                co.append(o)
            gos[-1]['c']=co
    return gos
PRE={}
def prefab(ref):
    p=G[ref['guid']];n=os.path.basename(p)[:-7]
    if n not in PRE: PRE[n]=None;PRE[n]=graph(load(p))
    return n
gos=graph(S)
rs=[v for k,v in S.values() if k=='RenderSettings'][0]
tl=open(R+'Resources/Final Sync Adjust.bytes','rb').read();o=0;be=[];te=[]
for i in range(525): be.append(list(struct.unpack_from('<di',tl,o)));o+=12
for i in range(40): te.append(list(struct.unpack_from('<dii',tl,o)));o+=16
gu=np.frombuffer(tl,'<f4',21600,o)
cubes={}
for p in glob.glob(R+'Cubemap/*'): 
    if not p.endswith('.meta'): cubes[os.path.basename(p)]=os.path.getsize(p)
BIN.flush()
json.dump(dict(gos=gos,mats=MATS,mesh=MESH,spr=SPR,book=BOOK,clip=CLIP,ctrl=CTRL,pre=PRE,basic=be,trig=te,guitar=wr(gu),sky=mat(rs['m_SkyboxMaterial'])),open(D+'scene.json','w'),separators=(',',':'))
BIN.close()
print('gos',len(gos),'mats',len(MATS),'mesh',len(MESH),'spr',len(SPR),'book',len(BOOK),'clip',len(CLIP),'ctrl',len(CTRL),'tex',len(TEX),'pre',list(PRE),'cubes',cubes)
print(os.path.getsize(D+'geo.bin')/1e6,os.path.getsize(D+'scene.json')/1e6)
print(be[:6],te[:8]);print([t for t in be if t[1]==0])
print(collections.Counter(c['k'] for g in gos for c in g['c']).most_common(99))

# the cubemaps are loaded as separate faces (tools/media.py), not as plain textures
for p,n in TEX.items():
    if '/Cubemap/' in p and os.path.exists(OUT+'tex/'+n+'.png'): os.remove(OUT+'tex/'+n+'.png')
