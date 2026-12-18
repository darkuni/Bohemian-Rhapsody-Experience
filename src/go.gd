class_name GO extends Node3D
var w; var id:=0; var tid:=0; var uname:=""; var on:=true; var live:=false
var comps:Array=[]; var woke:=false
var lp:=Vector3.ZERO: set=_p
var lq:=Quaternion.IDENTITY: set=_q
var ls:=Vector3.ONE: set=_s
var _d:=false
func _p(v): lp=v; _m()
func _q(v): lq=v; _m()
func _s(v): ls=v; _m()
func _m():
	if not _d: _d=true; w.dirty.append(self)
func apply():
	_d=false
	transform=Transform3D(Basis(lq)*Basis.from_scale(ls),lp)
func gp()->GO: return get_parent() as GO
func grot()->Quaternion:
	var q:=lq; var p:=gp()
	while p: q=p.lq*q; p=p.gp()
	return q
func set_grot(q:Quaternion):
	var p:=gp(); lq=(p.grot().inverse()*q).normalized() if p else q
func gpos()->Vector3: return global_position
func set_gpos(v:Vector3):
	var p:=gp()
	if p:
		var t:=p.global_transform
		if absf(t.basis.determinant())<1e-12: return
		lp=t.affine_inverse()*v
	else: lp=v
func look(t:Vector3):
	var d:=t-global_position
	if d.length_squared()<1e-8: return
	d=d.normalized(); set_grot(Basis.looking_at(d,Vector3.UP if absf(d.y)<.9999 else Vector3.FORWARD).get_rotation_quaternion())
func set_active(b:bool):
	if b==on: return
	on=b; visible=b
	var p:=gp()
	if p==null or p.live: _live(b)
func _live(b:bool):
	if live==b: return
	live=b
	if b and not woke:
		woke=true
		for c in comps: c.awake()
	for c in comps.duplicate(): c.live_changed(b)
	for k in get_children():
		if k is GO and k.on: k._live(b)
	w.listd=true
func comp(k:String):
	for c in comps: if c.kind==k: return c
	return null
func rend():
	for c in comps: if c is Comps.R: return c
	return null
func find_all(k:String,out:=[])->Array:
	for c in comps: if c.kind==k or (k=="R" and c is Comps.R): out.append(c)
	for n in get_children(): if n is GO: n.find_all(k,out)
	return out
func first(k:String):
	var a:=find_all(k); return a[0] if a.size() else null
func at(path:String)->GO:
	if path=="": return self
	var g:GO=self
	for s in path.split("/"):
		var f:GO=null
		for n in g.get_children(): if n is GO and n.uname==s: f=n; break
		if f==null: return null
		g=f
	return g
