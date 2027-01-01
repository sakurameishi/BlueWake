extends SceneTree
# Exercise the same input dispatch as the menu, without running the flight
# simulation, joining a network game or writing to the pilot's profile.
const Game=preload("res://game.gd")
const Hangar=preload("res://hangar.gd")
var g
var checks:=0
var failures:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		print("FAIL ",label)

func send(ev:InputEvent):
	match g.mode:
		"controls":g.controls.handle(ev)
		"connect":g.online.lobby.route(ev)
		_:g.pilot.event(ev)

func key(code:Key):
	var ev:=InputEventKey.new()
	ev.keycode=code
	ev.pressed=true
	send(ev)

func pad(button:JoyButton):
	var ev:=InputEventJoypadButton.new()
	ev.button_index=button
	ev.pressed=true
	send(ev)

func click(pos:Vector2):
	var move:=InputEventMouseMotion.new()
	move.position=pos
	send(move)
	var ev:=InputEventMouseButton.new()
	ev.position=pos
	ev.button_index=MOUSE_BUTTON_LEFT
	ev.pressed=true
	send(ev)

func pick(id:int):
	var rect:Rect2=g.ui.button_rect(id)
	var valid:bool=g.mode=="hangar" and rect.has_area() and g.ui.button_at(rect.get_center())==id
	check(valid,"active mouse target "+str(id))
	if valid:click(rect.get_center())

func page(expected:int,focus:int):
	check(g.mode=="hangar" and g.hangar.page==expected and g.pilot.cursor==focus,
		"page %d focus %d"%[expected,focus])
	var visible:Array=g.hangar.slots()
	var regions:Array[Rect2]=[]
	for id in visible:
		var rect:Rect2=g.ui.button_rect(id)
		check(rect.has_area() and Rect2(Vector2.ZERO,g.ui.size).encloses(rect),"on canvas "+str(id))
		for other in regions:
			check(not rect.intersects(other),"disjoint targets "+str(id))
		regions.append(rect)
	for id in [0,1,2,3,4,5,6,7,8,9,10,11,12,20,21,22,23,24,25,26,27,28,29,31,32,33,13,14]:
		if id not in visible:
			check(not g.ui.button_rect(id).has_area(),"no hidden target "+str(id))
	g.ui.queue_redraw()
	await process_frame
	await process_frame

