import re,yaml,os,pickle,sys
R=os.environ['BR_ASSETS'].rstrip('/')+'/'   # AssetRipper's ExportedProject/Assets
CACHE=os.environ.get('BR_CACHE','/tmp/br_cache');os.makedirs(CACHE,exist_ok=True)
L=getattr(yaml,'CSafeLoader',yaml.SafeLoader)
def load(p):
    t=open(p,encoding='utf8').read();out={};t=re.sub(r'(m_SubsetIndices|m_AssetData|m_BoneNameHashes): (\w+)',r"\1: '\2'",t)
    for part in re.split(r'^--- ',t,flags=re.M)[1:]:
        h,b=part.split('\n',1);m=re.match(r'!u!(\d+) &(-?\d+)',h)
        d=yaml.load(b,L)
        if d: k=next(iter(d));out[int(m[2])]=(k,d[k])
    return out
def cached(p):
    c=CACHE+'/'+re.sub(r'\W','_',p[len(R):])+'.pkl'
    if os.path.exists(c): return pickle.load(open(c,'rb'))
    d=load(p);pickle.dump(d,open(c,'wb'));return d
def guids():
    g={}
    for r,_,fs in os.walk(R):
        for f in fs:
            if f.endswith('.meta'):
                m=re.search(r'guid: (\w+)',open(os.path.join(r,f),errors='ignore').read(600))
                if m: g[m[1]]=os.path.join(r,f[:-5])
    return g
