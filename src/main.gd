extends Node3D
var w:World; var ap:AudioStreamPlayer; var syn:AudioStreamSynchronized; var xr:XRInterface; var started:=false; var sim:=false; var args:={}; var yawp:=Vector2.ZERO; var intro:Intro; var paused:=false; var last:=0.0
func _ready():
	for a in OS.get_cmdline_user_args(): var q:=a.trim_prefix("--").split("="); args[q[0]]=q[1] if q.size()>1 else "1"
	sim=args.has("sim"); xr=XRServer.find_interface("OpenXR"); var isx:=false
	if xr and not sim and (xr.is_initialized() or xr.initialize()):
		isx=true; DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED); get_viewport().use_xr=true
		var r:float=xr.get_display_refresh_rate(); if r>0: Engine.physics_ticks_per_second=int(r)
		xr.pose_recentered.connect(func(): w.recenter())
	if not mount_data(): missing(isx); return
	w=World.new(); add_child(w); var t0:=Time.get_ticks_msec(); w.setup(isx); print("built in ",Time.get_ticks_msec()-t0," ms xr=",isx)
	if isx:
		for h in ["left_hand","right_hand"]: var c:=XRController3D.new(); c.tracker=h; w.origin.add_child(c); c.button_pressed.connect(func(b): press(b))
	if sim: run_sim(); return
	syn=AudioStreamSynchronized.new(); syn.stream_count=13; var i:=0
	for n in N: syn.set_sync_stream(i,AudioStreamOggVorbis.load_from_file("res://media/%s.ogg"%n)); i+=1
	ap=AudioStreamPlayer.new(); ap.stream=syn; add_child(ap); ap.finished.connect(func(): w.song=400.0)
	intro=Intro.new(w,args.get("trivia","")); w.rig.add_child(intro); intro.finished.connect(begin); w.fade(Color.BLACK,Color(0,0,0,0),.1); w.finished.connect(func(): get_tree().quit())
	if args.has("auto"): w.hide_splash(); begin()
	else: intro.start()
const DATA:="BoRhapVR-data.pck"
func mount_data()->bool:   # the converter makes this file from your own copy of the original app
	if FileAccess.file_exists("res://data/scene.json"): return true
	for p in [args.get("data",""),OS.get_executable_path().get_base_dir().path_join(DATA),"user://"+DATA]:
		if p!="" and FileAccess.file_exists(p) and ProjectSettings.load_resource_pack(p) and FileAccess.file_exists("res://data/info.json"): print("data: ",p); return true
	return false
func missing(isx:bool):
	push_error(DATA+" not found beside the program"); var o:Node3D=XROrigin3D.new() if isx else Node3D.new(); add_child(o); var c:Camera3D=XRCamera3D.new() if isx else Camera3D.new(); o.add_child(c); c.make_current()
	var e:=WorldEnvironment.new(); e.environment=Environment.new(); e.environment.background_mode=Environment.BG_COLOR; e.environment.background_color=Color.BLACK; add_child(e)
	var l:=Label3D.new(); l.text="One step left\n\n"+DATA+" is missing.\nRun bhe-converter with your own copy of\nThe Bohemian Rhapsody Experience (.xapk, or .apk and .obb).\n"+("It puts that file where this app looks for it." if OS.get_name()=="macOS" else "It makes that file. Keep it in this folder."); l.font_size=40; l.pixel_size=.0035; l.position=Vector3(0,0,-3); l.no_depth_test=true; add_child(l); need=l; need_cam=c
var need:Label3D; var need_cam:Camera3D; var need_t:=0.0
const N:=["w","x_mp","x_mn","x_sp","x_sn","y_mp","y_mn","y_sp","y_sn","z_mp","z_mn","z_sp","z_sn"]
func press(b):
	if need: return
	if b in ["by_button","menu_button"] and started: pause(); return
	if b in ["trigger_click","ax_button","grip_click","menu_button","by_button","primary_click"]:
		if not started: intro.go()
		elif paused: pause()
func begin():
	started=true; if not w.xr: Input.mouse_mode=Input.MOUSE_MODE_CAPTURED
	w.recenter(true); gains(); ap.play(float(args.get("from","0"))); w.playing=true; w.launch()
func pause(): paused=not paused; ap.stream_paused=paused; for v in w.vids.values(): if v.has_meta("t0"): v.paused=paused
func gains():
	var b:Basis=w.cam.global_transform.basis.orthonormalized(); var c:=[]
	for s in [-1.0,1.0]: var e:Vector3=b*Vector3(s*.94,0,-.34); c.append([-e.z,-e.x,e.y])
	syn.set_sync_stream_volume(0,linear_to_db(.55))
	for j in 3:
		var m:float=.275*(c[0][j]+c[1][j])*1.0; var s:float=.275*(c[0][j]-c[1][j])*1.0
		for k in 4: syn.set_sync_stream_volume(1+j*4+k,linear_to_db(maxf([m,-m,s,-s][k],.00001)))
