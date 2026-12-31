extends SceneTree
# Count real departures and live projectiles in an unattended sortie. The
# player circles the carrier and never fires, marks a ship or issues orders.
const Game=preload("res://game.gd")
const DT:=1.0/60
var checks:=0
var failed:=0
var g

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,msg:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",msg)

func fleet_air():
	seed(417)
	g.restart(false,false,"strike")
	var f=g.f
	f.power=1.0
	f.operate(KEY_B,g.home)
	var friends:=0
	var hostiles:=0
	var overlap:=0
	var rounds:={}
	var bombs:={}
	var enemy_shots:={}
	var deck:={}
	var airborne:=false
	for i in 60*114:
		if f.state=="air":
			if f.gear_cmd==1:
				f.operate(KEY_G,g.home)
				f.operate(KEY_F,g.home)
			if f.p.y>145:
				f.target_h=wrapf(f.heading+0.86,-PI,PI)
				f.power=0.69
				f.target_p=clampf((280-f.p.y)*0.002,-0.1,0.18)
		var pull:=0.8 if f.state=="deck" and f.p.z-g.home.pos.z-f.ground_v*DT < -82.0 else 0.0
		g.simulate(DT,0,0,0,pull)
		if g.mode!="flying": break
		var n:=0
		for a in g.planes:
			if a.gone or a.dead: continue
			if a.roll_ship!=null:
				deck[a]=true
				continue
			if a in deck and a.pos.y>48: airborne=true
			n+=1
		for s in g.war.shots:
			if s.wingman:
				if s.k=="bomb": bombs[s.model.get_instance_id()]=true
				elif s.k=="escort": rounds[s.model.get_instance_id()]=true
			if s.k=="enemy": enemy_shots[s.model.get_instance_id()]=true
		var allies:int=g.airborne_allies()
		if n>=6 and allies>=6: overlap+=1
		friends=maxi(friends,allies)
		hostiles=maxi(hostiles,n)
		if i%120==0:
			g.look(DT)
			await process_frame
		if i%900==0: print("BATTLE ",i/60,"s ",allies," vs ",n," departures ",g.wing.launches," losses ",g.wing.losses," gun ",rounds.size()," bombs ",bombs.size())
	print("AIR PEAK ",friends," vs ",hostiles," overlap ",snappedf(overlap*DT,0.1),"s gun ",rounds.size()," / ",enemy_shots.size()," bombs ",bombs.size()," hits ",g.war.allied_hits," losses ",g.wing.losses," kills ",g.wing.kills)
	check(f.launches==1 and g.raids.active and g.wing.rotation,"departing starts automatic deployment")
	check(hostiles>=6 and hostiles<=8 and friends>=6 and friends<=10 and overlap>60,"both sides airborne concurrently")
	check(not deck.is_empty() and airborne,"reinforcement rolls and climbs from moving enemy carrier")
	check(not rounds.is_empty() and not enemy_shots.is_empty(),"both sides exchange fire")
	check(not bombs.is_empty(),"strike releases ordnance autonomously")

func orders():
	g.restart(false,false,"iwo")
	g.open_chart()
	g.chart.key(KEY_KP_6)
	check(g.allies.size()==2 and g.allies[0].order=="ground" and g.allies[0].bomber,"ground strike from keypad")
	g.chart.click(g.chart.button_rect(4).get_center())
	check(g.wing.active_count()==0 and g.wing.bombs==12,"ground recall cancels launch")
	g.pilot.cursor=4
	g.pad_button(JOY_BUTTON_DPAD_DOWN)
	g.pad_button(JOY_BUTTON_A)
	check(g.pilot.cursor==5 and g.wing.active_count()==2,"ground strike from gamepad")
	g.ui.queue_redraw()
	await process_frame
	g.close_chart()
	g.low_spec=true
	g.restart(false,false,"iwo")
	g.raids.start(g)
	check(g.raids.count(g)==0,"airspace starts empty")
	g.combat=true
	g.raids.step(g,1.1)
	check(g.raids.count(g)==1 and g.raids.count(g,true)==1,"single departure from island")
	# The first pair must be staggered across the available runways.
	for i in 60*34:
		for base in g.fields:base.step(DT)
		g.raids.step(g,DT)
		for a in g.planes:
			if a.airbase>=0 and g.fields[a.airbase].traffic==a:a.update(DT,g)
		if i==60*5:check(g.raids.count(g)==1,"one departure at a time")
		if i==60*15:check(g.raids.reinforcements==2,"island reserve launch spacing")
	check(g.raids.reinforcements==4 and g.raids.count(g)<=5,"limited island reserve waves")
	# Losing both fields cancels sorties, without drawing an off-map reserve.
	for a in g.planes:a.gone=true
	for base in g.fields:
		g.land.owners[base.index]=true
		g.land.control[base.index]=1
		base.step(DT)
		base.step(14)
	for i in 5:g.raids.step(g,30)
	check(g.raids.reinforcements==4 and g.raids.count(g)==0,"no airborne fallback after loss of both airfields")
	# The new owners may launch from the same strip after consolidation.
	var base=g.airbase_for(true)
	check(base!=null and g.airbase_for(false)==null,"runway ownership follows capture")
	g.f.state="air"
	g.f.p=Vector3(400,290,700)
	g.wing.dispatch("escort")
	for tick in 50:g.wing.step(DT)
	check(base.traffic!=null and base.traffic==g.allies[0] and base.stage=="depart","new owners launch on captured strip")
	g.low_spec=false
	g.restart(false,false,"strike")
	g.raids.start(g)
	g.flagship.parts.bridge=0
	g.flagship.launch_clock=0
	g.raids.step(g,DT)
	check(g.raids.reinforcements==0,"disabled enemy bridge prevents new sorties")
	g.restart(false,false,"defend")
	g.combat=true
	g.raids.start(g)
	g.ops.tick(DT)
	g.raids.step(g,1.1)
	check(g.planes.size()==1 and g.raids.pending()==1,"only one attacker at the first alarm")
	g.flagship.parts.deck=0.0
	g.raids.step(g,30)
	g.ops.tick(30)
	check(g.planes.size()==1 and g.raids.raid_orders.is_empty() and not g.ops.done,"disabled flight deck cannot launch the rest of a raid")
	g.planes[0].dead=true
	g.ops.engaged=true
	g.ops.tick(DT)
	check(g.ops.done,"defense finishes when the disabled carrier has no live threats")
	g.restart(true)
	g.raids.start(g)
	check(not g.raids.active and not g.wing.rotation,"no new aircraft in training")

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	await fleet_air()
	await orders()
	print("AIR BATTLE ",checks-failed," / ",checks)
	g.queue_free()
	await process_frame
	await process_frame
	quit(int(failed>0))
