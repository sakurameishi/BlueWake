extends SceneTree
# godot --headless --path <project> --script res://tests/regression.gd
const Game = preload("res://game.gd")
const STEP = 1.0/60.0
var game
var errors := 0
var count := 0

func _initialize():
	if DisplayServer.get_name()!="headless":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool, title:String):
	count+=1
	if not ok: errors+=1
	print("PASS " if ok else "FAIL ",title)

func draw_state():
	game.ui.queue_redraw()
	await process_frame
	await process_frame

func run():
	game=Game.new()
	game.sim_only=true
	root.add_child(game)
	seed(27)
	await draw_state()
	check(game.mode=="hangar" and game.sound.muted and game.ui.draws>0,"Startup / silent / draw")
	check(game.ships.size()==6 and game.planes.is_empty(),"Friendly carrier and battle group loaded")
	check(game.hangar.slots()==[20,21,22,6] and game.ui.button_at(Vector2(1,1))==-1,"Home menu and empty margin")
	check(game.ui.button_rect(0)==Rect2() and game.ui.button_rect(11)==Rect2(),"No hidden mission or lobby buttons on home")
	for slot in [20,23,0,28]:
		var r:Rect2=game.ui.button_rect(slot)
		check(game.mode=="hangar" and r.has_area() and game.ui.button_at(r.get_center())==slot,"Visible menu pick "+str(slot))
		mouse(MOUSE_BUTTON_LEFT,r.get_center())
		await draw_state()
	check(game.mode=="flying" and game.ops.id=="strike","Mouse launches the briefed mission")
	game.pause_game()
	await draw_state()
	game.resume_game()
	await draw_state()
	test_deck()
	await draw_state()
	for v in 3:
		game.view=v
		game.look(0)
		for w in ["bomb","rocket","torpedo"]:
			game.war.weapon=w
			game.pick()
			await draw_state()
	game.mode="lost"
	await draw_state()
	game.mode="clear"
	await draw_state()
	game.restart(true)
	await draw_state()
	test_approaches()
	game.restart(false)
	test_weapons()
	await draw_state()
	game.restart(false)
	test_ships()
	test_attack()
	await draw_state()
	await test_controls()
	test_navigation()
	await test_command()
	test_aircraft_shading()
	test_render_origin()
	game.sound.toggle()
	check(game.sound.sounds.size()==7,"Offline engine and SFX synthesis")
	game.sound.toggle()
	print("RESULT ",count-errors," / ",count,"   UI draws ",game.ui.draws)
	game.queue_free()
	await process_frame
	await process_frame
	quit(0 if errors==0 else 1)

func test_deck():
	var f=game.f
	for i in 120: game.simulate(STEP,0,0,0,0,true)
	check(f.brakes and f.ground_v==0 and is_equal_approx((f.p-game.home.pos).z,107.0),"Held on moving deck")
	f.operate(KEY_B,game.home)
	for i in 600:
		var pull:=0.8 if f.state=="deck" and f.p.z-game.home.pos.z-f.ground_v*STEP < -82.0 else 0.0
		game.simulate(STEP,0,0,0,pull,true)
	check(f.state=="air" and f.speed>53 and f.p.y>20,"Deck launch")
	f.operate(KEY_G,game.home)
	f.operate(KEY_F,game.home)
	for i in 140: game.simulate(STEP)
	check(f.gear==0 and f.flaps==0,"Gear and flaps actuated")
	f.point(400,-140)
	for i in 120: game.simulate(STEP)
	check(f.heading>0.12 and f.bank>0.05 and f.pitch>0.12,"Mouse steering / coordinated turn")

