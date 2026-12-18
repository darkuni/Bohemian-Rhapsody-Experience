class_name Comps
class C extends RefCounted:
	var kind:=""; var go:GO; var w; var f:={}; var id:=0
	var started:=false; var upd:=false
	var enabled:=true: set=_en
	var _act:=false
	func _en(b):
		if enabled==b: return
		enabled=b; live_changed(go.live if go else false)
	func live_changed(l:bool):
		var a:bool=l and enabled
		if a==_act: return
		_act=a; if w: w.listd=true
		if a: on_en()
		else: on_dis()
	func awake(): pass
	func on_en(): pass
	func on_dis(): pass
	func start(): pass
	func update(_dt): pass
	func gz(): pass       # gaze enter
	func gx(): pass       # gaze exit
	func ev(_t): pass     # timeline track
	func trg(_t): pass     # timeline trigger
	func on(a,b=null): return a
static func col(c,a=-1.0)->Color: return c
static func rr(a:float,b:float)->float: return randf_range(a,b)
static func sph()->Vector3:
	var v:=Vector3(randfn(0,1),randfn(0,1),randfn(0,1)); return v.normalized()*pow(randf(),1.0/3.0)

class R extends C:
	var mi:MeshInstance3D; var ord:=0; var mats:Array=[]; var own:=false
	var skel:RID; var bones:Array=[]; var bp:Array=[]; var sp=null
	func _en(b): super._en(b); if mi: mi.visible=b
	func setmats(a:Array):
		mats=a; apply_mats()
	func apply_mats():
		if not mi or not mi.mesh: return
		for i in mi.mesh.get_surface_count():
			if mats.size() and mats[mini(i,mats.size()-1)]: mi.set_surface_override_material(i,mats[mini(i,mats.size()-1)].get_mat(ord))
	func shared()->UMat: return mats[0] if mats.size() else null
	func material()->UMat:
		if not own and mats.size() and mats[0]: own=true; mats=mats.duplicate(); mats[0]=mats[0].inst(w); apply_mats()
		return shared()
	func set_mat(m:UMat): own=false; mats=[m]; apply_mats()
	var color:Color=Color.WHITE: set=_cl
	func _cl(c): color=c; if mats.size() and mats[0]: mats[0].setp("col",c)
	func sprite(k):
		if k==null or k==sp: return
		sp=k; mi.mesh=w.spr_mesh(k); mats[0].setp("tex",w.tex(w.d.spr[k].tex)); apply_mats()
	func skin():
		for i in bones.size(): RenderingServer.skeleton_bone_set_transform(skel,i,bones[i].global_transform*bp[i])

class Book extends C:   # GAF clips and Spine
	var b:={}; var t:=0.0; var fr:=0; var playing:=false; var loop:=true; var last:=-1; var ts:=1.0; var r:R; var am:ArrayMesh; var spine:=false; var auto:=false; var po:=Vector3.ZERO
	func setup():
		r=go.rend(); am=ArrayMesh.new(); r.mi.mesh=am; r.mi.top_level=false; r.mi.transform=Transform3D(Basis.IDENTITY,po)
		var a=b.aabb; r.mi.custom_aabb=AABB(Vector3(a[0][0],a[0][1],-.05),Vector3(a[1][0]-a[0][0],a[1][1]-a[0][1],.1))
		if r.mats.is_empty() or r.mats[0]==null or not spine:
			var m:=UMat.new(); m.kind="book"; m.name=kind; r.mats=[m]
		if b.tex.size()>0: r.mats[0].setp("tex",w.tex(b.tex[0]))
		if b.tex.size()>1: r.mats[0].setp("tex1",w.tex(b.tex[1]))
		if spine: r.mats[0].setp("pma",true); playing=true
		r.mi.material_override=r.mats[0].get_mat(r.ord)
	func on_en(): if auto or spine: playing=true
	func n()->int: return b.f.size()
	func isPlaying()->bool: return playing
	func play(): playing=true
	func stop(): playing=false; t=0; fr=0
	func goto(i): t=maxf(0,(i-1)/b.fps); fr=maxi(0,i-1); playing=true
	var frame:int: get=_fr
	func _fr(): return fr+1
	func duration()->float: return n()/float(b.fps)
	func adv(dt):
		if playing:
			t+=dt*ts; var i:=int(t*b.fps)
			if i>=n():
				if loop: t=fmod(t,duration()); i=mini(int(t*b.fps),n()-1)
				else: i=n()-1; playing=false
			fr=i
		if fr!=last and r.enabled: last=fr; draw(b.f[fr])
	func draw(q):
		am.clear_surfaces()
		if q.size()==0: return
		var a:=[]; a.resize(Mesh.ARRAY_MAX); var g:PackedByteArray=w.geo
		a[Mesh.ARRAY_VERTEX]=g.slice(q[1][0],q[1][0]+q[1][1]).to_vector3_array()
		a[Mesh.ARRAY_TEX_UV]=g.slice(q[2][0],q[2][0]+q[2][1]).to_vector2_array()
		a[Mesh.ARRAY_INDEX]=g.slice(q[3][0],q[3][0]+q[3][1]).to_int32_array()
		if q[4] is Array: a[Mesh.ARRAY_COLOR]=g.slice(q[4][0],q[4][0]+q[4][1]).to_color_array()
		var fl:=0
		if q[5] is Array:
			a[Mesh.ARRAY_TEX_UV2]=g.slice(q[5][0],q[5][0]+q[5][1]).to_vector2_array()
			a[Mesh.ARRAY_CUSTOM0]=g.slice(q[6][0],q[6][0]+q[6][1]).to_float32_array(); fl=Mesh.ARRAY_CUSTOM_RGBA_FLOAT<<Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a,[],{},fl)

