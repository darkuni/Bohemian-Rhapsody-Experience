extends SceneTree
# Draws every shader on a checkered card and saves a picture, to see that this machine's graphics driver accepts them.
# godot --path . -s tests/shaders.gd -- out.png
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
		var q:=QuadMesh.new(); q.size=Vector2(1.4,1.4); var o:=MeshInstance3D.new(); o.mesh=q; o.material_override=m; o.position=Vector3((n%5-2)*1.6,1.6-(n/5)*1.6,0); w.add_child(o); print("shader ",n," ",f); n+=1
	for i in 20: await process_frame
	var p:=root.get_texture().get_image(); var a:=OS.get_cmdline_user_args(); p.save_png(a[0] if a.size() else "shaders.png")
	var lit:=0
	for y in range(0,p.get_height(),8): for x in range(0,p.get_width(),8): if p.get_pixel(x,y).get_luminance()>.45: lit+=1
	print("drawn with ",RenderingServer.get_video_adapter_name()," / ",RenderingServer.get_current_rendering_method()," / ",RenderingServer.get_current_rendering_driver_name()," bright samples ",lit); quit()
