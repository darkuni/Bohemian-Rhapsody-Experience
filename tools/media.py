"""Skybox faces, videos and head-tracked audio stems.
usage: media.py <ExportedProject/Assets> <obb assets folder with the .mp4 files> <folder with the 3 decoded .wav clips>"""
import os,subprocess,sys,wave
import numpy as np
from PIL import Image
A,V,W=sys.argv[1:4];O=os.path.abspath(os.path.join(os.path.dirname(__file__),'..'))
for d in('cube','media'): os.makedirs(O+'/'+d,exist_ok=True)
for f,n in(('Enosis_Act1_MASTER_Final','act1'),('act5_skybox','act5'),('act2_new1','act2')):
    i=Image.open(f'{A}/Cubemap/{f}.png').convert('RGB')
    for k in range(6): i.crop((0,k*1024,1024,k*1024+1024)).save(f'{O}/cube/{n}_{k}.webp',quality=94)
for f in('Act4-BackgroundTile','Act4 Final Panel','FreddieGram'):
    subprocess.run(['ffmpeg','-y','-v','error','-i',f'{V}/{f}.mp4','-c:v','libtheora','-q:v','9','-g','24','-an',f"{O}/media/{f.replace(' ','_')}.ogv"],check=True)
def rd(p):
    w=wave.open(p);b=np.frombuffer(w.readframes(w.getnframes()),'<i2').reshape(-1,w.getnchannels());return b.astype('f4')/32768,w.getframerate()
a,r=rd(W+'/output_1-2.wav');b,_=rd(W+'/output_3-4.wav');n=min(len(a),len(b));w,y,z,x=np.concatenate([a[:n],b[:n]],1).T   # AmbiX order
def out(name,l,rr):
    s=(np.clip(np.stack([l,rr],1),-1,1)*32767).astype('<i2').tobytes()
    subprocess.run(['ffmpeg','-y','-v','error','-f','s16le','-ar',str(r),'-ac','2','-i','-','-c:a','libvorbis','-q:a','5',f'{O}/media/{name}.ogg'],input=s,check=True)
out('w',w,w)
for k,c in(('x',x),('y',y),('z',z)): out(k+'_mp',c,c);out(k+'_mn',-c,-c);out(k+'_sp',c,-c);out(k+'_sn',-c,c)
