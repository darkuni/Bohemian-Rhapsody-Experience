class_name World extends Node3D
var d:={}; var geo:PackedByteArray
var dirty:Array=[]; var byid:={}; var active:Array=[]; var listd:=true
var anims:Array=[]; var books:Array=[]; var skins:Array=[]
var mats:={}; var texs:={}; var sprm:={}; var meshm:={}; var clips:={}; var psy:=[]; var cubes:={}
var t:=0.0; var song:=0.0; var playing:=false; var sections:=0; var guitar:=0.0; var bi:=0; var ti:=0; var gtr:PackedFloat32Array
var look:=Vector3.FORWARD; var yaw:=0.0; var pyaw:=0.0; var yaw_raw:=0.0
var rig:GO; var cam:Camera3D; var origin:Node3D; var env:Environment; var sky2:ShaderMaterial; var sky2n:MeshInstance3D; var fadem:ShaderMaterial; var fader:MeshInstance3D
var act:=0; var tl; var timers:=[]; var black:Texture2D; var vids:={}; var xr:=false; var ended:=false
signal tick(dt); signal finished
class Tm extends RefCounted:
	signal go; var t:=0.0
func wait(s:float):
	var x:=Tm.new(); x.t=t+s; timers.append(x); await x.go
func tex(n):
	if n==null: return null
	if not texs.has(n): texs[n]=load("res://tex/%s.ctex"%n)
	return texs[n]
func cube(n):
	if not cubes.has(n):
		var a:Array[Image]=[]
		for i in 6:
			var im:=Image.new(); im.load_png_from_buffer(FileAccess.get_file_as_bytes("res://cube/%s_%d.png"%[n,i])); im.convert(Image.FORMAT_RGB8)
			a.append(im)
		var c:=Cubemap.new(); c.create_from_images(a); cubes[n]=c
	return cubes[n]
func mat(k)->UMat:
	if k==null: return null
	if k=="sprite": return UMat.new()
	if not mats.has(k): mats[k]=UMat.from(d.mats[k],self)
	return mats[k]
func sl(a)->PackedByteArray: return geo.slice(a[0],a[0]+a[1])
func spr_mesh(k)->ArrayMesh:
	if not sprm.has(k):
		var s=d.spr[k]; var a:=[]; a.resize(Mesh.ARRAY_MAX); a[0]=sl(s.v).to_vector3_array(); a[Mesh.ARRAY_TEX_UV]=sl(s.uv).to_vector2_array(); a[Mesh.ARRAY_INDEX]=sl(s.i).to_int32_array()
		var m:=ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a); sprm[k]=m
	return sprm[k]
func mesh(k)->Mesh:
	if k==null: return null
	if k=="builtin10210": return QuadMesh.new()
	if not meshm.has(k):
		if not d.mesh.has(k): push_warning("mesh "+str(k)); return null
		var s=d.mesh[k]; var m:=ArrayMesh.new(); var v:=sl(s.v).to_vector3_array()
		for i in s.sub:
			var a:=[]; a.resize(Mesh.ARRAY_MAX); a[0]=v
			if s.has("uv"): a[Mesh.ARRAY_TEX_UV]=sl(s.uv).to_vector2_array()
			a[Mesh.ARRAY_INDEX]=sl(i).to_int32_array()
			if s.has("w"): a[Mesh.ARRAY_BONES]=sl(s.b).to_int32_array(); a[Mesh.ARRAY_WEIGHTS]=sl(s.w).to_float32_array()
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
		meshm[k]=m
	return meshm[k]