class Anim extends C:
	var setup_later; var ls:=[]; var trig:={}; var speed:=1.0; var bind:={}
	func setup(ctrl):
		for l in ctrl:
			var m:={}
			for s in l.st: m[int(s.id)]=s
			ls.append({m=m,d=int(l.d),cur=int(l.d),t=0.0,prev=0,pt=0.0,bl=1.0,bd=0.0,w=l.w if ls.size() else 1.0,add=int(l.get("add",0))})
	func on_en():
		for l in ls: l.cur=l.d; l.t=0.0; l.prev=0; l.bl=1.0
	func set_trigger(n): trig[n]=true
	func set_bool(n,b):
		if b: trig["b:"+n]=true
		else: trig.erase("b:"+n)
	func play(n:String,nt:float):
		for l in ls:
			for i in l.m:
				if l.m[i].name==n: l.cur=i; l.prev=0; l.bl=1.0; l.t=nt*clen(l.m[i]); return
	func clen(s)->float: return w.d.clip[s.clip].len if s.clip!=null else 1.0
	func adv(dt):
		dt*=speed
		for l in ls:
			var s=l.m.get(l.cur)
			if s==null or l.w<=0: continue
			var L:=clen(s); var t0:float=l.t; l.t+=dt*s.speed
			if s.clip!=null:
				for e in w.d.clip[s.clip].ev:
					var hit:bool=e[0]>=t0 and e[0]<l.t
					if hit or (t0==0.0 and e[0]==0.0 and dt>0): w.anim_event(go,e)
			if not go.live: return
			if l.prev!=0:
				l.pt+=dt*l.m[l.prev].speed; l.bl+=dt/maxf(l.bd,.0001)
				if l.bl>=1: l.bl=1.0; l.prev=0
			for T in s.tr:
				var ok:=true
				if T.exit>=0 and absf(l.t)/L<(T.exit if T.exit>0 else 1.0): ok=false   # Unity: exit 0 = end of the first loop
				for c in T.cond:
					if c[1]==1 and not(trig.has(c[0]) or trig.has("b:"+c[0])): ok=false
					if c[1]==2 and trig.has("b:"+c[0]): ok=false
				if ok and l.prev==0:
					for c in T.cond: trig.erase(c[0])
					l.prev=l.cur; l.pt=l.t; l.cur=int(T.to); l.t=0.0; l.bl=0.0; l.bd=T.dur if T.fixed else T.dur*L; break
			var A=null
			if l.prev!=0 and l.m[l.prev].clip!=null: A=l.m[l.prev]
			s=l.m[l.cur]
			if l.add and s.clip!=null: addl(s.clip,l.t); continue
			if s.clip!=null:
				if A!=null and l.bl<1: samp(A.clip,l.pt,1.0)
				samp(s.clip,l.t,l.bl if l.bl<1 else 1.0)
			elif A!=null: samp(A.clip,l.pt,1.0)
	func samp(cn:String,t:float,wt:float):
		var c=w.clip(cn); var an:Animation=c.a
		if not bind.has(cn):
			var B:=[]
			for q in c.tr:
				var g:GO=go.at(q[1]); B.append(tgt(g,q) if g else null)
			bind[cn]=B
		var b=bind[cn]
		if c.loop: t=fposmod(t,an.length)
		elif t<0: t=maxf(0.0,an.length+t)
		else: t=minf(t,an.length)
		for i in b.size():
			var g=b[i]
			if g==null: continue
			match c.k[i]:
				0: g.lp=an.position_track_interpolate(i,t) if wt>=1 else g.lp.lerp(an.position_track_interpolate(i,t),wt)
				1: g.lq=an.rotation_track_interpolate(i,t) if wt>=1 else g.lq.slerp(an.rotation_track_interpolate(i,t),wt)
				2: g.ls=an.scale_track_interpolate(i,t) if wt>=1 else g.ls.lerp(an.scale_track_interpolate(i,t),wt)
				_: g.call(an.value_track_interpolate(i,t),wt)
	func addl(cn:String,t:float):
		var c=w.clip(cn); var an:Animation=c.a; t=fposmod(t,an.length)
		for i in c.k.size():
			var g:GO=go.at(c.tr[i][1])
			if g==null: continue
			if c.k[i]==0: g.lp+=an.position_track_interpolate(i,t)-an.position_track_interpolate(i,0)
			elif c.k[i]==1: g.lq=g.lq*(an.rotation_track_interpolate(i,0).inverse()*an.rotation_track_interpolate(i,t))
	func tgt(g:GO,q):
		if q[0] in ["p","r","s"]: return g
		if q[0]=="sp": var r=g.rend(); return func(v,_x): if r: r.sprite(v)
		var e=q[5]
		if q[0]=="c":
			var r=g.rend(); if r==null: return null
			var ch:String=e[3]
			var mx:=func(o:Color,v:Color,x:float)->Color:
				for k in ch:
					var j:="rgba".find(k); o[j]=lerpf(o[j],v[j],x)
				return o
			if e[0]=="m_Color": return func(v,x): r.color=mx.call(r.color,v,x)
			if e[0]=="material._Color": return func(v,x): var m=r.material(); if m: m.color=mx.call(m.color,v,x)
			return null
		match e[0]:
			"m_Enabled":
				var c=g.rend() if e[2]=="" else g.comp(e[2] if e[2]!="SkeletonAnimation" else "Spine"); return func(v,_x): if c: c.enabled=v>.5
			"m_IsActive": return func(v,_x): g.set_active(v>.5)
			"material._Blending": var r2=g.rend(); return func(v,_x): if r2: r2.material().setp("blending",v)
			"rotationSpeed": var c2=g.comp("Rotate"); return func(v,_x): if c2: c2.f.rotationSpeed=v
		return null

class Rotate extends C:
	func update(dt):
		var a:Vector3=f.rotationAxis; a=Vector3(-a.x,-a.y,a.z)
		if a.length_squared()>0: go.lq=(go.lq*Quaternion(a.normalized(),deg_to_rad(f.rotationSpeed*dt))).normalized()
class UserBillboard extends C:
	func update(_d):
		var p:=go.gpos(); var c:Vector3=w.campos(); go.look(p+(p-c) if f.flip else c)
class CameraReset extends C:
	func RecenterCamera(): w.recenter()
class GazeBasedTrigger extends C:
	var dir:Vector3; var cd:=0.0; var ent:=false
	func start(): dir=(go.gpos()-w.campos()).normalized()
	func update(dt):
		cd=maxf(0,cd-dt)
		if cd>0: return
		if not f.directionIsStatic: dir=(go.gpos()-w.campos()).normalized()
		var a:=rad_to_deg(dir.angle_to(w.look))
		if not ent and a<f.range:
			ent=true; cd=1.0
			for c in go.comps.duplicate(): c.gz()
		elif ent and a>f.range:
			ent=false
			for c in go.comps.duplicate(): c.gx()