func test_approaches():
	var f=game.f
	var home=game.home
	for case in ["trap","miss","pass","hard","gear","offset","stall","disabled"]:
		f.respot(home,true)
		f.ammo.gun=17
		f.hp.fuel=0.86
		f.message=""
		f.reason=""
		game.guidance=false
		if case=="miss": f.hook_cmd=0
		if case=="pass": f.p.y=39; f.target_p=0
		if case=="gear": f.gear_cmd=0
		if case=="hard":
			f.p=home.pos+Vector3(0,24.6,142)
			f.pitch=-0.14
			f.target_p=-0.14
		if case=="offset":
			f.p.x=75
			f.p.y+=23
			f.speed=67
			game.toggle_ils()
		if case=="stall":
			f.speed=31
			f.power=0
			f.target_p=0.3
		for i in 2420:
			if game.guidance: game.assist(STEP)
			home.pos+=home.vel*STEP
			f.step(STEP,home,0,0,0,0,case=="miss" and f.state=="rollout",false)
			if f.state in ["parked","dead"] or f.launches>1 or (case=="stall" and i>16): break
		match case:
			"trap","offset","disabled":
				check(f.state=="parked" and f.cable>=0 and f.ammo.gun==17 and f.ground_v<0.06,case+" / actual arrest before supply")
				test_exchange(f,home,case)
			"miss": check(f.state=="air" and f.launches==2 and f.ammo.gun==17,"Bolter at full power")
			"pass": check(f.state=="air" and f.ammo.gun==17 and f.hp.fuel<1,"No flyover refill")
			"hard": check(f.state=="dead" and f.reason.begins_with("重着舰"),"Hard landing rejected")
			"gear": check(f.state=="dead" and f.reason.begins_with("起落架"),"Gear up rejected")
			"stall": check(f.stall>0.5 and f.vel.y<0,"Stall sink")
		if f.state=="dead": f.state="air"

func test_exchange(f,home,label:String):
	var cable:int=f.cable
	var deck:float=home.parts.deck
	var launches:int=f.launches
	var recoveries:int=f.recoveries
	f.aces=3
	f.operate(KEY_R,home)
	check(f.state=="parked",label+" / no manual bypass")
	f.cable=-1
	check(not f.begin_service(home),label+" / no exchange without a wire")
	f.cable=cable
	f.ground_v=1.0
	check(not f.begin_service(home),label+" / must stop first")
	f.ground_v=0.0
	home.parts.deck=0.0
	check(not f.begin_service(home),label+" / disabled deck denies exchange")
	home.parts.deck=deck
	check(f.begin_service(home) and f.timer==1.0,label+" / exchange begins")
	var waiting:=true
	for tick in range(1,61):
		if tick==60 and label=="disabled": home.parts.deck=0.0
		home.pos+=home.vel*STEP
		f.step(STEP,home,0,0,0,0,false,false)
		if tick<60:
			waiting=waiting and f.state=="service" and f.ammo.gun==17 and f.hp.fuel<1.0
			waiting=waiting and f.cable==(cable if tick<15 else -1)
			if tick==30:
				check(not f.begin_service(home) and is_equal_approx(f.timer,0.5),label+" / cannot restart the timer")
	check(waiting,label+" / release at 0.25 s without early supply")
	home.parts.deck=deck
	if label=="disabled":
		check(f.mission_failed and f.state=="dead" and f.ammo.gun==17,"deck lost on final tick prevents aircraft spawn")
		return
	check(f.state=="deck" and f.brakes and f.timer==0 and f.fuel==1 and f.hp==f.HEALTH and f.ammo==f.FULL,label+" / fresh aircraft on tick 60")
	check(f.p.is_equal_approx(home.pos+Vector3(0,f.HEIGHT,107)) and f.vel==home.vel and f.wheel_angle==Vector3.ZERO and f.wheel_speed==Vector3.ZERO,label+" / clean wheels on moving carrier")
	check(f.cable==-1 and f.hook==0 and f.roll_cmd==0 and f.pitch_cmd==0 and f.rudder_angle==0,label+" / clean controls")
	check(f.aces==3 and f.launches==launches and f.recoveries==recoveries,label+" / pilot record preserved")