func clip(n):
	if not clips.has(n):
		var c=d.clip[n]; var an:=Animation.new(); an.length=c.len; var ks:=[]; var trs:=[]
		for q in c.tr:
			var ty={"p":Animation.TYPE_POSITION_3D,"r":Animation.TYPE_ROTATION_3D,"s":Animation.TYPE_SCALE_3D}.get(q[0],Animation.TYPE_VALUE)
			var i:=an.add_track(ty); trs.append(q)
			if q[0]=="sp":
				an.value_track_set_update_mode(i,Animation.UPDATE_DISCRETE); an.track_set_interpolation_type(i,Animation.INTERPOLATION_NEAREST)
				for j in q[2].size(): an.track_insert_key(i,q[2][j],q[3][j])
				ks.append(4); continue
			var T:=sl(q[2]).to_float32_array(); var V:=sl(q[3]).to_float32_array()
			for j in int(q[4]):
				match q[0]:
					"p": an.position_track_insert_key(i,T[j],Vector3(V[j*3],V[j*3+1],V[j*3+2]))
					"s": an.scale_track_insert_key(i,T[j],Vector3(V[j*3],V[j*3+1],V[j*3+2]))
					"r": an.rotation_track_insert_key(i,T[j],Quaternion(V[j*4],V[j*4+1],V[j*4+2],V[j*4+3]).normalized())
					"f": an.track_insert_key(i,T[j],V[j])
					"c": an.track_insert_key(i,T[j],Color(V[j*4],V[j*4+1],V[j*4+2],V[j*4+3]))
			ks.append({"p":0,"r":1,"s":2}.get(q[0],3))
		clips[n]={a=an,tr=trs,k=ks,loop=bool(c.loop)}
	return clips[n]
func val(v,m:Dictionary):
	if v is Dictionary:
		if v.has("$r"): return m.get(int(v["$r"]))
		if v.has("$v"): return Vector3(v["$v"][0],v["$v"][1],v["$v"][2])
		if v.has("$c"): return Color(v["$c"][0],v["$c"][1],v["$c"][2],v["$c"][3])
		if v.has("$m"): return mat(v["$m"])
		if v.has("$s"): return v["$s"]
		if v.has("$t"): return tex(v["$t"])
		if v.has("$p"): return v["$p"]
		if v.has("$sh"): return v["$sh"]
		var o:={}
		for k in v: o[k]=val(v[k],m)
		return o
	if v is Array: return v.map(func(x): return val(x,m))
	return v
func build(list:Array,parent:Node3D,m:Dictionary)->Array:
	var bt:={}; var all:=[]
	for g in list:
		var n:=GO.new(); n.w=self; n.id=int(g.id); n.uname=g.name; n.name="g%d"%n.id if parent==self else "p"; n.on=bool(g.on); n.visible=n.on
		n.lp=Vector3(g.p[0],g.p[1],g.p[2]); n.lq=Quaternion(g.q[0],g.q[1],g.q[2],g.q[3]).normalized(); n.ls=Vector3(g.s[0],g.s[1],g.s[2]); n.apply()
		bt[int(g.t)]=n; m[int(g.t)]=n; m[n.id]=n; all.append([n,g])
	var roots:=[]
	for x in all: if int(x[1].par)==0: parent.add_child(x[0]); roots.append(x[0])
	for x in all: for c in x[1].ch: if bt.has(int(c)): x[0].add_child(bt[int(c)])
	var late:=[]
	for x in all:
		var n:GO=x[0]
		for c in x[1].c:
			var k:String=c.k; var o:Comps.C=null
			if k in ["MeshRenderer","SkinnedMeshRenderer","SpriteRenderer","Image"]:
				var r:=Comps.R.new(); o=r; r.mi=MeshInstance3D.new(); r.ord=int(c.get("ord",0)); r.mi.cast_shadow=0; r.mi.gi_mode=0
				if k=="SpriteRenderer" or k=="Image":
					r.mats=[UMat.new()]
					if c.get("sp")!=null:
						r.sp=c.sp; r.mi.mesh=spr_mesh(c.sp); r.mats[0].setp("tex",tex(d.spr[c.sp].tex))
						if k=="Image": var z=d.spr[c.sp].sz; var q=x[1].get("rect",z); r.mi.scale=Vector3(q[0]/z[0],q[1]/z[1],1)
						else: r.mi.scale=Vector3(-1 if c.flip[0] else 1,-1 if c.flip[1] else 1,1)
					var mm=c.get("mat"); if mm!=null and mm!="sprite": r.mats[0].p["mcol"]=mat(mm).color
					r.color=Color(c.c[0],c.c[1],c.c[2],c.c[3])
				else: r.mats=c.mats.map(func(q): return mat(q)); r.mi.mesh=mesh(c.get("mesh"))
				if c.get("static",0): r.mi.top_level=true
				late.append([r,c,n])
			elif k=="Animator":
				if c.ctrl!=null: o=Comps.Anim.new(); o.setup_later=c.ctrl
			elif k=="Clip" or k=="Spine": o=Comps.Book.new(); o.b=d.book[c.book]; o.spine=k=="Spine"; o.auto=bool(c.get("auto",0)); o.loop=bool(c.get("loop",1)) if k=="Spine" else c.wrap==1; o.ts=c.get("ts",1.0); o.po=Vector3(c.po[0],c.po[1],0) if c.has("po") else Vector3.ZERO
			elif Comps.REG.has(k): o=Comps.REG[k].new()
			elif c.has("f"): o=Comps.C.new()
			if o==null: continue
			o.kind=k; o.go=n; o.w=self; o.id=int(c.id); o.enabled=bool(c.on); n.comps.append(o); m[o.id]=o
			o.upd=o.has_method("update") and Comps.REG.has(k)
			if c.has("f"): o.set_meta("raw",c.f)
	for x in all:
		for o in x[0].comps:
			if o.has_meta("raw"): o.f=val(o.get_meta("raw"),m); o.remove_meta("raw"); o.f.merge(Comps.DEF.get(o.kind,{}))
			if o is Comps.Anim: o.setup(d.ctrl[o.setup_later])
	for l in late:
		var r:Comps.R=l[0]; l[2].add_child(r.mi)
		if l[1].k=="SkinnedMeshRenderer" and r.mi.mesh:
			r.skel=RenderingServer.skeleton_create(); var bl=l[1].bones; RenderingServer.skeleton_allocate_data(r.skel,bl.size())
			for i in bl.size():
				var b=d.mesh[l[1].mesh].bp[i]; r.bones.append(m[int(bl[i])]); r.bp.append(Transform3D(Vector3(b[0],b[4],b[8]),Vector3(b[1],b[5],b[9]),Vector3(b[2],b[6],b[10]),Vector3(b[3],b[7],b[11])))
			RenderingServer.instance_attach_skeleton(r.mi.get_instance(),r.skel); r.mi.top_level=true; r.mi.transform=Transform3D.IDENTITY; r.mi.custom_aabb=AABB(Vector3(-300,-300,-300),Vector3(600,600,600))
		r.mi.visible=r.enabled; r.apply_mats()
	for x in all: for o in x[0].comps: if o is Comps.Book: o.setup()
	return roots