static func gbt(c): var g=c.go.comp("GazeBasedTrigger"); if g: g.enabled=false
class splineMove extends C:
	var pts:PackedVector3Array; var tab:=[]; var L:=0.0; var s:=0.0; var mv:=false; var wp:=[]; var rev:=false; var tomv:=false
	func start(): init()
	func init():
		if wp.is_empty() and f.pathContainer:
			for t in f.pathContainer.f.waypoints: wp.append(t.gpos())
	func StartMove(): init(); tomv=f.moveToPath; go_(([go.gpos()]+[wp[0]]) if tomv else wp.duplicate())
	func Stop(): mv=false
	func go_(p:Array):
		if p.size()<2: return
		tab=[]; L=0; s=0; mv=true
		for i in p.size()-1:
			var a=p[i-1] if i>0 else p[0]*2-p[1]; var d=p[i+2] if i+2<p.size() else p[i+1]*2-p[i]
			for k in 20:
				var q:Vector3=p[i].cubic_interpolate(p[i+1],a,d,k/20.0)
				if tab.size(): L+=q.distance_to(tab[-1][1])
				tab.append([L,q])
		L+=p[-1].distance_to(tab[-1][1]); tab.append([L,p[-1]]); put(0)
	func put(x:float)->Vector3:
		var lo:=0; var hi:=tab.size()-1
		while hi-lo>1:
			var m:=(lo+hi)>>1
			if tab[m][0]<=x: lo=m
			else: hi=m
		var a=tab[lo]; var b=tab[hi]; var q:Vector3=a[1].lerp(b[1],clampf((x-a[0])/maxf(b[0]-a[0],1e-6),0,1))
		go.set_gpos(q)
		var d:Vector3=(b[1]-a[1])
		if d.length_squared()>1e-9: go.set_grot(Basis.looking_at(d.normalized(),Vector3.UP if absf(d.normalized().y)<.999 else Vector3.FORWARD).get_rotation_quaternion())
		return q
	func update(dt):
		if not mv: return
		s+=f.speed*dt
		if s>=L:
			put(L); mv=false
			if tomv: tomv=false; go_(wp.duplicate())
			elif f.loopType==1: go_(wp.duplicate())
			elif f.loopType==2: wp.reverse(); go_(wp.duplicate())
		else: put(s)
class ToggleSplineMove extends C:
	func on_en(): for s in f.enableObjs: if s: s.StartMove()
	func on_dis(): for s in f.enableObjs: if s: s.Stop()
class BrianSpineMove extends C:
	func gz(): go.comp("splineMove").StartMove(); Comps.gbt(self)
class ActManager extends C:
	func on_en(): w.apply_sky()
class Act1Controller extends C:
	func on_en():
		w.fade(Color.BLACK,Color(0,0,0,0),4.0); w.recenter(true); w.one("GafManager").act1(); f.phoenixGaze.enabled=true
class Act1GazeManager extends C:
	func on_dis(): for s in f.gazePathParent.find_all("splineMove"): s.Stop()
class Act3Back extends C:
	var n:=0; var sc:Vector3
	func start():
		for g in f.ghouls: g.go.set_active(false)
		f.evilEye.go.set_active(false); sc=f.evilEye.go.ls; f.evilEye.go.ls=Vector3.ZERO
	func gz():
		if f.ghouls[0].isPlaying() or f.evilEye.isPlaying(): return
		n+=1
		if n==1:
			for g in f.ghouls: g.go.set_active(true); g.play()
			await w.wait(f.ghouls[0].duration())
			for g in f.ghouls: g.go.set_active(false)
		elif n==2:
			f.evilEye.go.set_active(true); f.evilEye.play(); var t:=0.0
			while t<f.evilEyeAnimationDuration: f.evilEye.go.ls=sc*(t/f.evilEyeAnimationDuration); t+=await w.tick
			f.evilEye.go.set_active(false)
class Act3Controller extends C:
	func on_en():
		w.one("GafManager").desolo(); w.recenter(); f.act2SharedMaterial.shared().color=Color.WHITE
		for i in f.Act3GazeTrigger.size(): f.Act3GazeTrigger[i].enabled=true; f.Act3Handler[i].enabled=true
		f.skeleFallRenderer.enabled=true; await w.wait(.1)
		for c in f.animationViewManager.comps: if c.kind=="GAFSingleShotCameraTrigger": c.enabled=true
class Act3Flashes extends C:
	const DS:=Color(0.015686275,0.015686275,0.015686275,1)
	var h:=0.0; var a:=0.0; var sc:=Color.WHITE; var ec:=Color.WHITE; var done:=false; var hsv:Vector3
	func rs(): return [f.heroMaterialRenderer,f.accntMaterialRenderer,f.robotRoofMaterialRenderer]
	func start():
		var c:Color=f.floorFogSpriteRed.color; hsv=Vector3(c.h,c.s,c.v); add(false)
	func add(b:bool):
		for r in rs(): r.shared().set_kind("opaque_add" if b else "opaque"); r.shared().color=Color(0,0,0,1) if b else Color.WHITE
		ec=Color(0,0,0,1) if b else Color.WHITE
	func ev(t):
		if t==14 or t==13: h=0
		if t==13 or t==15: a=0
	func trg(t):
		match t:
			12:
				if done: add(false); sc=f.redColor
				else: sc=f.whiteColor; add(true)
			10: add(false); sc=f.redColor
			3: add(false); sc=f.blueColor
			11: add(false); sc=f.violetColor
	func on_dis(): var n:=(3.0 if w.song>40 else 4.0)/255; w.bg(Color(n,n,n))
	func update(dt):
		if w.song>=200: done=true
		var D:float=f.duration; var uh:=minf(h/D,1); var ua:=minf(a/D,1); var hc:=sc.lerp(ec,uh)
		rs()[0].shared().color=hc; rs()[1].shared().color=sc.lerp(ec,ua)
		if sc!=f.whiteColor: w.bg((DS*sc).lerp(DS*ec,uh)); rs()[2].shared().color=hc
		else:
			var c:=(DS+sc).lerp(DS+ec,uh); w.bg(c); rs()[2].shared().color=c-DS
		if sc==f.redColor: f.floorFogSpriteRed.color=Color.from_hsv(hsv.x,hsv.y,lerpf(1,hsv.z,uh))
		h+=dt; a+=dt