func _process(dt):
	if need:   # keep the message in front of the viewer
		need_t+=dt
		if need_t>.8: var f:=-need_cam.global_transform.basis.z; f.y=0; need.global_position=need_cam.global_position+f.normalized()*3; need.look_at(2*need.global_position-need_cam.global_position); need_t=-1e9
		return
	if sim or paused: return
	dt=minf(dt,.1)
	if not w.xr and started:
		var j:=Vector2(Input.get_joy_axis(0,JOY_AXIS_RIGHT_X),Input.get_joy_axis(0,JOY_AXIS_RIGHT_Y))
		if j.length()>.15: yawp-=j*dt*2.2; yawp.y=clampf(yawp.y,-1.5,1.5); w.cam.rotation=Vector3(yawp.y,yawp.x,0)
	if not started: intro.step(dt)
	if started and not w.ended:
		gains()
		if ap.playing: var s:=ap.get_playback_position()+AudioServer.get_time_since_last_mix()-AudioServer.get_output_latency(); last+=dt; last=s if absf(s-last)>.06 else lerpf(last,s,.05); w.song=maxf(w.song,last)
		else: w.song+=dt
	w.step(dt)
	if args.has("log") and int(w.t*2)!=int((w.t-dt)*2): print("[rt] t=%.2f song=%.2f play=%.2f gain=%s fps=%d"%[w.t,w.song,ap.get_playback_position(),[0,1,2,3,4].map(func(i): return snappedf(db_to_linear(syn.get_sync_stream_volume(i)),.01)),Engine.get_frames_per_second()])
func _unhandled_input(e):
	if need and e is InputEventKey and e.keycode==KEY_ESCAPE: get_tree().quit()
	if sim or need: return
	if e is InputEventMouseMotion and started and not w.xr: yawp-=e.relative*.003; yawp.y=clampf(yawp.y,-1.5,1.5); w.cam.rotation=Vector3(yawp.y,yawp.x,0)
	if e.is_pressed() and not e.is_echo() and (e is InputEventMouseButton or e is InputEventKey or e is InputEventJoypadButton):
		if e is InputEventKey and e.keycode==KEY_ESCAPE: get_tree().quit()
		elif not started: intro.go()
		elif (e is InputEventKey and e.keycode==KEY_SPACE) or (e is InputEventJoypadButton and e.button_index==JOY_BUTTON_START): pause()
func run_sim():
	var shots:=[]; for s in args.get("shots","").split(","): var q:PackedStringArray=s.split("@"); shots.append([float(q[0]),float(q[1]) if q.size()>1 else 0.0,float(q[2]) if q.size()>2 else 0.0,float(q[3]) if q.size()>3 else 90.0])
	w.playing=true
	if not args.has("menu"): w.hide_splash()
	w.launch(); var dt:=1.0/float(args.get("fps","30")); var mx:=0; var tot:=0; var n:=0
	for s in shots:
		while w.song<s[0]:
			if w.song>s[0]-.2: w.cam.rotation=Vector3(deg_to_rad(s[2]),deg_to_rad(-s[1]),0)
			elif args.has("sweep"): w.cam.rotation=Vector3(sin(w.song*.7)*.4,-w.song*.9,0)
			w.song+=dt; var a:=Time.get_ticks_usec(); w.step(dt); a=Time.get_ticks_usec()-a; tot+=a; n+=1
			if a>mx: mx=a; if a>20000: print("slow step ",a/1000," ms at ",w.song)
			if n%30==0: await get_tree().process_frame
		w.cam.rotation=Vector3(deg_to_rad(s[2]),deg_to_rad(-s[1]),0)
		for k in w.vids:
			var v=w.vids[k]; var vp:float=w.song-v.get_meta("t0",0.0)
			if v.has_meta("t0") and vp>0 and vp<46: v.play(); v.stream_position=vp
		for k in 4: await get_tree().process_frame
		w.cam.fov=s[3]; await get_tree().process_frame; await RenderingServer.frame_post_draw; get_viewport().get_texture().get_image().save_png("%s/s_%06.1f_%d_%d.png"%[args.get("out","/tmp"),s[0],s[1],s[2]])
		if args.has("rends"):
			for o in w.byid.values(): if o is Comps.R and o.mi.mesh and o.mi.is_visible_in_tree():
				var a:AABB=o.mi.global_transform*o.mi.get_aabb(); print("[r] ",o.go.uname," ",o.kind," ",o.mats.map(func(m): return m.name+":"+m.kind+str(m.color) if m else "-")," c=",a.get_center()," sz=",a.size," ord",o.ord)
		if args.has("books"):
			for b in w.books:
				if b.r.mi.is_visible_in_tree() and not w.cam.is_position_behind(b.r.mi.global_position): print("[dump] ",b.go.uname," ",b.b.tex," f",b.fr," g=",b.r.mi.global_position," sc=",b.go.global_transform.basis.get_scale()," scr=",w.cam.unproject_position(b.r.mi.global_position)," par=",b.go.gp().uname if b.go.gp() else "")
		if args.has("dump"):
			for nn in args.dump.split("|"):
				for o in w.byid.values(): if o is GO and o.uname==nn and o.live: print("[dump] ",nn," fwd=",o.global_transform.basis.z.normalized()," live=",o.live," g=",o.global_position," basis ",o.global_transform.basis.get_scale()," r=",o.rend()!=null and o.rend().mi.global_position, o.rend()!=null and o.rend().mi.top_level)
		print("shot ",s," avg step us ",tot/maxi(n,1)," comps ",w.active.size()," anims ",w.anims.size()," draw ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)); tot=0; n=0
	get_tree().quit()