func spawn(p,parent:GO)->GO:
	if p==null or d.pre.get(p)==null: return null
	var m:={}; var r:=build(d.pre[p],parent,m)
	if r.is_empty(): return null
	r[0]._live(parent.live and r[0].on); return r[0]
func destroy(g:GO):
	g._live(false); g.queue_free(); listd=true
func reparent_go(g:GO,p:GO): g.get_parent().remove_child(g); p.add_child(g); if g.on: g._live(p.live)
func one(k:String):
	for o in byid.values(): if o is Comps.C and o.kind==k: return o
	return null
func all(k:String)->Array: return byid.values().filter(func(o): return o is Comps.C and o.kind==k)
func named(n:String)->GO:
	for o in byid.values(): if o is GO and o.uname==n: return o
	return null
func campos()->Vector3: return cam.global_position
func xlr(v): return yaw>v and pyaw<=v
func xrl(v): return yaw<v and pyaw>=v
const FLOOR:=4.0/255.0   # the original's clear color; removed so empty space is true black like the art
func bg(c:Color): env.background_color=Color(clampf(c.r-FLOOR,0,1),clampf(c.g-FLOOR,0,1),clampf(c.b-FLOOR,0,1))
func recenter(turn:=false):
	if not origin: return
	var l:=cam.transform; var b:=origin.basis
	if turn and xr: var f:=-l.basis.z; b=Basis(Vector3.UP,-atan2(-f.x,-f.z))
	origin.transform=Transform3D(b,-(b*l.origin))
func fade(a:Color,b:Color,dur:float):
	var x:=0.0; fader.visible=true
	while x<dur: fadem.set_shader_parameter("col",UMat.v4(a.lerp(b,x/dur))); x+=await tick
	fadem.set_shader_parameter("col",UMat.v4(b)); fader.visible=b.a>0
func apply_sky():
	var sm=one("SkyboxManager"); var s=sm.f.skyboxSphere; sky2n.visible=false
	match act:
		1: s.go.set_active(true); s.set_mat(sm.f.skyboxes[0])
		2: s.go.set_active(false); sky2n.visible=true
		5: s.go.set_active(true); s.set_mat(sm.f.skyboxes[1])
		_: s.go.set_active(false)
	print("[sky] act ",act," song ",song); act+=1