class Act4Controller extends C:
	func on_en():
		w.one("GafManager").deact3(); await w.wait(40)
		for t in f.transitionObjects: t.enabled=true
class Act5TriggerObjectGaze extends C:
	func TriggerChildAnimator(): for k in go.get_children(): if k is GO: var a=k.comp("Animator"); if a: a.enabled=true; return
class AllParticleFlash extends C:
	func ev(_t): for p in f.particleGroups: for k in p.get_children(): if k is GO: var c=k.comp("ParticleLifetimeAct2"); if c: c.flash()
class AnimOffset extends C:
	func on_en():
		var s:=Comps.rr(.1,1); var a=f.anim if f.get("anim") else go.comp("Animator")
		if a==null: return
		if f.speedOffset: a.speed=s
		a.play(str(f.animStateName),randf())
class SuperGroup extends C:
	var cur:=0; var ix:=[]
	func start():
		for i in f.objects.size(): ix.append(i)
		ix.shuffle()
	var CurrentObject:int: get=_co
	func _co(): return cur
	func grp(): return f.objects[ix[cur]].groupObjects
	func act():
		for o in grp(): if o: o.comp("Clip").play(); o.rend().enabled=true
	func deact():
		for o in grp(): if o: o.comp("Clip").stop(); o.rend().enabled=false
		cur=(cur+1)%ix.size()
	func update(_d):
		if w.yaw-w.pyaw>=0:
			if w.xlr(f.lhs): act()
			elif w.xlr(f.rhs): deact()
		elif w.xrl(f.rhs): act()
		elif w.xrl(f.lhs): deact()
class AnimatorGaze extends C:
	func gz(): go.comp("Animator").set_trigger("Play"); Comps.gbt(self)
class BalloonGazeHandler extends C:
	func gz(): (f.anim if f.get("anim") else go.comp("Animator")).set_trigger(f.triggerName)
	func gx(): Comps.gbt(self)
class BandController extends C:
	func awake():
		for g in f.stageParts: g.set_active(false)
		f.leftTronBackground2.set_active(false); f.rightTronBackground2.set_active(false); f.particles.set_active(false)
	func trg(t):
		var G=w.one("GafManager")
		match t:
			0: f.leftTronCharacter1.comp("Clip").goto(1)
			1: f.rightTronCharacter1.comp("Clip").goto(1)
			2: f.stageJohn.comp("Clip").goto(1); f.stageRoger.comp("Clip").goto(1)
			19:
				f.danceMountains.set_active(false)
				for g in f.stageParts: g.set_active(true)
				G.starting(); G.confetti(24.0,2.0)
			20: G.solo(); G.deconf(10.0); f.act2StageDimmer.enabled=true; f.act2StageDimmer.go_()
			21:
				f.leftTronBackground2.set_active(true); f.rightTronBackground2.set_active(true); f.leftTronBackground1.set_active(false); f.rightTronBackground1.set_active(false); G.jumbo(); f.particles.set_active(true)
class BatBlink extends C:
	func gz():
		if not enabled: return
		go.rend().enabled=true; go.comp("Clip").goto(1); Comps.gbt(self); var d=go.comp("GhoulGAFDeactivator"); if d: d.trigger()
class BatEyeGazeHandler extends C:
	func start(): go.rend().enabled=false; go.comp("Animator").enabled=false
	func gz(): go.comp("Animator").enabled=true; Comps.gbt(self)
class BatGazeTrigger extends C:
	var n:=0
	func one(b,r=null): 
		for x in b.go.find_all("R"): x.enabled=true
		b.StartMove(); var a=b.go.first("Animator"); if a: a.set_bool("Flying",true)
		if r: r.enabled=true
	func gz():
		n+=1
		if n==1: one(f.bat1); await w.wait(.5); one(f.bat2); await w.wait(.7); one(f.bat3)
		elif n==2:
			Comps.gbt(self)
			for i in 5: one(f["batman%d"%(i+1)],f.batmanRend[i]); await w.wait(.5)
class ChangeAnimationClilpSpeed extends C:
	func SetAnimationClipSpeed(v): go.comp("Animator").speed=v
class ChangeDancer1Material extends C:
	func ChangeMaterial(): f.dC.chg()
class CrabHatEnable extends C:
	func on_en(): await w.wait(1); go.comp("Spine").enabled=true
class CrownParentRotate extends C:
	func SetCrownParentRotation():
		var e:Vector3=f.parentPivotTransform.grot().get_euler(); e.y=atan2(-w.look.x,-w.look.z); f.parentPivotTransform.set_grot(Quaternion.from_euler(e))
class DancerController extends C:
	var tf; var trf
	func awake(): for k in ["dancer1Particles","dancer2Particles","dancer3Particles"]: f[k].set_active(false)
	func start(): f.dancerTrio.set_active(false); f.dancerTrio_reflection.set_active(false); tf=f.dancerTrio.comp("DancerFade"); trf=f.dancerTrio_reflection.comp("DancerFade")
	func trg(t):
		if t==17: f.dancerTrio_reflection.set_gpos(Vector3(0,0,-.1)); f.dancerTrio.set_active(true); f.dancerTrio_reflection.set_active(true)
		else:
			f.dancerTrio_reflection.set_gpos(Vector3(0,.32,-.1)); tf.fin(1.0,4.5); trf.fin(f.reflectionAlpha,4.5); await w.wait(1); if f.correction: f.correction.enabled=false
	func chg():
		for p in [[f.dancer1FadeEffect,f.dancer1VelocityTracker],[f.dancer1ReflectionFadeEffect,f.dancer1ReflectionVelocityTracker]]:
			var r=p[0].go.rend(); r.set_mat(f.dancer1IceMaterial); p[1].enabled=true; p[1].m=r.material()
	func fade_():
		tf.fout(1.0,.5); trf.fout(f.reflectionAlpha,.5); await w.wait(.5); f.dancerTrio.set_active(false); f.dancerTrio_reflection.set_active(false)