func land_buttons():
	var h=g.hangar
	var d=h.display
	for list_id in [Hangar.ISLANDS,Hangar.EAST]:
		h.show_page(list_id)
		for id in h.slots():
			if id==Hangar.BACK:continue
			var r:Rect2=d.rect(id)
			var box:Rect2=d._detail_box(r)
			var title_width:float=g.ui.bold.get_string_size(d._label(id),HORIZONTAL_ALIGNMENT_LEFT,-1,23).x
			var date_width:float=g.ui.regular.get_string_size(d.TYPES[id],HORIZONTAL_ALIGNMENT_LEFT,-1,17).x
			var limit:=r.end.x-48.0
			if d.KEYS.has(id):limit-=d.KEY_WIDTH+14
			check(box.position.x-r.position.x-22-title_width>=16,"separate campaign name and date "+str(id))
			check(date_width<=box.size.x and box.end.x<=limit,"date clears key and chevron "+str(id))
			h.show_page(list_id,id)
			await page(list_id,id)
			var hover:=InputEventMouseMotion.new()
			hover.position=box.get_center()
			send(hover)
			g.ui.queue_redraw()
			await process_frame
			check(d._detail_box(d.rect(id))==box and g.ui.button_at(hover.position)==id,"stable hovered date "+str(id))
			g.look(0)
			check(is_instance_valid(d.ground_preview) and d.ground_preview.code==d.CODES[id],"matching theatre on list "+str(id))
			pick(id)
			await page(Hangar.BRIEF,Hangar.START)
			check(h.selected==id and g.land==null,"preview only "+str(id))
			for side in 2:
				g.look(0)
				var set_piece=d.ground_preview
				var design:String=(["t3485","panther"] if list_id==Hangar.EAST else ["sherman","chi_ha"])[side]
				check(g.japanese==bool(side) and set_piece.vehicle==design and set_piece.code==d.CODES[id],"correct vehicle "+design)
				var tank:Node3D=set_piece.get_child(0)
				check(tank.has_node("Turret/Gun") and tank.name.ends_with(design),"visible gun and model "+design)
				check(g.cam.is_position_in_frustum(tank.global_position+Vector3.UP) and g.cam.is_position_behind(g.aircraft.global_position),"land camera, no deck")
				check(g.land==null and g.hints.played==0,"no simulation during preview")
				g.look(.016)
				check(set_piece==d.ground_preview,"stable geometry between frames")
				key(KEY_P)
			pick(Hangar.BACK)
			check(h.page==list_id and g.pilot.cursor==id,"return to same campaign "+str(id))
	h.reset()
	g.look(0)
	check(not is_instance_valid(d.ground_preview) and g.cam.is_position_in_frustum(g.aircraft.global_position),"restore main deck")

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	await process_frame
	await land_buttons()
	await page(Hangar.HOME,20)
	var backdrop:Vector2=g.ui.size*Vector2(0.85,0.5)
	check(g.ui.button_at(backdrop)==-1,"no mission shortcut over the aircraft")
	click(backdrop)
	check(g.mode=="hangar" and g.hangar.page==Hangar.HOME,"background is inert")
	key(KEY_ENTER)
	await page(Hangar.DEPLOY,23)
	pad(JOY_BUTTON_DPAD_DOWN)
	pad(JOY_BUTTON_A)
	await page(Hangar.ISLANDS,9)
	pick(10)
	await page(Hangar.BRIEF,28)
	check(g.hangar.selected==10 and g.land==null,"island only previewed")
	pick(7)
	check(g.japanese and g.hangar.selected==10 and g.hangar.page==Hangar.BRIEF,"switch side by click")
	key(KEY_P)
	check(not g.japanese and g.hangar.selected==10 and g.hangar.page==Hangar.BRIEF,"switch side by key")
	key(KEY_F2)
	check(g.mode=="controls","controls from briefing")
	key(KEY_ESCAPE)
	check(g.mode=="hangar" and g.hangar.page==Hangar.BRIEF and g.hangar.selected==10,"preserve briefing")
	pad(JOY_BUTTON_B)
	await page(Hangar.ISLANDS,10)
	pick(27)
	await page(Hangar.DEPLOY,24)
	pick(11)
	# Keep the lobby open through a draw pass. Merely toggling visibility
	# misses broken references in the drawing code.
	g.online.lobby.queue_redraw()
	await process_frame
	await process_frame
	check(g.mode=="connect" and g.online.lobby.visible and g.online.link.peer==null,"open lobby offline")
	key(KEY_ESCAPE)
	await page(Hangar.DEPLOY,11)
	check(not g.online.lobby.visible and g.online.link.peer==null,"close lobby offline")
	key(KEY_ESCAPE)
	await page(Hangar.HOME,20)
	pick(21)
	await page(Hangar.TRAIN,5)
	pick(5)
	check(g.hangar.selected==5 and not g.practice,"landing preview")
	pick(27)
	pick(12)
	await page(Hangar.BRIEF,28)
	check(g.hangar.selected==12 and not g.school.active and g.hints.played==0,"previews cost no sorties")
	pad(JOY_BUTTON_A)
	check(g.mode=="flying" and g.school.active,"start selected lesson")
	key(KEY_ESCAPE)
	await page(Hangar.TRAIN,12)
	key(KEY_ESCAPE)
	await page(Hangar.HOME,21)
	pick(22)
	await page(Hangar.SETTINGS,8)
	pick(25)
	check(not g.sound.muted,"sound by mouse on Dummy driver")
	key(KEY_M)
	check(g.sound.muted,"sound shortcut")
	pick(26)
	check(g.high_spec and root.msaa_3d==Viewport.MSAA_4X,"high quality")
	key(KEY_F3)
	check(g.low_spec and root.msaa_3d==Viewport.MSAA_DISABLED,"light quality")
	key(KEY_F3)
	check(not g.low_spec and root.msaa_3d==Viewport.MSAA_2X,"standard quality")
	pick(8)
	check(g.mode=="controls","controls by mouse")
	pad(JOY_BUTTON_B)
	await page(Hangar.SETTINGS,8)
	key(KEY_ESCAPE)
	await page(Hangar.HOME,22)
	pick(6)
	await page(6,27)
	key(KEY_1)
	check(g.mode=="hangar" and g.hangar.page==6,"quit prompt blocks mission keys")
	pad(JOY_BUTTON_B)
	await page(Hangar.HOME,6)
	pick(20)
	pick(23)
	await page(Hangar.SEA,0)
	pick(3)
	await page(Hangar.BRIEF,28)
	check(g.hangar.selected==3,"fourth task preview")
	pick(28)
	check(g.mode=="flying" and g.ops.id=="recon" and g.hints.played==1,"one confirmed sortie")
	g.restart(false,true)
	var keys=g.keys
	check(keys.bind("accept",0,KEY_F7) and keys.bind("mission5",0,KEY_F8),"remap")
	key(KEY_ENTER)
	key(KEY_5)
	check(g.mode=="hangar" and g.hangar.page==Hangar.HOME,"old keys disabled")
	key(KEY_F7)
	await page(Hangar.DEPLOY,23)
	key(KEY_ESCAPE)
	key(KEY_F8)
	check(g.mode=="flying" and g.ops.id=="fleet" and g.hints.played==2,"remapped direct flight")
	g.restart(false,true)
	for id in ["settings","accept","back"]:
		for col in 3:check(keys.bind(id,col,0),"clear "+id)
	pick(22)
	pick(8)
	check(g.mode=="controls","mouse access after clearing menu shortcuts")
	g.queue_free()
	await process_frame
	print("HANGAR ",checks-failures," / ",checks)
	quit(int(failures>0))
