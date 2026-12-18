# Cuts the original opening screens (logos, title, trivia, headphones, crest) out of the AssetRipper export.
# BR_ASSETS=<ExportedProject/Assets/>  python3 intro.py <godot project>
import os,re,sys,glob
from PIL import Image
A=os.environ['BR_ASSETS'].rstrip('/')+'/';O=sys.argv[1]+'/intro';os.makedirs(O,exist_ok=True)
G={}
for m in glob.glob(A+'Texture2D/*.meta'): G[re.search(r'guid: (\w+)',open(m).read())[1]]=m[:-5]
N={'google':'GPlay Logo','enosis':'Splash_Enosis','experiment':'Intro A_0','headphones':'Intro B_0','crest':'Queen Emblem'}
for k in 'ABC':
    for i in (0,1): N['trivia_%s%d'%(k,i)]='Trivia %s_%d'%(k,i)
for f in glob.glob(A+'Sprite/IntroCards*.asset'): N[os.path.basename(f)[:-6]]=os.path.basename(f)[:-6]
for o,n in N.items():
    s=open(A+'Sprite/'+n+'.asset').read();t=G[re.search(r'texture: \{fileID: \d+, guid: (\w+)',s)[1]]
    r=[float(x) for x in re.search(r'm_Rect:\s+serializedVersion: \d+\s+x: (\S+)\s+y: (\S+)\s+width: (\S+)\s+height: (\S+)',s).groups()]
    i=Image.open(t).convert('RGBA');q=(round(r[0]),round(i.height-r[1]-r[3]),round(r[0]+r[2]),round(i.height-r[1]));c=i.crop(q)
    print(o,os.path.basename(t),i.size,q,c.size,'alpha',c.getextrema()[3]);c.save(O+'/'+o+'.png')