class DancerFade extends C:
	var b:=false
	func put(a): for r in f.renderers: if r: var m=r.rend().material(); if m: m.color=Color(1,1,1,a)
	func fout(a,d):
		if b: return
		b=true; var t:=0.0
		while t<d: put(a-t/d); t+=await w.tick
		b=false
	func fin(a,d):
		if b: return
		b=true; put(0.0); var t:=0.0
		while t<d: put(a*t/d); t+=await w.tick
		b=false
class FadeOutDancer1 extends C:
	func FadeDancer1(): f.dancer1Fade.fout(1.0,.1)
	func SetDancer1Renderer(v): f.dancer1Fade.go.rend().enabled=v>0
class StartFade extends C:
	func Fade(): f.danceController.fade_()
class DeactivateFloaters extends C:
	func update(_d): if w.song>=f.shutoffTime: f.floaters.set_active(false); enabled=false
class DimStageForAudience extends C:
	var hot:=false
	func on_en(): f.dimObjects[0].shared().color=Color(0,0,0,0); for o in f.dimObjects: o.enabled=false
	func update(_d):
		var y:float=w.yaw_raw
		if y>=f.lhsStart and y<=f.rhsStart:
			if not hot: hot=true; for o in f.dimObjects: o.enabled=true
			var n:float=absf(f.lhsEnd-y)/(f.lhsEnd-f.lhsStart) if y<=f.lhsEnd else (0.0 if y<f.rhsEnd else absf(f.rhsEnd-y)/(f.rhsStart-f.rhsEnd))
			f.dimObjects[0].shared().color=f.defaultColor.lerp(Color(0,0,0,0),n)
		elif hot: hot=false; for o in f.dimObjects: o.enabled=false
class EnableSnailGAF extends C:
	func on_en():
		var v=f.snailVid.go; w.reparent_go(v,f.snailPos); v.lp=Vector3.ZERO; v.lq=Quaternion.IDENTITY; v.rend().enabled=true; f.snailVid.loop=true; f.snailVid.goto(1)
class EnableUserBillboard extends C:
	func on_en(): for b in f.userBillboardsToToggle: if b: b.enabled=true
	func on_dis(): for b in f.userBillboardsToToggle: if b: b.enabled=false
class FallingSkeleActivator extends C:
	func update(_d): if not f.skele1CameraTrigger.enabled: f.skele2CameraTrigger.enabled=true; enabled=false
class FirstDancerReflectionCorrection extends C:
	func update(_d): var n:=minf(f.leftFoot.gpos().y,f.rightFoot.gpos().y); f.reflectionTransform.set_gpos(Vector3(0,2*n-f.distance,0))
class FlyingHeadBStartMove extends C:
	func update(_d):
		if w.song>=f.triggerTime:
			var s=f.flyingHeadBSplineParent; s.StartMove(); s.go.first("R").enabled=true; s.go.first("Clip").goto(1); enabled=false
class FreddieController extends C:
	func ev(_t): if go.live: await w.wait(8); f.act1Gaf.set_active(false)
class SingleShot extends C:
	var c; var r; var n:=0
	func start(): r=f.objectShot.rend(); c=f.objectShot.comp("Clip")
	func act():
		if n==f.timesSeenBeforeShot: c.goto(1); r.enabled=true
		elif n>f.timesSeenBeforeShot and f.deactivateWhenTimesSeenIncreases: deact()
		n+=1
	func deact(): c.stop(); r.enabled=false; f.objectShot.set_active(false); enabled=false
	func update(_d):
		if r.enabled and c.frame>=99 and c.frame<101 and f.usingPreciseDeactivate: deact()
		if w.yaw-w.pyaw>0:
			if w.xlr(f.lhs): act()
		elif w.xrl(f.rhs): act()
class GafManager extends C:
	func awake(): for k in ["act1","startingGAF","SoloGAF","jumboGAF","confettiGAF","act3","act3Gaze"]: for g in f[k]: if g: g.rend().enabled=false
	func show(a,pl:=true): for g in a: if g: g.rend().enabled=true; var c=g.comp("Clip"); if c and pl: c.goto(1)
	func act1(): show(f.act1); f.act1[-1].rend().enabled=false
	func starting(): show(f.startingGAF,false)
	func solo():
		for i in 2: f.startingGAF[i].set_active(false)
		show(f.SoloGAF); await w.wait(3.5); f.SoloGAF[1].set_active(false)
	func jumbo(): show(f.jumboGAF)
	func desolo(): for k in ["jumboGAF","SoloGAF"]: for g in f[k]: g.rend().enabled=false
	func act3(): show([f.act3[0]])
	func deact3():
		for g in f.act3: if g: g.rend().enabled=false; g.comp("Clip").stop()
		for g in f.act3Gaze: if g: g.set_active(false)
	func confetti(s,d):
		var c=f.confettiGAF; await w.wait(s)
		for i in 3:
			show([c[0],c[1]]); await w.wait(d); show([c[2],c[3]]); await w.wait(d*4)
	func deconf(d): await w.wait(d); for g in f.confettiGAF: g.rend().enabled=false
class GhoulGAFDeactivator extends C:
	var g:=false; var s:=false
	func trigger(): await w.wait(.5); g=true
	func update(_d):
		if not g: return
		if f.clip.isPlaying(): s=true
		if s and f.clip.frame>=71 and f.clip.frame<=139: f.clip.stop(); enabled=false; go.set_active(false)
class Spawner extends C:
	var n:=0
	func ev(_t):
		var heart:=kind=="HeartSpawner"
		if not heart:
			n=(n+1)%int(f.oneEveryXEvents)
			if n: return
		var g:GO=w.spawn(f.heartPrefab if heart else f.musicalNotePrefabs.pick_random(),go)
		if g: g.set_gpos(f.parent.gpos()+(Vector3(Comps.rr(-1.5,1.5),Comps.rr(-1.5,1.5),Comps.rr(-1.5,1.5)) if heart else Vector3.ZERO))
class NoteMove extends C:
	func start():
		var o:=go.gpos(); var t:Vector3; var c:Vector3=w.campos()
		if kind=="HeartMovementHandler":
			t=o+Vector3(Comps.rr(-4,-8)-50,Comps.rr(-4,4)+10,-(Comps.rr(-6,2)-20)); o+=Vector3(Comps.rr(-1,1),Comps.rr(-1,1),0)
		else: o+=Vector3(Comps.rr(-6,6),Comps.rr(-6,6),0); t=c+Vector3(Comps.rr(2,-6),Comps.rr(-4,4),-Comps.rr(-6,2))
		var D:=Comps.rr(6,12); var x:=0.0; var r=f.rend if f.get("rend") else go.first("R")
		while x/D<1:
			var k:=x*x/(D*D); go.set_gpos(o.lerp(t,k))
			if r: r.color=f.originalColor.lerp(f.clearColor,k*k*k)
			x+=await w.tick
		w.destroy(go)
