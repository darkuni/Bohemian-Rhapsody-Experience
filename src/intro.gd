class_name Intro extends Node3D
# The original app's opening screens, in its order, at its sizes (its canvas was 800 wide) and with its fades.
# The "360 video / Cardboard" chooser is left out: here it is always VR.
signal finished
const W:=800.0
#            picture       seconds  size on the 800x450 canvas   cross-fade from the previous one
var SEQ:=[["google",      3.0,  Vector2(334.4,70.0),  false],
			["enosis",      3.0,  Vector2(190.4,190.4), false],
			["experiment",  5.0,  Vector2(800,450),     false],
			["trivia_B0",   5.0,  Vector2(800,450),     false],
			["trivia_A1",   5.0,  Vector2(800,450),     true],
			["headphones",  5.0,  Vector2(800,450),     false],
			["crest",       5.0,  Vector2(276.4,228.8), false],
			["title",       0.0,  Vector2(800,450),     false]]   # 0 = waits for a button
var w:World; var i:=-1; var t:=0.0; var phase:=""; var skip:=false; var cur:MeshInstance3D; var prev:MeshInstance3D; var tex:=[]
# trivia: "" = band then stage; "random" = two at random, as the original did; "all" = every card
func _init(world:World,trivia:=""):
	w=world
	var all:=["trivia_B0","trivia_A1","trivia_A0","trivia_C0","trivia_C1"]
	if trivia=="random": var r:=["trivia_A0","trivia_A1","trivia_B0","trivia_A1","trivia_C0","trivia_C1"]; r.shuffle(); all=[r[0],r[1] if r[1]!=r[0] else r[2]]
	if trivia in ["random","all"]:
		var a:=SEQ.slice(0,3)
		for k in all.size(): a.append([all[k],5.0,Vector2(800,450),k>0])
		SEQ=a+SEQ.slice(5)
	for s in SEQ: tex.append(load("res://intro/%s.ctex"%s[0]))
func start(): w.hide_splash(); phase="wait"; t=0
func card(k:int)->MeshInstance3D:
	var q:=QuadMesh.new(); q.size=SEQ[k][2]/W; var m:=ShaderMaterial.new(); m.shader=UMat.shader("sprite"); m.render_priority=100+k; m.set_shader_parameter("tex",tex[k])
	var o:=MeshInstance3D.new(); o.mesh=q; o.material_override=m; o.cast_shadow=0; add_child(o); alpha(o,0); return o
func alpha(o,a:float): if o: o.material_override.set_shader_parameter("col",Vector4(1,1,1,clampf(a,0,1)))
func drop(): if prev: prev.queue_free(); prev=null
func go(): skip=phase!="wait"
func next():
	i+=1; skip=false; t=0; phase="in"; prev=cur
	if not SEQ[i][3]: drop(); w.recenter(true)   # the screen is dark: put it back in front of the viewer
	cur=card(i)
func step(dt:float):
	if phase=="": return
	if w.xr: scale=Vector3.ONE*3.4; position=Vector3(0,0,-3)
	else:
		var v:Vector2=get_viewport().get_visible_rect().size; scale=Vector3.ONE*2.0; position=Vector3(0,0,-maxf(2.0*450/W*.5,2.0*.5*v.y/v.x))
	t+=dt; var last:=i==SEQ.size()-1
	match phase:
		"wait":   # give the headset a moment to report where it is
			if t>.8: next()
		"in":
			var d:=.8 if SEQ[i][3] else .25
			alpha(cur,t/d); if t>=d: phase="hold"; t=0; drop()
		"hold":
			if skip or (not last and t>=SEQ[i][1]):
				skip=false
				if not last and SEQ[i+1][3]: next()
				else: phase="out"; t=0
		"out":
			var d:=1.0 if last else .25
			alpha(cur,1-t/d)
			if t>=d:
				if last: phase=""; visible=false; finished.emit()
				else: next()