func test_weapons():
	var w=game.war
	var f=game.f
	var s=game.flagship
	f.state="air"
	f.vel=Vector3(0,0,-86)
	f.speed=86
	f.p=Vector3(20,32,-620)
	f.body=Basis.IDENTITY
	for i in 6:
		w.cooldown=0
		w.shoot()
	check(f.ammo.gun==474 and w.shots.size()==6,"Cannon burst")
	w.drop()
	check(f.ammo.rocket==7,"Rocket launch")
	w.heavy_cd=0
	w.weapon="torpedo"
	f.p.y=100
	w.drop()
	check(f.ammo.torpedo==1,"Unsafe torpedo drop inhibited")
	f.p=s.pos+s.course*Vector3(660,22,0)
	f.body=s.course*Basis(Vector3.UP,PI/2)
	f.vel=-f.body.z*86
	w.drop()
	for i in 90: w.step(STEP)
	check(f.ammo.torpedo==0 and w.shots[-1].k=="torpedo" and not w.shots[-1].wet,"Torpedo airborne")
	for i in 150: w.step(STEP)
	check(not w.shots.is_empty() and w.shots[-1].wet and w.shots[-1].travel>0,"Water entry and running")
	for i in 1300: w.step(STEP)
	check(s.parts.engine<=0 and s.leak.max()>0,"Broadside torpedo disables machinery and opens hull")
	var dd=game.ships[4]
	w.heavy_cd=0
	w.weapon="bomb"
	f.vel=Vector3(0,0,-80)
	f.p=dd.pos+Vector3(0,90,330)
	w.drop()
	for i in 300: w.step(STEP)
	check(dd.parts.deck<1 and dd.fire>0 and f.ammo.bomb==1,"Bomb trajectory and deck penetration")
	var a=game.new_enemy("fighter",Vector3(-820,415,-3540),PI,1)
	for i in 4:
		w.spawn("gun",a.pos+Vector3(0,0,8),Vector3(0,0,-810),0,2)
		w.step(STEP)
	check(a.dead and f.aces==1,"Air target shot down")
	var bb=game.ships[2]
	var p:Vector3=bb.boxes.guns[0].get_center()
	var to:Vector3=bb.pos+bb.course*p
	for i in 5:
		w.spawn("rocket",to+Vector3(0,2.6,0.05),Vector3(0,-370,-7),0,3)
		w.step(STEP)
	check(bb.parts.guns<=0 and bb.parts.engine>0,"Localized rocket hits disable main turret only")

func test_ships():
	for ship in game.ships:
		for part in ship.parts:
			if ship.boxes[part].is_empty():
				check(false,ship.kind+" missing "+part)
		if ship.friendly: continue
		var ray:Array=ship.segment(ship.pos+Vector3.UP*45,ship.pos+Vector3.DOWN*2,0.05)
		check(not ray.is_empty(),"Hitscan / "+ship.kind)
	var s=game.ships[2]
	s.damage("guns",Vector3(0,12,0),"rocket",5)
	s.damage("aa",Vector3(9,14,0),"rocket",5)
	s.damage("bridge",Vector3(0,19,0),"rocket",5)
	s.aa_clock=-10
	s.gun_clock=-10
	game.f.state="air"
	game.f.p=s.pos+Vector3.UP*80
	var n:int=game.war.shots.size()
	game.war.naval_fire(s,STEP)
	check(game.war.shots.size()==n and s.parts.bridge==0,"Destroyed armament cannot fire")
	game.ops.stage=game.ops.STAGES
	var c=game.flagship
	c.damage("engine",Vector3(14,0,0),"torpedo")
	c.damage("deck",Vector3(0,16,-66),"bomb")
	c.launch_clock=-1
	game.war.naval_fire(c,STEP)
	check(not c.usable() and c.reserve==3,"Disabled carrier cannot launch")
	for i in 2000:
		game.t+=STEP
		c.update(STEP,game)
	check(c.sinking and c.gone and game.war.sinks==1,"Progressive flooding and sinking")
	check(game.navigate and game.selected==game.home,"Return objective activated")

func test_attack():
	game.restart(false)
	var w=game.war
	var carrier=game.flagship
	game.combat=true
	game.raids.start(game)
	carrier.launch_clock=0
	game.raids.step(game,STEP)
	check(game.planes.size()==1 and game.planes[0].roll_ship==carrier,"Carrier launches first fighter")
	var bomber=game.new_enemy("bomber",Vector3(-85,280,-5690),PI,1)
	var fighter=game.new_enemy("fighter",Vector3(-820,415,-3540),PI,1)
	game.f.state="air"
	game.f.p=Vector3(0,320,-300)
	game.f.vel=Vector3.ZERO
	fighter.pos=Vector3(0,320,-720)
	fighter.vel=Vector3(0,0,92)
	fighter.attack_time=0
	fighter.update(STEP,game)
	check(w.shots.size()>0 and w.shots[-1].k=="enemy","Fighter gun attack")
	bomber.pos=Vector3(0,230,-650)
	bomber.vel=Vector3(0,0,87)
	bomber.update(STEP,game)
	check(bomber.returning and w.shots[-1].k=="raid","Bomb run on friendly carrier")