class HorseDemonGazeTrigger extends C:
	func start(): f.m_renderer.enabled=false
	func update(_d):
		if w.sections>=4 and f.superGroup.CurrentObject==f.groupIndexToPlayWith: f.m_splineMove.StartMove(); f.m_renderer.enabled=true; f.m_splineMove.go.first("Clip").goto(1); enabled=false
class Juggler extends C:
	func gz(): go.comp("Animator").enabled=true
	func gx(): go.comp("Animator").enabled=false
class Flash extends C:    # StaticFlashScript
	var t:=99.0; var ix:=0
	func go_(): t=0; ix=(ix+1)%f.flashChoreography.choreography.size()
	func upd_(dt):
		var c=f.flashChoreography.choreography[ix]
		if t>c.duration: return
		var x:Color=c.flashes.colorStart.lerp(c.flashes.colorEnd,minf(t/maxf(c.duration,1e-5),1)); f.patterns.paint(x); t+=dt
	func ev(k): if k==int(f.TrackEvents): f.patterns.go_(); go_()
	func update(dt): upd_(dt)
class JumbotronFlashes extends Flash:
	func update(dt):
		if f.useGuitar: f.patterns.paint(f.flashChoreography.choreography[0].flashes.colorStart.lerp(Color.BLACK,w.guitar))
		else: upd_(dt)
class LightPatternsFlashes extends C:
	var all:=[]; var a:=[]
	func awake(): all=go.find_all("R").filter(func(x): return x.kind=="SpriteRenderer"); a=all.duplicate()
	func go_(): if f.randomize: a=all.filter(func(_x): return randf()<.45)
	func paint(c): for r in a: r.color=c
class LightPatternsCameraTrigger extends C:
	var i:=0
	func update(_d):
		if (w.yaw-w.pyaw>0 and w.xlr(f.rhs)) or (w.yaw-w.pyaw<=0 and w.xrl(f.lhs)):
			for g in f.states[i].activate: g.rend().enabled=true
			for g in f.states[i].deactivate: g.rend().enabled=false
			i=(i+1)%f.states.size()
class MakeRed extends C:
	func on_en(): await w.wait(1); go.rend().material().color=Color.RED
class MaterialReset extends C:
	func start(): for r in f.sharedMaterials: if r and r.shared(): r.shared().color=Color.WHITE
class NewStageEmergence extends C:
	var n:=0
	func start(): if f.turnOnOrOff: for e in f.emergeSteps: for o in e.objects: if o: o.enabled=false
	func step(): if n<f.emergeSteps.size(): for o in f.emergeSteps[n].objects: if o: o.enabled=bool(f.turnOnOrOff)
	func fire(): step(); n+=1
class NewStageEmergenceAct2 extends C:
	var n:=0
	func start(): for e in f.emergeSteps: for o in e.objects: if o: o.set_active(false)
	func fire():
		if n<f.emergeSteps.size(): for o in f.emergeSteps[n].objects: if o: o.set_active(true)
		n+=1
class PLife extends C:
	var t:=0.0; var al:=1.0; var fi:=1.0; var fo:=1.0; var a:Vector3; var b:Vector3; var o:Vector3; var r; var two:=false; var c:Color; var s
	func start():
		r=go.rend(); two=kind=="ParticleLifetimeAct2"; s=f.source if two else self; c=s.f.particleColor; al=float(f.timeAlive); re()
	func re():
		t=0; r.sprite(f.spritesToUse[int(randf()*3.9)]); al=Comps.rr(f.minTime,f.maxTime); fi=Comps.rr(.2,.8)*al; fo=al-fi; o=s.f.spawnPoint.gpos() if s.f.spawnPoint else go.gpos()
		a=f.radius*Comps.sph()
		if two: a+=o; a.y=absf(a.y); b=f.motionRadius*Comps.sph()+a; b.y=absf(a.y); go.set_gpos(a); go.look(w.campos())
		else: b=f.motionRadius*Comps.sph()+a
	func update(dt):
		t+=dt
		if t>al: re()
		var p:=a.lerp(b,minf(t/al,1)); var A:=1.0
		if two:
			go.set_gpos(p); go.lq=go.lq*Quaternion(Vector3(0,0,1),PI*.25*dt); var m=s.f.materialSource; if m: A=m.material().color.a
		else: go.set_gpos(o+p); go.look(w.campos())
		c.a=A*(t/fi if t<fi else maxf(0,1-(t-fi)/fo)); r.color=c
	func flash(): if r: t=0; r.sprite(f.spritesToUse[int(randf()*3.9)]); fi=.07; a=go.gpos()
class PingPongScale extends C:
	func update(_d):
		var a:Vector3=f.scale1; var b:Vector3=f.scale2; var o:=Vector3.ONE
		for i in 3: o[i]=(pingpong(w.t*f.speed,absf(b[i]-a[i])) if b[i]!=a[i] else 0.0)+b[i]
		go.ls=o
class Psy extends C:
	static var amp:=0.0
	var hue:=0.0; var g:=false
	func start(): go.rend().shared().setp("amp",0.0)
	func gz(): g=true
	func gx(): g=false
	func update(dt): if g: var m=go.rend().shared(); m.setp("hue",hue); m.setp("amp",amp); hue+=180*dt; amp=minf(amp+.05*dt,f.maxAmp)
class PsyOrbit extends C:
	static var amp:=.2; static var fin:=false
	var hue:=0.0; var g:=false; var up:=false
	func start(): amp=f.maxAmp; go.rend().material().setp("amp",amp)
	func gz(): g=true
	func gx(): g=false
	func rise():
		up=true; var t:=0.0
		while t<20: var d:float=await w.tick; t+=d; go.set_gpos(go.gpos()+Vector3.UP*2*d)
	func update(dt):
		if fin and not up: if f.get("anim"): f.anim.set_trigger("Rise"); rise()
		var m=go.rend().shared(); m.setp("hue",hue); m.setp("amp",amp)
		if g:
			hue+=180*dt; amp-=.05*dt
			if amp<=0: amp=0; fin=true