func vpath(p)->String: return "res://media/"+str(p).replace(" ","_").replace(".mp4",".ogv")
func video_ready(p):   # open the file early so the act change doesn't hitch
	if vids.has(p): return
	var st:=VideoStreamTheora.new(); st.file=vpath(p); var v:=VideoStreamPlayer.new(); v.stream=st; v.volume_db=-80; v.expand=true; v.visible=false; $V.add_child(v); vids[p]=v
	v.play(); v.paused=true
func video(p,_s):
	video_ready(p); var v=vids[p]
	if v.has_meta("t0"): v.stop(); v.play()
	v.paused=false; v.set_meta("t0",song)
func video_stop(p): if vids.has(p): vids[p].stop()
func vtex(p): return vids[p].get_video_texture() if vids.has(p) and vids[p].has_meta("t0") and vids[p].is_playing() else null
func anim_event(g:GO,e):
	for c in g.comps:
		if c.has_method(e[1]):
			if c.get_method_argument_count(e[1])==0: c.call(e[1])
			elif e[1]=="SetDancer1Renderer": c.call(e[1],e[3])
			else: c.call(e[1],e[2])
			return
	print("[event?] ",g.uname," ",e)
# ---- timeline (TimelineEvents.cs)
func basic(k:int):
	var f=tl.f
	match sections:
		2:
			if k==2: f.pianoHandler.comps.map(func(c): c.ev(k)); f.heartHandler.comps.map(func(c): c.ev(k))
			elif k==12: f.act1Emergence.fire()
		3:
			if k==5: f.act2DanceParticles.comps.map(func(c): c.ev(k))
			elif k==12: f.act2Emergence.fire()
			else:
				f.act2SkyBoxAnimators.comps.map(func(c): c.ev(k))
				for g in f.act2BandLights: g.comps.map(func(c): c.ev(k))
		4:
			if k==12: f.act3Emergence.fire()
			else: f.act3Flashes.comps.map(func(c): c.ev(k))
func trig(g:int,k:int):
	var f=tl.f
	if k==1:
		match sections:
			2: if g==15: f.windcock.comp("Animator").set_trigger("Play"); f.windcock.comp("splineMove").StartMove()
			3:
				match g:
					17: f.freddieAct1.comps.map(func(c): c.ev(g)); f.act2DanceController.comps.map(func(c): c.trg(g))
					18: f.act2DanceController.comps.map(func(c): c.trg(g))
					9: for o in f.act2ParticleContainers: o.set_active(true)
					8: for o in f.act2ParticleContainers: o.set_active(false)
					6: for o in f.act2JumbotronLights: o.comp("JumbotronFlashes").f.useGuitar=true
					5: for o in f.act2JumbotronLights: o.comp("JumbotronFlashes").f.useGuitar=false
					_: f.act2BandController.comps.map(func(c): c.trg(g))
			4: if g==22: one("GafManager").act3()
			6: if g==4: credits()
	elif sections==4 and k==16: f.act3Flashes.comps.map(func(c): c.trg(g))
func credits():
	var f=tl.f; await wait(4); await fade(Color(0,0,0,0),Color.BLACK,1)
	for a in f.acts: a.set_active(false)
	f.reverseSphere.set_active(false); sky2n.visible=false; bg(Color.BLACK); recenter(); f.credits.set_active(true)
	for p in one("CreditScreenController").f.creditsPanels: if p: p.set_active(true)
	one("CreditPanelChooser").reset(); await fade(Color.BLACK,Color(0,0,0,0),2); ended=true; await wait(25); finished.emit()