func press(key):
	var ev:=InputEventKey.new()
	ev.keycode=key
	ev.pressed=true
	game.sim_only=false
	game._input(ev)
	game.sim_only=true

func test_controls():
	game.restart(false,true)
	press(KEY_T)
	check(game.practice and game.mode=="flying" and game.f.hook_cmd==0,"T enters offset approach with hook retracted")
	press(KEY_L)
	check(game.guidance and game.f.hook_cmd==1,"Approach assist selects the hook")
	press(KEY_L)
	check(game.guidance,"Single tap leaves the carrier director engaged")
	press(KEY_L)
	check(not game.guidance and not game.approach.armed,"Double tap releases control")
	press(KEY_F3)
	check(game.high_spec and game.get_viewport().msaa_3d==Viewport.MSAA_4X,"High graphics setting")
	press(KEY_F3)
	check(game.low_spec and game.get_viewport().msaa_3d==Viewport.MSAA_DISABLED,"Reduced graphics setting")
	press(KEY_F3)
	press(KEY_V)
	press(KEY_4)
	game.look(0.016)
	check(game.cockpit.visible and not game.aircraft.visible and game.war.weapon=="torpedo","Cockpit and store selection")
	press(KEY_ESCAPE)
	check(game.mode=="pause","Escape pauses")
	press(KEY_ESCAPE)
	press(KEY_H)
	press(KEY_L)
	check(game.guidance and game.f.hook_cmd==1,"L restores recovery configuration")
	for i in 2800:
		game.simulate(STEP)
		if i%30==0:
			game.look(0.016)
			await draw_state()
		if game.mode!="flying": break
	check(game.mode=="clear" and game.f.recoveries==1 and game.f.state=="parked","Hands-on training concludes on arrest")
	press(KEY_ESCAPE)
	for next_slot in [20,23,0,28]:
		check(game.mode=="hangar" and game.hangar.slots()[0]==next_slot,"Keyboard launch step "+str(next_slot))
		press(KEY_ENTER)
	check(not game.practice and game.f.state=="deck" and game.f.brakes and game.mode=="flying","New mission reset")

func test_navigation():
	var f=game.f
	f.state="air"
	f.p=Vector3(0,700,0)
	f.speed=130
	f.flaps=0
	f.flap_cmd=0
	f.gear=0
	f.gear_cmd=0
	var turns_forward:=true
	for i in 900:
		var last:float=f.heading
		f.step(STEP,game.home,0,1.0,0,0,true,false)
		if wrapf(f.heading-last,-PI,PI)<-0.0001: turns_forward=false
	check(turns_forward and f.state=="air","Holding D never reverses an extended bank")
	game.restart(false)
	game.flagship.sinking=true
	game.ship_down(game.flagship)
	press(KEY_N)
	check(game.selected!=game.flagship,"Navigation cannot reselect a sunken carrier")
	var target=game.new_enemy("fighter",game.home.pos+Vector3.UP*250,PI,1)
	target.gone=true
	target.pos=game.home.pos+Vector3.UP*250
	game.home.aa_clock=0
	game.war.naval_fire(game.home,STEP)
	check(game.war.shots.is_empty(),"No AA fire at despawned aircraft")

func mouse(code,p):
	var ev:=InputEventMouseButton.new()
	ev.button_index=code
	ev.pressed=true
	ev.position=p
	game.sim_only=false
	game._input(ev)
	game.sim_only=true