class RandomizeChildPosition extends C:
	func start(): for c in f.children: c.lp=Vector3(randi_range(-8,7),randi_range(-8,7),0); c.ls=Vector3(randi_range(0,1)*2-1,1,1); c.set_active(false)
	func on_en(): await w.tick; for c in f.children: c.set_active(true); await w.wait(f.timeOffset)
class Reflection extends C:
	func update(_d): var s=f.source; var p:Vector3=s.gpos(); var o:Vector3=f.positionOffset; go.set_gpos(Vector3(p.x,-p.y-5,p.z)+Vector3(o.x,o.y,-o.z)); go.set_grot(s.grot()); go.ls=s.ls
class ReflectionToggler extends C:
	func on_en(): f.objWithMeshRenderer.rend().enabled=true
	func on_dis(): f.objWithMeshRenderer.rend().enabled=false
class RobotArmSkeletonHandler extends C:
	func update(_d):
		var r=f.clip.go.rend()
		if r.enabled and f.clip.frame>=65 and f.clip.frame<73: f.clip.stop(); r.enabled=false; f.idle.goto(1); f.idle.go.rend().enabled=true
class RobotGazeHandler extends C:
	func gz(): var a=f.robot.comp("Animator"); a.set_trigger("Play"); f.robotPelvis.set_active(true); a.enabled=true
class SingleObjectCameraTrigger extends C:
	func update(_d):
		if w.yaw-w.pyaw>0:
			if w.xlr(f.lhs): f.rend.enabled=true
			elif w.xlr(f.rhs): f.rend.enabled=false
		elif w.xrl(f.rhs): f.rend.enabled=true
		elif w.xrl(f.lhs): f.rend.enabled=false
class SkeletonSwingController extends C:
	func update(_d): var r=go.first("R"); var c=go.first("Clip"); if r.enabled and c.frame>=c.n(): r.enabled=false
class SkyFlashes extends C:
	var a:=0.0; var b:=0.0; var i:=0; var j:=0; var ok:=false
	func on_en(): await w.tick; ok=true
	func ev(t):
		if t==4: a=0; i=mini(i+1,f.topValues.size()-1)
		elif t==6: b=0; j=mini(j+1,f.topColors.size()-1)
	func update(dt):
		if not ok: return
		a+=dt; b+=dt; var x=f.topValues[i]; var y=f.topColors[j]
		w.sky2.set_shader_parameter("ex",lerpf(x.start,x.end,1.0 if a>=x.duration else a/x.duration)); w.sky2.set_shader_parameter("top",UMat.v4(y.start.lerp(y.end,1.0 if b>=y.duration else b/y.duration)))
class SnailTvGazeBasedTrigger extends C:
	func gz(): f.rotateComponent.enabled=true; Comps.gbt(self)
class SpineGazeHandler extends C:
	func start(): go.first("R").enabled=false
	func gz(): go.first("R").enabled=true; go.first("Animator").set_trigger("Play"); Comps.gbt(self)
class StageDimmer extends C:
	var t:=0.0; var a; var b; var s; var run:=false
	func start():
		s=f.anythingWithStageMaterial.rend(); s.shared().color=Color.WHITE; a=f.spotLight.rend(); b=f.spotlight2.rend(); a.material().color=Color(1,1,1,0); f.spotLight.set_active(false); f.spotlight2.set_active(false); if not run: enabled=false
	func go_(): run=true; f.spotLight.set_active(true); f.spotlight2.set_active(true); t=0
	func update(dt):
		var x:=minf(t/f.durationTime,1); var c:=Color(1,1,1,x); a.material().color=c; b.material().color=c; s.shared().color=Color.WHITE.lerp(f.colorToDimTheStageTo,x); t+=dt
		if t>f.durationTime: enabled=false
class StageGears extends C:
	func gz(): for g in w.all("StageGearsGazeHanlder"): g.go.comp("Animator").set_trigger("Play"); Comps.gbt(g)
class StageMeshFlashes extends C:
	var t:=99.0; var ix:=0
	func ev(k): if k==int(f.TrackEvents): t=0; ix=(ix+1)%f.flashChoreography.choreography.size()
	func update(dt):
		var c=f.flashChoreography.choreography[ix]
		if t>c.duration: return
		var d=c.get("flashes",c); var x:Color=d.colorStart.lerp(d.colorEnd,minf(t/maxf(c.duration,1e-5),1)); for r in f.renderers: if r: r.material().color=x
		t+=dt
class TriggerGAFOnGaze extends C:
	func gz(): var c=go.first("Clip"); if not c.isPlaying(): c.loop=false; go.first("R").enabled=true; c.goto(1)
class VelocityTracker extends C:
	var m; var p:Vector3; var lv:=Vector3.ZERO; var q:=Quaternion.IDENTITY; var la:=0.0
	func start(): p=go.gpos(); if m==null and f.get("renderer"): m=f.renderer.material()
	func update(dt):
		if m==null or dt<=0: return
		var n:=go.gpos(); lv=lv.lerp((n-p)/dt,f.transitionSpeed); p=n; var r:=go.global_transform.basis.orthonormalized().get_rotation_quaternion(); la=lerpf(la,rad_to_deg(r.angle_to(q))/dt,f.transitionSpeed); q=r
		var s:float=lv.length()/f.maxVelocity; m.setp("satur",clampf(s+.45,.45,4.5)); m.setp("blending",clampf(s/4+la/f.maxAngularVelocity,0,1))
class VideoController extends C:
	func on_en(): for m in f.mediaPlayers: w.video(m.f.m_VideoPath,f.seekTime/1000.0)
	func on_dis(): for m in f.mediaPlayers: w.video_stop(m.f.m_VideoPath)
class ApplyToMaterial extends C:
	func update(_d): var t=w.vtex(f._media.f.m_VideoPath); f._material.setp("tex",t if t else w.black); f._material.setp("st",Vector4(1,1,0,0))
