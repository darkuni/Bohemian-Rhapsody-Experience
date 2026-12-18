class_name UMat extends RefCounted
static var sh:={}
const MAP={"Unlit/Color":"opaque","Unlit/Texture":"opaque","Unlit/ColorAlpha":"alpha","Unlit/AddBlendColorAlpha":"add","Unlit/ColorAdditive":"opaque_add","Enosis/Psychedelic":"psy","Enosis/CrownPsy":"crown","Spine/Skeleton":"book","GAF/GAFObjectsGroup":"book","Skybox/Cubemap":"sky","builtin10753":"sprite","Sprites/Default":"sprite"}
const PN={"_MainTex":"tex","_GlowTex":"glow"}
const FN={"_AmpMultiplier":"amp","_Sinusoidal":"sinu","_HueShift":"hue","_Sat":"sat","_Val":"val","_Saturation":"satur","_Blending":"blending"}
var name:=""; var kind:="sprite"; var p:={}; var v:={}; var kids:=[]
var color:Color=Color.WHITE: set=_c
func _c(c): color=c; setp("mcol" if kind=="sprite" else "col",c)
static func shader(k:String)->Shader:
	if not sh.has(k): sh[k]=load("res://shaders/%s.gdshader"%k)
	return sh[k]
static func from(d:Dictionary,w)->UMat:
	var m:=UMat.new(); m.name=d.name; m.kind=MAP.get(d.shader,"opaque")
	if not MAP.has(d.shader): push_warning("shader? "+d.shader)
	for k in d.tex:
		if PN.has(k):
			var t=d.tex[k]
			if t[0]!=null: m.p[PN[k]]=w.tex(t[0])
			if k=="_MainTex": m.p["st"]=Vector4(t[1],t[2],t[3],t[4])
	for k in d.f: if FN.has(k): m.p[FN[k]]=d.f[k]
	if m.kind in ["psy","crown"]: w.psy.append(weakref(m))
	if m.kind=="sky":
		var t=d.c.get("_Tint",[.5,.5,.5,.5]); m.p["tint"]=Vector4(t[0],t[1],t[2],t[3]); m.p["expo"]=d.f.get("_Exposure",1.0)
		var cn={"act1_sb":"act1","act5_sb":"act5"}.get(d.name,"")
		if cn=="": m.p["tint"]=Vector4(0,0,0,1)
		if cn!="": m.p["cube"]=w.cube(cn); m.p["has"]=true
	elif d.shader!="GAF/GAFObjectsGroup" and d.shader!="Unlit/Texture":
		var c=d.c.get("_Color",[1,1,1,1]); m.color=Color(c[0],c[1],c[2],c[3])
	return m
static func v4(x): return Vector4(x.r,x.g,x.b,x.a) if x is Color else x   # Vulkan would gamma-convert a Color a second time
func setp(k:String,x):
	x=v4(x)
	p[k]=x
	if k=="tex" or k=="st": for q in kids: var o=q.get_ref(); if o: o.setp(k,x)
	for s in v.values(): s.set_shader_parameter(k,x)
func set_kind(k:String):
	if kind==k: return
	kind=k
	for s in v.values(): s.shader=shader(k)
func inst(w)->UMat:
	var m:=UMat.new(); m.name=name; m.kind=kind; m.p=p.duplicate(); m.color=color
	if kind in ["psy","crown"]: w.psy.append(weakref(m))
	kids.append(weakref(m)); return m
func get_mat(prio:int)->ShaderMaterial:
	if not v.has(prio):
		var s:=ShaderMaterial.new(); s.shader=shader(kind); s.render_priority=-128 if kind=="sky" else clampi(prio,-127,120)
		for k in p: s.set_shader_parameter(k,v4(p[k]))
		v[prio]=s
	return v[prio]