func test_command():
	for k in 4:
		game.restart(false,true)
		press(KEY_1+k)
		check(game.mode=="flying" and game.ops.id==game.Ops.IDS[k],"Hangar shortcut "+str(k+1))
		press(KEY_O)
		await draw_state()
		check(game.mode=="chart" and game.t==0 and game.f.brakes,"Frozen planning map "+str(k+1))
		press(KEY_ESCAPE)
		press(KEY_ESCAPE)
		game.choose(1)
		check(game.ops.id==game.Ops.IDS[k] and game.mode=="flying","Retry preserves mission "+str(k+1))
	press(KEY_J)
	check(game.loadout==1 and game.f.ammo.gun==720 and game.f.ammo.torpedo==0,"Deck interceptor loadout")
	press(KEY_J)
	check(game.loadout==2 and game.f.ammo.bomb==0 and game.war.weapon=="torpedo","Deck torpedo loadout")
	press(KEY_B)
	press(KEY_J)
	check(game.loadout==2,"No loadout changes with brakes off")
	press(KEY_B)
	press(KEY_O)
	var hidden=game.chart.map_point(game.flagship.pos)
	check(not game.ops.contact and game.chart.target_at(hidden)!=game.flagship and not game.ops.visible_target(game.flagship),"Search sector conceals unknown ship")
	check(not game.order("strike") and game.wing.bombs==12,"Blind strike refused")
	mouse(MOUSE_BUTTON_LEFT,game.chart.button_rect(2).get_center())
	check(game.wing.fighters==9 and game.allies.size()==1 and game.allies[0].staged,"Scout order and stock")
	check(not game.order("cap") and game.wing.fighters==9,"Busy deck prevents double dispatch")
	press(KEY_5)
	check(game.wing.fighters==10 and game.wing.deck_cd==0 and game.allies[0].gone,"Cancelling a preflight order frees deck")
	press(KEY_1)
	check(game.wing.fighters==8,"Air patrol costs two ready fighters")
	press(KEY_5)
	mouse(MOUSE_BUTTON_WHEEL_UP,Vector2(150,713))
	check(game.chart.scroll==1,"Radio log scroll")
	await draw_state()
	mouse(MOUSE_BUTTON_LEFT,game.chart.CLOSE.get_center())
	check(game.mode=="flying" and game.guns_safe,"Chart closes without accidental gunfire")
	for i in 7:
		press(KEY_TAB)
		check(game.selected not in game.ships or game.selected==game.home,"No map leak on Tab "+str(i))
	game.combat=true
	game.f.state="air"
	game.f.p=game.flagship.pos+Vector3(0,340,1350)
	game.ops.tick(STEP)
	check(game.ops.contact and game.ops.spotted_self and game.selected==game.flagship,"Personal visual identification")
	press(KEY_O)
	var choice=game.ships[2]
	mouse(MOUSE_BUTTON_LEFT,game.chart.map_point(choice.pos))
	check(game.selected==choice,"Pick a specific contact on chart")
	press(KEY_4)
	check(game.wing.bombs==8 and game.wing.bombers==4 and game.allies[-1].target==choice,"Fly against designated ship with finite ammunition")
	press(KEY_5)
	check(game.wing.bombs==12 and game.wing.bombers==6,"Unspent stores recovered")
	game.restart(false,false,"escort")
	for a in game.allies: a.dead=true
	game.f.state="air"
	game.f.launches=1
	game.f.p=Vector3(0,400,750)
	game.simulate(STEP)
	check(game.mode=="lost" and "远征队" in game.f.reason,"Escort fails on protected squadron loss")
	game.restart(false,false,"escort")
	game.ops.stage=game.ops.STAGES
	game.ops.escort_released=true
	for a in game.allies:
		a.gone=true
		a.landed=true
	game.combat=true
	game.ops.tick(STEP)
	check(game.ops.done and game.ops.escaped==2,"Both bombers saved even if they had to abort")
	game.restart(false,false,"defend")
	game.combat=true
	game.ops.wave=game.ops.RAID_TIMES.size()
	game.ops.engaged=true
	game.ops.attackers=[{"dead":true},{"dead":true}]
	var torpedo=game.war.spawn("torpedo",Vector3(0,4,-260),Vector3.BACK*26,2,20)
	game.ops.tick(STEP)
	check(not game.ops.done,"Live ordnance holds defense open")
	torpedo.life=0
	game.war.step(STEP)
	game.ops.tick(STEP)
	check(game.ops.done and game.f.state!="dead","Defense complete once the last threat has passed")
	game.restart(false,false,"recon")
	game.ops.stage=game.ops.STAGES
	game.flagship.sinking=true
	game.ship_down(game.flagship)
	check(not game.ops.done and not game.ops.contact,"Unconfirmed sinking does not bypass reconnaissance")
	game.combat=true
	game.f.state="air"
	game.f.p=game.flagship.pos+Vector3(0,340,1200)
	game.ops.tick(STEP)
	check(game.ops.done and game.ops.contact,"Recon can verify a wreck and return")