class ActivationManager extends C:
	func fire():
		for o in f.objectsToDeactivate: if o: o.set_active(false)
		for o in f.objectsToActivate: if o: o.set_active(true)
		for a in f.animatorsToPlay: if a: a.set_bool("Play",true); a.set_trigger("Play")
		for o in f.objectsToDestroy: if o and o.rend(): o.rend().enabled=false
class CreditPanelChooser extends C:
	var i:=0; var cur:=0
	func set_(p,s): f.clockwisePanels[p].sprite(s)
	func reset():
		i=0; cur=0; var n:int=f.creditPanels.size(); set_(0,f.creditPanels[0]); set_(1,f.creditPanels[1]); set_(3,f.creditPanels[n-1])
	func start(): reset()
	func update(_d):
		var p:=int(fposmod(w.yaw_raw+45,360)/90)
		if p==cur: return
		var n:int=f.creditPanels.size()
		if p==(cur+1)%4: i=(i+1)%n; set_((p+1)%4,f.creditPanels[(i+1)%n])
		else: i=(i+n-1)%n; set_((p+3)%4,f.creditPanels[(i+n-1)%n])
		cur=p
const REG={"Rotate":Rotate,"UserBillboard":UserBillboard,"CameraReset":CameraReset,"GazeBasedTrigger":GazeBasedTrigger,"splineMove":splineMove,"ToggleSplineMove":ToggleSplineMove,"BrianSpineMove":BrianSpineMove,"ActManager":ActManager,"Act1Controller":Act1Controller,"Act1GazeManager":Act1GazeManager,"Act3BackCaveGazeTriggerHandler":Act3Back,"Act3Controller":Act3Controller,"Act3Flashes":Act3Flashes,"Act4Controller":Act4Controller,"Act5TriggerObjectGaze":Act5TriggerObjectGaze,"AllParticleFlash":AllParticleFlash,"AnimOffset":AnimOffset,"AnimationSuperGroupCameraTrigger":SuperGroup,"AnimatorGazeTriggerHandler":AnimatorGaze,"PalaceFlyController":AnimatorGaze,"povPlatformHandler":AnimatorGaze,"BalloonGazeHandler":BalloonGazeHandler,"BandController":BandController,"BatBlinkGazeTriggerHandler":BatBlink,"BatEyeGazeHandler":BatEyeGazeHandler,"BatGazeTrigger":BatGazeTrigger,"ChangeAnimationClilpSpeed":ChangeAnimationClilpSpeed,"ChangeDancer1Material":ChangeDancer1Material,"CrabHatEnable":CrabHatEnable,"CrownParentRotate":CrownParentRotate,"DancerController":DancerController,"DancerFade":DancerFade,"FadeOutDancer1":FadeOutDancer1,"StartFade":StartFade,"DeactivateFloaters":DeactivateFloaters,"DimStageForAudience":DimStageForAudience,"EnableSnailGAF":EnableSnailGAF,"EnableUserBillboard":EnableUserBillboard,"FallingSkeleActivator":FallingSkeleActivator,"FirstDancerReflectionCorrection":FirstDancerReflectionCorrection,"FlyingHeadBStartMove":FlyingHeadBStartMove,"FreddieController":FreddieController,"GAFSingleShotCameraTrigger":SingleShot,"GafManager":GafManager,"GhoulGAFDeactivator":GhoulGAFDeactivator,"HeartSpawner":Spawner,"MusicalNoteSpawner":Spawner,"NoteMovementHandler":NoteMove,"HeartMovementHandler":NoteMove,"HorseDemonGazeTrigger":HorseDemonGazeTrigger,"JugglerGazeBasedTriggerHandler":Juggler,"JumbotronFlashes":JumbotronFlashes,"StageLightFlashes1":Flash,"LightPatternsFlashes":LightPatternsFlashes,"LightPatternsCameraTrigger":LightPatternsCameraTrigger,"MakeRed":MakeRed,"MaterialReset":MaterialReset,"NewStageEmergence":NewStageEmergence,"NewStageEmergenceAct2":NewStageEmergenceAct2,"ParticleLifetime":PLife,"ParticleLifetimeAct2":PLife,"PingPongScale":PingPongScale,"PsychedelicGazeHandler":Psy,"PsychedelicGazeHandlerOrbit":PsyOrbit,"RandomizeChildPosition":RandomizeChildPosition,"Reflection":Reflection,"ReflectionToggler":ReflectionToggler,"RobotArmSkeletonHandler":RobotArmSkeletonHandler,"RobotGazeHandler":RobotGazeHandler,"SingleObjectCameraTrigger":SingleObjectCameraTrigger,"SkeletonSwingController":SkeletonSwingController,"SkyFlashes":SkyFlashes,"SnailTvGazeBasedTrigger":SnailTvGazeBasedTrigger,"SpineGazeHandler":SpineGazeHandler,"StageDimmerAllMoodyForTheLadies":StageDimmer,"StageGearsGazeHanlder":StageGears,"StageMeshFlashes":StageMeshFlashes,"TriggerGAFOnGaze":TriggerGAFOnGaze,"VelocityTracker":VelocityTracker,"VideoController":VideoController,"ApplyToMaterial":ApplyToMaterial,"ActivationManager":ActivationManager,"CreditPanelChooser":CreditPanelChooser}
const DEF={"DeactivateFloaters":{"shutoffTime":12.5},"PsychedelicGazeHandler":{"maxAmp":.25},"PsychedelicGazeHandlerOrbit":{"maxAmp":.2},"Act3BackCaveGazeTriggerHandler":{"evilEyeAnimationDuration":1.0},"FlyingHeadBStartMove":{"triggerTime":191.0},"DimStageForAudience":{"lhsStart":80.0,"lhsEnd":130.0,"rhsStart":280.0,"rhsEnd":230.0},"FirstDancerReflectionCorrection":{"distance":.02},"GAFSingleShotCameraTrigger":{"usingPreciseDeactivate":1,"deactivateWhenTimesSeenIncreases":0},"MusicalNoteSpawner":{"oneEveryXEvents":4},"DancerController":{"reflectionAlpha":.85},"Reflection":{"positionOffset":Vector3.ZERO},"JumbotronFlashes":{"useGuitar":false},"VelocityTracker":{"maxVelocity":.75,"maxAngularVelocity":720.0},"VideoController":{"seekTime":0.0},"LightPatternsFlashes":{"randomize":1}}
