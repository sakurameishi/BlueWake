extends SceneTree
func _initialize():
	var to:String = OS.get_cmdline_user_args()[0]
	var p := PCKPacker.new()
	var err = p.pck_start(to.path_join("BlueWake.pck"))
	if err!=OK:
		quit(2)
		return
	for file in DirAccess.get_files_at("res://"):
		if file.get_extension() in ["gd","tscn","gdshader","png","godot","wav"]:
			var full := "res://"+file
			var result:=p.add_file(full,full)
			print(file," ",result)
			if result!=OK:
				quit(3)
				return
	var notice:=FileAccess.open(to.path_join("Godot-LICENSE.txt"),FileAccess.WRITE)
	notice.store_string("Godot Engine "+Engine.get_version_info().string+"\n\n"+Engine.get_license_text()+"\n\n")
	var licenses:=Engine.get_license_info()
	for record in Engine.get_copyright_info():
		notice.store_line(record.name)
		for part in record.parts:
			for cr in part.copyright: notice.store_line("  "+cr)
			notice.store_line(part.license+"\n")
	for key in licenses:
		notice.store_string("\n"+key+"\n\n"+licenses[key]+"\n\n")
	notice.close()
	quit(p.flush())