func test_aircraft_shading():
	var sun:DirectionalLight3D=game.sky.get_node("Trade wind sun")
	check(sun.shadow_enabled and not game.low_spec,"Standard preset retains sunlight shadows")
	var limit:=sun.directional_shadow_max_distance*sun.directional_shadow_split_1
	check(limit>=37 and limit<=45,"Near shadow coverage includes wide chase view")
	for jp in [false,true]:
		game.japanese=jp
		game.restart(false,false,"escort")
		var airframe=game.aircraft.get_node("airframe")
		var wingman=game.allies[0].model.get_node("airframe")
		var deck=game.home.model.get_node("FlightDeck")
		var distinct:={}
		var stable:=true
		for node in game.aircraft.get_children():
			if not node is MeshInstance3D: continue
			var paint:StandardMaterial3D=node.get_active_material(0)
			distinct[paint]=true
			stable=stable and paint.disable_receive_shadows and paint.shading_mode==BaseMaterial3D.SHADING_MODE_PER_PIXEL
			if paint.transparency==BaseMaterial3D.TRANSPARENCY_DISABLED:
				stable=stable and node.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			else:
				stable=stable and node.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		check(stable and distinct.size()==2,"All player surfaces keep lighting without shadow sampling "+str(jp))
		check(airframe.mesh==wingman.mesh and not wingman.get_active_material(0).disable_receive_shadows,"Cached wingman unaffected "+str(jp))
		check(not deck.get_active_material(0).disable_receive_shadows,"Flight deck receives player silhouette "+str(jp))
		press(KEY_F3)
		check(sun.shadow_enabled and game.high_spec,"High quality retains deck shadow "+str(jp))
		press(KEY_F3)
		check(not sun.shadow_enabled and game.low_spec,"Light mode still disables projection "+str(jp))
		press(KEY_F3)
		check(sun.shadow_enabled and airframe.get_active_material(0).disable_receive_shadows,"Restoring standard preserves player overrides "+str(jp))

func test_render_origin():
	game.japanese=false
	game.restart(false)
	var f=game.f
	var deck=game.home
	var offset:Vector3=f.p-deck.pos
	var camera:Vector3=game.cam.global_position
	var old_projection:Vector2=game.ui.projection(f.p+Vector3(1,0,-55))
	var locked:=true
	for tick in 120:
		game.simulate(STEP)
		game.look(STEP)
		locked=locked and game.aircraft.global_position.distance_to(Vector3.UP*f.p.y)<0.001
		locked=locked and game.cam.global_position.distance_to(camera)<0.001
		locked=locked and (game.aircraft.global_position-deck.model.global_position).distance_to(offset)<0.002
	check(locked and deck.pos.z< -21,"Braked aircraft and deck stable in render space while carrier advances")
	var delta:=Vector3(4096,0,-8192)
	f.p+=delta
	deck.pos+=delta
	deck.model.position=deck.pos
	game.sync_model()
	game.look(0)
	game.sky.tick(game.t,game.cam.position)
	check(game.ui.projection(f.p+Vector3(1,0,-55)).distance_to(old_projection)<0.1,"Reticle stays on target across translated scene")
	check(game.ui.projection(game.cam.position+game.cam.basis.z*20)==Vector2(-2000,-2000),"Behind-camera markers remain offscreen")
	var eye:Vector3=game.sky.sea_material.get_shader_parameter("simulation_eye")
	check(eye==game.cam.position and eye.distance_to(game.cam.global_position)>8000,"Waves sample the original sea coordinates")
	game.view=2
	game.look(0)
	check(game.cam.global_position.distance_to(Vector3(0,f.p.y+8.7,28))<0.002,"Wide camera stays relative to the aircraft")
	game.view=1
	game.look(0)
	check((-game.cam.basis.z).dot(-f.body.z)>0.9999,"Cockpit view keeps the gun axis")
	game.restart(false,true)
	check(game.cam.is_position_in_frustum(game.aircraft.global_position),"Hangar correctly framed after reset")
