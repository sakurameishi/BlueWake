extends SceneTree
const Keys=preload("res://bindings.gd")
var checks:=0
var failed:=0

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		print("FAIL ",label)
		failed+=1

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	var file:="user://test-weapons-"+str(OS.get_process_id())+".cfg"
	var game:={"headless":true,"hints":null}
	for classic in [false,true]:
		var cfg:=ConfigFile.new()
		cfg.set_value("profile","classic",classic)
		var old:={"wheel_up":[-4,0,0],"wheel_down":[-5,0,0],"drop":[-2,KEY_SPACE,-209],
			"prev_weapon":[0 if classic else KEY_Z,0,-109],"next_weapon":[0 if classic else KEY_C,0,-110],
			"gunsight":[KEY_0,0,0],"rocket":[KEY_1,0,0],"bomb":[KEY_2,0,0],"torpedo":[KEY_3,0,0]}
		for id in old:cfg.set_value("actions",id,old[id])
		check(cfg.save(file)==OK,"write old layout")
		var k=Keys.new(game,file)
		check(k.classic==classic and not k.custom,"old defaults become new defaults")
		for ctx in ["flying","deck","online","online_deck"]:
			for i in 4:
				var key:=InputEventKey.new()
				key.pressed=true
				key.keycode=KEY_1+i
				check(k.action(key,ctx)==["gunsight","rocket","bomb","torpedo"][i],ctx+" "+str(i+1))
			for button in [1,2,4,5]:
				var ev:=InputEventMouseButton.new()
				ev.pressed=true
				ev.button_index=button
				check(k.action(ev,ctx)=={1:"shoot",2:"aim",4:"prev_weapon",5:"next_weapon"}[button],ctx+" mouse "+str(button))
		# Custom keys on either side of the new weapon rows must take
		# precedence over a colliding default without affecting other contexts.
		cfg.set_value("actions","level",[KEY_4,0,0])
		cfg.set_value("actions","bomb",[0,KEY_T,0])
		cfg.set_value("actions","drop",[-3,0,-209])
		cfg.set_value("actions","target",[-2,-4,-112])
		cfg.set_value("actions","wheel_up",[0,0,0])
		check(cfg.save(file)==OK,"write custom layout")
		k=Keys.new(game,file)
		check(k.custom and k.slot("level",0)==KEY_4 and k.slot("torpedo",0)==0,"custom number wins")
		check(k.slot("bomb",0)==0 and k.slot("bomb",1)==KEY_T,"unbound primary and changed secondary")
		check(k.slot("target",0)==-2 and k.slot("aim",0)==0 and k.slot("drop",0)==-3 and k.slot("drop",1)==0,"custom aim conflict")
		check(k.slot("target",1)==-4 and k.slot("prev_weapon",1)==0 and k.slot("next_weapon",1)==-5,"custom wheel conflict")
		check(k.slot("scroll_up",0)==-4 and k.slot("exit_inspect",0)==-2 and k.slot("mission4",0)==KEY_4,"unrelated contexts")
		check(k.bind("gunsight",0,KEY_0) and k.bind("next_weapon",1,0),"opt back into legacy keys")
		k=Keys.new(game,file)
		check(k.slot("gunsight",0)==KEY_0 and k.slot("next_weapon",1)==0,"no repeated upgrade on save")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	print("WEAPON MIGRATION ",checks-failed," / ",checks)
	quit(0 if failed==0 else 1)
