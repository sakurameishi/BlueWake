extends SceneTree
# Play three command missions from launch through the return to the moving deck.
const Game = preload("res://game.gd")
const DT = 1.0/60.0
var g
var failures:=0
var checks:=0
func _initialize():
	if DisplayServer.get_name()!="headless":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool, label:String):
	checks+=1
	if not ok: failures+=1
	print("PASS " if ok else "FAIL ",label)

func draw():
	g.ui.queue_redraw()
	await process_frame
	await process_frame

func key(k):
	var ev:=InputEventKey.new()
	ev.keycode=k
	ev.pressed=true
	g.sim_only=false
	g._input(ev)
	g.sim_only=true

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	for jp in [false,true]:
		g.japanese=jp
		for op in ["defend","escort","recon"]:
			await sortie(op)
	print("OPERATIONS ",checks-failures," / ",checks)
	g.queue_free()
	await process_frame
	await process_frame
	quit(int(failures>0))

func sortie(op:String):
	seed(51)
	g.restart(false,false,op)
	# The full progression is tested separately. Fly a real last group
	# through its turn for home, combat, and voluntary carrier recovery.
	if op=="defend":
		g.ops.wave=g.ops.RAID_TIMES.size()-3
		g.ops.run_time=g.ops.RAID_TIMES[g.ops.wave]
	else:
		g.ops.stage=g.ops.STAGES
		if op=="escort":g.ops.escort_saved=2
	var f=g.f
	key(KEY_O)
	await draw()
	var order_key={"defend":KEY_1,"escort":KEY_2,"recon":KEY_3}[op]
	key(order_key)
	check(g.mode=="chart" and g.wing.deck_cd>0 and g.seconds==0,op+" command before launch")
	key(KEY_O)
	f.power=1
	f.operate(KEY_B,g.home)
	var sent:=false
	var next_command:float=g.ops.run_time+40.0
	var leg:=0
	var dir:=1.0
	var caught:=false
	for i in range(60*550):
		var rel:Vector3=f.p-g.home.pos
		var brake:=false
		if f.state=="air" and not g.ops.done:
			if f.gear_cmd==1:
				f.operate(KEY_G,g.home)
				f.operate(KEY_F,g.home)
			if f.p.y>190: f.target_p=0
			if f.p.y>145:
				f.target_h=wrapf(f.heading+0.86,-PI,PI)
				f.power=0.69
			if g.ops.run_time>=next_command and not g.ops.counter:
				var order:="cap"
				if op=="escort": order="escort"
				elif op=="recon": order="strike" if g.ops.contact else "escort"
				g.open_chart()
				if order=="strike": g.chart.click(g.chart.map_point(g.flagship.pos))
				var given:bool=g.order(order)
				if given and order=="strike": sent=true
				g.close_chart()
				next_command=g.ops.run_time+(95 if given and (op!="recon" or order=="strike") else 6)
		elif f.state=="air" and not g.guidance:
			if leg==0:
				check(g.navigate and g.selected==g.home and f.recoveries==0 and g.mode=="flying",op+" voluntary return remains playable")
				dir=1.0 if rel.x>=0 else -1.0
				leg=1
				print("RTB ",op," at ",int(g.seconds)," s ",Vector3i(rel)," hdg ",int(rad_to_deg(f.heading)))
			var aim:=Vector3(760*dir,175,2200)
			var cruise:=94.0
			if leg==1 and (rel.distance_to(aim)<240 or rel.z>2000):leg=2
			if leg==2:
				aim=Vector3(0,170,2200)
				cruise=76
				if absf(rel.x)<285 and rel.z>1730: leg=3
			if leg==3:
				cruise=67
				aim=Vector3(0,147,1310)
				if f.gear_cmd==0 and f.speed<90:
					f.operate(KEY_G,g.home)
					f.operate(KEY_F,g.home)
					f.operate(KEY_H,g.home)
			f.power=clampf(0.43+0.095*(cruise-f.speed),0,1)
			brake=f.speed>cruise+7
			f.target_h=atan2(aim.x-rel.x,rel.z-aim.z)
			f.target_p=clampf((aim.y-f.p.y)*0.003,-0.15,0.13)
			if leg==3 and absf(f.heading)<0.32 and absf(rel.x)<185 and rel.z<2520:
				if not g.approach.armed:g.toggle_ils()
				if g.guidance: leg=4
		var pull:=0.8 if f.state=="deck" and rel.z-f.ground_v*DT < -82.0 else 0.0
		g.simulate(DT,0,0,0,pull,false,brake)
		if g.mode=="victory": g.choose(1)
		if g.f.state=="wire": caught=true
		if i%50==0:
			g.look(DT)
			await process_frame
		if i%600==0 and leg>0: print("leg ",leg," ",Vector3i(rel)," ",roundi(rad_to_deg(f.heading))," ",roundi(f.speed)," ",g.guidance)
		if g.mode!="flying": break
	print(g.carrier_name(),"  ",op,"  ",g.mode,"  ",snappedf(g.seconds,0.1)," s  ",f.reason,"   wire ",f.cable+1," hit ",g.war.allied_hits," losses ",g.wing.losses)
	if op=="defend":
		check(g.ops.wave==8 and g.ops.threat_count==0 and g.home.usable(),"eight waves defended")
		check(g.wing.bombs==12 and g.wing.bombers==6,"defense keeps bombers on standby")
	if op=="escort": check(g.ops.escaped>0 and g.ops.escort_saved>=2,"protected bomber returned after attack")
	if op=="recon": check(sent and g.ops.contact and not g.ops.spotted_self and g.war.allied_hits>0 and g.flagship.sinking,"scout to strike chain")
	check(g.mode=="clear" and f.state=="parked" and f.recoveries==1 and caught and g.records.get(g.record_id(op),0)>0,op+" recovery and record")
	await draw()
