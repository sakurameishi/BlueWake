extends SceneTree
# Exercise the same impact, input, launch and objective paths as normal play.
const Game=preload("res://game.gd")
const DT=1.0/60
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

func redraw():
	g.ui.queue_redraw()
	await process_frame
	await process_frame

func key(code:int):
	var e:=InputEventKey.new()
	e.pressed=true
	e.keycode=code
	g.sim_only=false
	g._input(e)
	g.sim_only=true

func airborne():
	g.combat=true
	g.f.state="air"
	g.f.p=g.home.pos+Vector3(740,152,458)
	g.f.speed=90
	g.f.launches+=1
	g.f.vel=Vector3.FORWARD*90
	g.f.attitude()
	g.sync_model()

func down():
	g.f.p=g.home.pos+Vector3(780,1.43,660)
	g.f.vel=Vector3(0,-12,-80)
	g.f.hurt("left",1.3)
	for i in 12:
		g.simulate(DT)
		if g.crash.impact_time>=0: break
	check(g.mode=="crash" and g.crash.impact_time>=0 and g.crash.struck==null,"real sea impact precedes debrief")
	g.crash.skip()

func reserves():
	g.restart(false,false,"defend")
	g.loadout=1
	g.apply_loadout()
	var pilot=g.f
	var ship=g.home
	var war=g.war
	var ops=g.ops
	g.f.aces=3
	g.wing.kills=2
	g.war.sinks=1
	g.home.parts.bow=0.37
	g.ops.wave=1
	g.ops.run_time=9
	g.war.spawn("torpedo",Vector3(1400,0,400),Vector3.FORWARD*32,0,90)
	for i in 3:
		if i==0: airborne()
		else:
			g.flight_key(KEY_B)
			for tick in 650:
				var pull:=0.8 if g.f.speed>=g.f.rotation_speed() else 0.0
				g.simulate(DT,0,0,0,pull,true)
				if g.f.state=="air": break
			check(g.mode=="flying" and g.f.state=="air","replacement launches normally")
		check(g.reserves==2-i,"correct remaining count")
		g.f.ammo.gun=5
		g.war.heat=0.96
		down()
		await redraw()
		if i==2:
			check(g.mode=="lost" and g.reserves==0,"third crash ends mission")
			break
		check(g.mode=="reserve" and g.ui.button_at(g.ui.button_rect(1).get_center())==1,"replacement menu")
		var elapsed:float=g.seconds
		var clock:float=g.ops.run_time
		var p:Vector3=g.home.pos
		if i==0: key(KEY_ENTER)
		else: g.pad_button(JOY_BUTTON_A)
		check(g.f==pilot and g.war==war and g.home==ship and g.ops==ops,"same battlefield")
		check(g.f.state=="deck" and g.f.brakes and g.f.hp.left==1 and g.f.ammo.gun==720 and g.war.heat==0,"fresh plane, same loadout")
		check(g.aircraft.visible and g.guns_safe and g.crash.impact_time<0 and g.f.reason.is_empty(),"clean camera and safe controls")
		check(g.home.pos==p and absf(g.f.p.z-p.z-107)<0.001 and g.seconds==elapsed and g.ops.run_time==clock,"moving deck, mission clocks continue")
		check(g.home.parts.bow==0.37 and g.ops.wave==1 and g.war.shots.size()>0,"damage, wave and ordnance persist")
		check(g.f.aces==3 and g.wing.kills==2 and g.war.sinks==1,"all credits survive")
		g.replace_aircraft()
		check(g.reserves==1-i,"double input cannot spend another spare")
	key(KEY_ENTER)
	check(g.reserves==2 and g.f.aces==0 and g.ops.wave==0,"retry explicitly starts new battle")

func wins():
	g.restart(false,false,"defend")
	airborne()
	g.ops.wave=g.ops.RAID_TIMES.size()
	g.ops.engaged=true
	g.ops.attackers=[{"dead":false,"gone":true}]
	g.simulate(DT)
	check(g.ops.intercepts==0 and g.mode=="victory" and g.ops.stars==1,"carrier survived all waves without kill quota")
	check(g.records.get(g.record_id("defend"),0)>=1 and not g.ops.landing_star,"record saved in flight")
	await redraw()
	key(KEY_ENTER)
	check(g.mode=="clear" and g.f.state=="air" and g.f.recoveries==0,"immediate win")
	g.restart(false)
	airborne()
	g.ops.stage=g.ops.STAGES
	g.flagship.compartments[0]=1
	g.flagship.compartments[1]=1
	g.simulate(DT)
	check(g.mode=="victory" and g.flagship.sinking,"flagship defeat is sufficient")
	g.pad_button(JOY_BUTTON_DPAD_DOWN)
	g.pad_button(JOY_BUTTON_A)
	check(g.mode=="flying" and g.navigate and g.selected==g.home,"controller voluntary return")
	down()
	check(g.mode=="clear" and g.ops.stars>0 and not g.ops.landing_star,"crash on optional return keeps win")
	g.restart(false)
	airborne()
	g.ops.stage=g.ops.STAGES
	g.flagship.compartments[0]=1
	g.flagship.compartments[1]=1
	g.simulate(DT)
	key(KEY_R)
	key(KEY_ESCAPE)
	key(KEY_R)
	check(g.mode=="clear" and g.ops.stars>0,"pause can finish voluntary return")
	g.restart(false)
	airborne()
	g.f.aces=1
	g.ops.stage=g.ops.STAGES
	g.flagship.compartments[0]=1
	g.flagship.compartments[1]=1
	g.simulate(DT)
	g.choose(1)
	g.f.state="wire"
	g.f.ground_v=0.01
	g.f.touchdown=3.0
	g.f.cable=2
	g.f.p=g.home.pos+Vector3(0,17.55,32)
	g.simulate(DT)
	check(g.mode=="clear" and g.ops.stars==3 and g.ops.landing_star and g.ops.bonus_earned,"gentle trap and bonus stars")
	g.restart(false)
	airborne()
	g.home.parts.deck=0.01
	g.simulate(DT)
	check(g.mode=="lost" and g.reserves==2,"no respawn after deck loss")
	g.restart(false)
	airborne()
	g.f.fail("据点失守")
	g.simulate(DT)
	check(g.mode=="lost" and g.reserves==2,"no respawn after objective failure")

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	for jp in [false,true]:
		g.japanese=jp
		await reserves()
		await wins()
	g.restart(false,false,"okinawa")
	airborne()
	g.land.phase=1
	g.land.control[1]=0.4
	g.land.wave_ready=true
	down()
	var progress:float=g.land.control[1]
	var battle=g.land
	var zone:int=battle.phase
	check(g.mode=="bay" and g.bay.retry,"replacement picker for island aircraft")
	g.bay.launch()
	check(g.land==battle and g.land.phase==zone and g.land.control[1]==progress and progress>0,"ground battle and partial capture persist")
	check(g.f.ammo.torpedo==0 and g.f.ammo.bomb==2,"island loadout restored")
	print("SORTIE STATE ",checks-failures," / ",checks)
	g.queue_free()
	await process_frame
	await process_frame
	quit(int(failures>0))
