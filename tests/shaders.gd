extends SceneTree
# Draws every shader on a checkered card and saves a picture, to see that this machine's graphics driver accepts them.
# godot --path . -s tests/shaders.gd -- out.png
# Each card's two checker colors are compared with WANT (from Vulkan on Linux); a mismatch exits with an error.
const WANT:={"add":[[255, 166, 89], [89, 144, 255]], "alpha":[[255, 151, 46], [46, 125, 255]], "book":[[255, 151, 46], [46, 125, 255]], "crown":[[213, 160, 108], [81, 121, 186]], "fade":[[255, 255, 255], [255, 255, 255]], "opaque":[[255, 151, 46], [46, 125, 255]], "opaque_add":[[255, 255, 255], [255, 255, 255]], "psy":[[213, 160, 108], [81, 121, 186]], "sky":[[125, 125, 125], [125, 125, 125]], "sky2":[[0, 0, 0], [0, 0, 0]], "sprite":[[255, 151, 46], [46, 125, 255]]}
func _initialize():
	var w:=Node3D.new(); root.add_child(w); var c:=Camera3D.new(); c.position=Vector3(0,0,6); w.add_child(c); c.make_current()
	var im:=Image.create(64,64,false,Image.FORMAT_RGBA8)
	for y in 64: for x in 64: im.set_pixel(x,y,Color(1,.6,.2) if (x/8+y/8)%2==0 else Color(.2,.5,1))
	var t:=ImageTexture.create_from_image(im); var n:=0
	for f in DirAccess.get_files_at("res://shaders"):
		if not f.ends_with(".gdshader"): continue
		var s:Shader=load("res://shaders/"+f); var m:=ShaderMaterial.new(); m.shader=s
		for u in s.get_shader_uniform_list():
			if u.type==TYPE_OBJECT and "2D" in str(u.hint_string): m.set_shader_parameter(u.name,t)
			if u.type==TYPE_VECTOR4 and u.name=="col": m.set_shader_parameter(u.name,Vector4(1,1,1,1))
		var q:=QuadMesh.new(); q.size=Vector2(1.4,1.4); var o:=MeshInstance3D.new(); o.mesh=q; o.material_override=m; o.position=Vector3((n%5-2)*1.6,1.6-(n/5)*1.6,0); o.name=f.get_basename(); w.add_child(o); n+=1
	for i in 20: await process_frame
	var p:=root.get_texture().get_image(); var a:=OS.get_cmdline_user_args(); p.save_png(a[0] if a.size() else "shaders.png")
	print("BC7 pictures: ","native" if RenderingServer.has_os_feature("bptc") else "unpacked on load")
	print("drawn with ",RenderingServer.get_video_adapter_name()," / ",RenderingServer.get_current_rendering_method()," / ",RenderingServer.get_current_rendering_driver_name()," ",p.get_size())
	var bad:=0
	for o in w.get_children():
		if not o is MeshInstance3D: continue
		var got:=[]
		for dx in [-.0875,.0875]:   # centers of two neighboring checks
			var v:=c.unproject_position(o.position+Vector3(dx,.0875,0))*Vector2(p.get_size())/root.get_visible_rect().size; var q:=p.get_pixelv(Vector2i(v)); got.append([q.r8,q.g8,q.b8])
		var f:String=o.name; var ok:=WANT.has(f)
		if ok: for i in 2: for k in 3: ok=ok and absi(got[i][k]-WANT[f][i][k])<=6
		print("ok   " if ok else "DIFF ",f," ",got); bad+=0 if ok else 1
	print("shaders differing: ",bad); quit(1 if bad else 0)