func setup(xrmode:bool):
	xr=xrmode; d=JSON.parse_string(FileAccess.get_file_as_string("res://data/scene.json")); geo=FileAccess.get_file_as_bytes("res://data/geo.bin")
	var im:=Image.create(4,4,false,Image.FORMAT_RGB8); black=ImageTexture.create_from_image(im); gtr=sl(d.guitar).to_float32_array()
	var cl:=CanvasLayer.new(); cl.name="V"; add_child(cl)
	build(d.gos,self,byid); tl=one("TimelineEvents")
	var we:=WorldEnvironment.new(); env=Environment.new(); env.background_mode=Environment.BG_COLOR; env.ambient_light_source=Environment.AMBIENT_SOURCE_DISABLED; we.environment=env; add_child(we); bg(Color(.0157,.0157,.0157))
	rig=named("GvrMain9.1"); origin=XROrigin3D.new() if xr else Node3D.new(); rig.add_child(origin); cam=XRCamera3D.new() if xr else Camera3D.new(); cam.near=.05; cam.far=4000; cam.fov=90; origin.add_child(cam); cam.make_current()
	for n in ["Persistent Overlay Canvas","3D Pause Menu Pivot","Camera UI","Loading Canvas","GvrReticle","2D Credits Canvas"]:
		var g:=named(n); if g: g.on=false; g.visible=false
	fadem=ShaderMaterial.new(); fadem.shader=UMat.shader("fade"); fadem.render_priority=127; fadem.set_shader_parameter("col",Vector4(0,0,0,1)); fader=ball(fadem,.5)
	sky2=ShaderMaterial.new(); sky2.shader=UMat.shader("sky2"); sky2.render_priority=-128; sky2.set_shader_parameter("cube",cube("act2")); sky2n=ball(sky2,1900); sky2n.visible=false; cam.remove_child(sky2n); add_child(sky2n)   # world-locked: only its position follows the viewer
	for n in d.clip: clip(n)
	for m in all("MediaPlayer"): video_ready(m.f.m_VideoPath)
	for g in get_children(): if g is GO and g.on: g._live(true)
	step(0.0)
	for a in tl.f.acts: a.set_active(false)
	tl.f.credits.set_active(false); step(0.0)
func ball(m,r)->MeshInstance3D:
	var s:=SphereMesh.new(); s.radius=r; s.height=r*2; s.radial_segments=32; s.rings=16; var i:=MeshInstance3D.new(); i.mesh=s; i.material_override=m; i.extra_cull_margin=16384; i.cast_shadow=0; cam.add_child(i); return i
func flush():
	while dirty.size():
		var a:=dirty; dirty=[]
		for g in a: if is_instance_valid(g): g.apply()
func relist():
	listd=false; active.clear(); anims.clear(); books.clear(); skins.clear()
	_walk(self)
func _walk(n):
	for g in n.get_children():
		if not(g is GO) or not g.live: continue
		for c in g.comps:
			if c is Comps.R:
				if c.skel.is_valid(): skins.append(c)
				continue
			if not c.enabled: continue
			if c is Comps.Anim: anims.append(c)
			elif c is Comps.Book: books.append(c)
			else: active.append(c)
		_walk(g)
func step(dt:float):
	if sky2n: sky2n.global_position=cam.global_position
	t+=dt; look=-cam.global_transform.basis.z; pyaw=yaw_raw; yaw_raw=fposmod(rad_to_deg(atan2(look.x,-look.z)),360); yaw=yaw_raw
	if pyaw-yaw>180: pyaw-=360
	elif pyaw-yaw<-180: yaw-=360
	if playing:
		while bi<d.basic.size() and d.basic[bi][0]<=song:
			var k:=int(d.basic[bi][1]); bi+=1
			if k==0: var h=tl.f.actHandlers[sections]; sections+=1; h.fire()
			else: basic(k)
		while ti<d.trig.size() and d.trig[ti][0]<=song: ti+=1; trig(int(d.trig[ti-1][1]),int(d.trig[ti-1][2]))
		guitar=gtr[clampi(int(song*60),0,gtr.size()-1)]
	for x in timers.duplicate(): if x.t<=t: timers.erase(x); x.go.emit()
	tick.emit(dt)
	if listd: relist()
	for c in active.duplicate(): if not c.started and c._act: c.started=true; c.start()
	if listd: relist()
	for a in anims.duplicate(): if a._act: a.adv(dt)
	flush()
	for c in active.duplicate(): if c.upd and c._act and c.started: c.update(dt)
	flush()
	for b in books: b.adv(dt)
	for s in skins: if s.enabled and s.mi.is_visible_in_tree(): s.skin()
	for m in psy: var o=m.get_ref(); if o: o.setp("tm",t)

func launch():   # what the original Play button did: fade in and start the blink / iris fly-in
	one("UIPlayButton").f.iris.comp("Animator").enabled=true; fade(Color.BLACK,Color(0,0,0,0),1.0)
func hide_splash():
	for g in get_children(): if g is GO and g.uname=="Splash": g.set_active(false)
