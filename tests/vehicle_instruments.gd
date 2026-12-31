extends SceneTree
# Exercise the actual instrument draw calls without a display or audio device.
const Game=preload("res://game.gd")
const Armor=preload("res://armor.gd")
const Plan=preload("res://sandbox_plan.gd")
const Wire=preload("res://net_protocol.gd")
var g
var checks:=0
var failed:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",label)

func paint():
	var before:int=g.ui.draws
	g.ui.queue_redraw()
	await process_frame
	await process_frame
	check(g.ui.draws>before,"dashboard repainted")

func picker():
	var net=g.online
	net.active=true
	net.sandbox=true
	net.plan=Plan.defaults()
	net.local={"d":2}
	var deck:=Wire.PARTS.find("deck")
	var parts:=[]
	parts.resize(Wire.PARTS.size())
	parts.fill(1000)
	var ships:=[{"team":0,"k":"carrier","sink":false,"parts":parts},
		{"team":1,"k":"carrier","sink":false,"parts":parts.duplicate()}]
	net.state={"ships":ships}
	for team in 2:
		net.team=team
		net.plan.map="okinawa" if team==1 else "iwo"
		g.japanese=team==1
		net.plan.teams[team].lives=7
		g.bay.open_sandbox()
		check(g.mode=="bay" and g.bay.index==0 and g.bay.code==net.plan.map,"initial sandbox picker")
		check(g.bay.options.slice(1)==Armor.ROSTERS[team],"vehicle index matches authority")
		check(g.bay._sorties().contains("05") and g.bay._sorties().contains("07"),"room reserves")
		await paint()
		ships[team].parts[deck]=70
		check(not g.bay._deck_available(),"enemy deck cannot replace damaged deck")
		g.bay.launch()
		check(g.mode=="bay" and not g.bay._waiting(),"blocked launch keeps selection open")
		g.bay.retry_selection()
		check(g.bay.index==1,"rejected launch defaults to available tank")
		ships[team].parts[deck]=71
		check(g.bay._deck_available(),"deck repair enables dispatch")
		ships[team].sink=true
		net.plan.teams[team].lives=0
		g.bay.open_sandbox()
		check(g.bay.index==1 and g.bay._sorties().contains("不限"),"no carrier, unlimited reserves")
		g.bay.select(g.bay.options.size()-1)
		check(Armor.TYPES[g.bay.options[g.bay.index]].aa,"dedicated flak vehicle")
		await paint()
		ships[team].sink=false
		g.bay.close()
	net.active=false
	net.sandbox=false
	net.local={}
	net.state={}
	net.plan={}
	g.japanese=false
	g.restart(false,true)

func instruments():
	g.bay.open("iwo")
	g.bay.select(1)
	g.bay.launch()
	var driver=g.armor
	var h=driver.hud
	var field=g.fields[0]
	var at:Vector3=field.world(Vector3(0,0,26))
	var l=g.land
	for u in l.units:u.dead=true
	l._index_units()
	var ally=l.spawn("tank",true,field.world(Vector3(0,0,-72)),0,false,"m16")
	var enemy=l.spawn("tank",false,field.world(Vector3(0,0,-126)),0,false,"ha_go")
	for id in Armor.TYPES:
		var us:bool=Armor.TYPES[id].us
		g.japanese=not us
		var unit=l.spawn("tank",us,at,0,false,id)
		l.driver=unit
		driver.u=unit
		driver.store=Armor.loadout(id)
		driver.shell="mg" if not driver.store.has("ap") else "he"
		driver.scope=false
		driver.yaw=field.heading
		driver._touch=0.7
		driver.hit_bearing=field.heading+PI*0.5
		unit.mount.rotation.y=-PI*0.5
		unit.armor.parts.left=0.0
		unit.armor.parts.turret=0.4
		unit.armor.crew.driver=0
		unit.reload=0.5
		driver.cooldown=2.0
		driver._sync()
		g.look(0)
		check(h._condition(0)==h.RED and h._condition(0.4)==h.AMBER and h._condition(1.0)==h.BLUE,"component colours "+id)
		check(is_equal_approx(h._reload_ratio(),0.75),"reload ratio "+id)
		check(absf(angle_difference(h._gun_heading(),PI*0.5))<0.01,"turret orientation "+id)
		for role in unit.armor.crew:check(h.ROLE.has(role),"crew position "+role)
		check(h._map_offset(at+Vector3(0,0,-250)).is_equal_approx(Vector2(0,-53)),"north-up "+id)
		check(h._edge(Vector2(300,400),94)==Vector2(70.5,94),"off-map heading "+id)
		l.control[2]=0.38
		check(is_equal_approx(h._control(2),0.38 if us else 0.62),"friendly control fraction "+id)
		await paint()
		check(h._relief!=null,"contour map "+id)
		driver.scope=true
		g.look(0)
		check(is_equal_approx(h._view_heading(),h._gun_heading()),"scope bearing "+id)
		await paint()
		unit.dead=true
	driver.u.dead=false
	driver.scope=false
	driver.yaw=field.heading
	l._index_units()
	h._contacts()
	check([ally.pos,"aa",true] in h._marks,"friendly AA contact")
	check([enemy.pos,"tank",false] in h._marks,"visible enemy contact")
	driver.yaw+=PI
	h._contacts()
	check([enemy.pos,"tank",false] not in h._marks,"no enemy radar behind vehicle")

func sandbox():
	var net=g.online
	var plan:=Plan.defaults()
	Plan.change_mode(plan,"fields")
	plan.map="okinawa"
	plan.teams[1].lives=0
	plan.teams[1].route=6
	net.solo(plan,1)
	check(g.mode=="bay" and g.bay.options.size()==5,"solo sandbox opens Japanese roster")
	g.bay.select(4)
	g.bay.launch()
	check(g.mode=="bay" and g.bay._waiting(),"request waits for acknowledgement")
	for i in 12:net.tick(1.0/60,0,0,0,0,false,false,false,false)
	check(g.mode=="flying" and g.armor!=null and g.armor.u.vehicle=="ta_se","live sandbox driver")
	if g.armor==null:return
	var driver=g.armor
	var h=driver.hud
	g.look(0)
	await paint()
	check(h._relief!=null and h._target_index() in [2,4],"sandbox terrain and airfield route")
	check(h._life_text().contains("不限"),"unlimited during driving")
	check(h._own(2)==(net.ground.owners[2]==1),"sandbox team ownership")
	check(is_equal_approx(h._control(2),1-net.ground.control[2]*0.01),"sandbox control scale")
	driver.scope=true
	driver.exchange_ready=true
	g.look(0)
	await paint()
	net.roster=true
	await paint()
	net.leave()

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=true
	await picker()
	await instruments()
	await sandbox()
	g.queue_free()
	await process_frame
	print("VEHICLE INSTRUMENTS ",checks-failed," / ",checks)
	quit(int(failed>0))
