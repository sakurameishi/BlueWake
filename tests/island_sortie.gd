extends SceneTree
# No arguments runs all four launch-to-recovery sorties. Select one with
# -- iwo us, -- iwo jp, -- okinawa us or -- okinawa jp. Third argument: seed.
const Game=preload("res://game.gd")
const DT=1.0/60.0
enum {LAUNCH,RUN,BREAK,LOITER,RETURN,DOWNWIND,BASE,FINAL,APPROACH}
var g
var locked:=false
var goal:=Vector3.ZERO
var released:=false
var hit:=false
var previous_phase:=-1
var support:=0
var rally_stage:=-1
var fire_calls:=0
var stage_mask:=0
var n_waveoff:=0
var full_rate:=false

func _initialize():
	if DisplayServer.get_name()!="headless" or OS.get_cmdline_args().has("--editor"):
		quit(2)
		return
	call_deferred("run")

func run():
	var args:=OS.get_cmdline_user_args()
	full_rate=args.has("full")
	args.erase("full")
	if not args.is_empty() and (args.size()<2 or args[0] not in ["iwo","okinawa"] or args[1] not in ["us","jp"]):
		print("Expected: -- iwo|okinawa us|jp [seed]")
		quit(2)
		return
	var completed:=0
	var total:=0
	for code in ["iwo","okinawa"]:
		for side in ["us","jp"]:
			if not args.is_empty() and (args[0]!=code or args[1]!=side): continue
			total+=1
			if await fly(code,side,int(args[2]) if args.size()>2 else 27): completed+=1
	print("ISLAND SORTIES ",completed," / ",total)
	quit(0 if total>0 and completed==total else 1)

func fly(code:String,side:String,sample:int)->bool:
	locked=false
	goal=Vector3.ZERO
	released=false
	hit=false
	previous_phase=-1
	support=0
	rally_stage=-1
	fire_calls=0
	stage_mask=0
	n_waveoff=0
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.japanese=side=="jp"
	seed(sample)
	g.restart(false,false,code)
	var ok:bool=await sortie(code)
	print("ISLAND ",code," ",side," ","PASS" if ok else "FAIL")
	g.queue_free()
	await process_frame
	await process_frame
	return ok

func point_at(course:float,altitude:float):
	var f=g.f
	var lead:=clampf(wrapf(course-f.heading,-PI,PI),-0.84,0.84)
	var pitch:=clampf((altitude-f.p.y)/maxf(150,f.speed*3.0),-0.16,0.18)
	if f.speed<f.stall_speed()+5: pitch=minf(pitch,0.025)
	f.point((lead-wrapf(f.target_h-f.heading,-PI,PI))/0.00168,(f.target_p-pitch)/0.00133)

func strike():
	var f=g.f
	if not locked:
		goal=g.land.goal()
		if g.japanese:
			# Suppress a landed flak battery. The cruiser addresses armour
			# separately so its salvo does not destroy our aiming point.
			goal=g.land.point(-164,886)
			var best:=INF
			for u in g.land.units:
				if u.dead or u.friendly or u.kind!="aa": continue
				var range_m:float=u.pos.distance_to(f.p)
				if range_m<best:
					best=range_m
					goal=u.aim_point()
		if goal.distance_to(f.p)<900: locked=true
	var offset:Vector3=goal-f.p
	var axis:Vector3=f.vel*Vector3(1,0,1)
	var along:float=offset.dot(axis.normalized())
	if along>260: point_at(atan2(offset.x,-offset.z),325 if g.japanese else 225)
	if along>1160 or released or g.war.heavy_cd>0: return
	var delta:Vector3=g.war.impact()-goal
	var left:float=-delta.dot(axis.normalized())
	if left<=-0.9 and left> -135:
		g.war.drop()
		released=f.ammo.bomb<2
		print("Release t=",roundi(g.seconds)," goal ",Vector3i(goal)," predicted offset ",Vector3i(delta)," ammo ",f.ammo.bomb)

func commands(tick:int):
	var land=g.land
	var point:Vector3=land.goal()
	var stage:int=2*land.phase+int(land.push>=3)
	if rally_stage!=stage or tick%600==0:
		if previous_phase!=land.phase:
			print("Objective ",land.phase," t=",roundi(g.seconds)," goal ",Vector3i(point))
			previous_phase=land.phase
		stage_mask |= 1<<land.phase
		var rally:Vector3=land.zones[land.phase]
		g.open_chart()
		# Two manoeuvres, with orders for an actual change of position
		# when the enemy counterattacks. Do not farm repeated clicks.
		if rally_stage!=stage:
			rally_stage=stage
			if land.push>=3:rally.x+=48.0
			var troops:bool=land.command("infantry",rally)
			var tanks:bool=land.command("armor",rally)
			if troops and tanks:support+=1
		# Keep cover over the extended campaign, using regular deck
		# orders and the same reserve of fighters available to a human.
		if g.wing.deck_cd<=0 and g.wing._flying("escort")<4 and g.wing.fighters>=2:
			g.order("escort")
		g.close_chart()
	if land.fire_cd<=0.0 and (g.japanese or released) and land.wave_ready:
		# Engage enemy troops with naval fire, without shelling our own rally point.
		if not g.japanese:
			var nearest:=INF
			for enemy in land.units:
				if enemy.friendly or enemy.dead: continue
				var distance:float=enemy.pos.distance_to(land.zones[land.phase])
				if distance>145: continue
				if enemy.kind=="tank": distance-=90
				if distance<nearest:
					point=enemy.aim_point()
					nearest=distance
			if nearest==INF: return
		for ally in land.units:
			if ally.dead or not ally.friendly: continue
			if ally.pos.distance_to(point)<30: return
		g.open_chart()
		var accepted:bool=land.command("fire",point)
		g.close_chart()
		if accepted and land.fire_cd>0: fire_calls+=1

func sortie(code:String)->bool:
	var f=g.f
	if g.land==null or g.ops.id!=code or f.state!="deck" or f.ammo.bomb!=2 or g.ops.done:
		print("Bad starting state ",g.ops.id," ",f.state," bombs ",f.ammo.bomb)
		return false
	g.open_chart()
	var escort:bool=g.order("escort")
	g.close_chart()
	if not escort: return false
	g.flight_key(KEY_2)
	g.flight_key(KEY_B)
	var leg:=LAUNCH
	var rtb:=false
	var caught:=false
	var circling:=false
	var tick:=0
	while tick<60*1240:
		var rel:Vector3=f.p-g.home.pos
		if g.combat and not g.ops.done and tick%30==0: commands(tick)
		var speed:=110.0
		if f.state=="air" and not g.guidance:
			if leg==LAUNCH:
				g.flight_key(KEY_G)
				g.flight_key(KEY_F)
				leg=LOITER if released else RUN
			if leg==RUN:
				strike()
				if (g.japanese and released) or f.p.z<goal.z-90: leg=BREAK
			if leg==BREAK:
				speed=96
				if g.japanese:
					# Break left after release. Return to the carrier's
					# defensive umbrella, clear of the landing approach.
					point_at(f.heading-0.86,294)
					if f.heading< -2.35: leg=RETURN if g.ops.done else LOITER
				else:
					point_at(PI-0.09,245)
					if f.heading>2.8: leg=RETURN if g.ops.done else LOITER
			if leg==LOITER:
				speed=100
				if rel.z>490: circling=true
				# Stay with the moving carrier. Otherwise flying circles around
				# the original launch point leaves a damaged aircraft 8 km astern.
				if not circling or rel.z>2400:
					point_at(atan2(1120-rel.x,rel.z-1340),248)
				else:
					point_at(f.heading+0.86,248)
				if g.ops.done: leg=RETURN
			if leg==APPROACH:
				n_waveoff+=1
				if n_waveoff>2: break
				leg=RETURN
			if leg in [RETURN,DOWNWIND,BASE,FINAL]:
				if leg==RETURN and rel.z> -750 and rel.x>775: leg=DOWNWIND
				if leg==DOWNWIND and rel.z>1480: leg=BASE
				if leg==BASE and rel.x<310 and rel.z>1280: leg=FINAL
				var aim:=Vector3(890,170,1830)
				speed=108 if rel.z<500 else 94
				if leg==RETURN:
					aim=Vector3(1290,204,-310)
					if f.gear_cmd>0 and f.speed<90:
						g.flight_key(KEY_G)
						g.flight_key(KEY_F)
						g.flight_key(KEY_H)
				elif leg==BASE:
					speed=77
					aim=Vector3(0,151,1830)
				elif leg==FINAL:
					speed=maxf(66,f.approach_speed()+11)
					aim=Vector3(0,128,890)
					if f.speed<90 and f.gear_cmd==0:
						g.flight_key(KEY_G)
						g.flight_key(KEY_F)
						g.flight_key(KEY_H)
				point_at(atan2(aim.x-rel.x,rel.z-aim.z),aim.y)
				if leg==FINAL and absf(f.heading)<0.34 and absf(rel.x)<150 and rel.z<2530:
					if not g.approach.armed:g.flight_key(KEY_L)
					if g.guidance: leg=APPROACH
		var power:=clampf((0.45+0.085*(speed-f.speed))/maxf(0.35,0.23+0.77*f.hp.engine),0,1)
		var throttle:=clampf((power-f.power)*6,-1,1) if not g.guidance else 0.0
		var brake:bool=not g.guidance and f.speed>speed+7
		# The ground simulation runs at 10 Hz. Integrate at that cadence
		# during loiter and navigation, at flight rate during takeoff,
		# bombing and final approach. Passing 'full' keeps 60 Hz throughout.
		var stride:=1
		if not full_rate and leg in [LOITER,RETURN,DOWNWIND,BASE]:
			stride=6 if tick%6==0 else 6-tick%6
		var pull:=0.8 if f.state=="deck" and rel.z-f.ground_v*DT*stride < -82.0 else 0.0
		g.simulate(DT*stride,throttle,0,0,pull,f.state=="deck",brake)
		tick+=stride
		if g.mode=="crash":
			var battle=g.land
			var old_reserves:int=g.reserves
			for i in 60*24:
				g.simulate(DT)
				tick+=1
				if g.crash.impact_time>=0:
					g.crash.skip()
					break
			if g.mode!="reserve":break
			g.choose(0)
			if g.land!=battle or old_reserves-1!=g.reserves or f.state!="deck":return false
			g.flight_key(KEY_2)
			g.flight_key(KEY_B)
			leg=LAUNCH
			circling=false
			locked=false
			print("Relief aircraft ",g.reserves," left at ",roundi(g.seconds))
			continue
		if g.mode=="victory": g.choose(1)
		if released and g.land.hits>0: hit=true
		if g.ops.done and not rtb:
			if f.state!="air" or f.recoveries!=0 or g.mode!="flying": return false
			if g.land.wave_total!=12 or g.ops.run_time<720.0 or g.ops.run_time>960.0:
				print("Unexpected battle length ",g.ops.run_time," waves ",g.land.wave_total)
				return false
			rtb=g.navigate and g.selected==g.home
			print("RTB ",roundi(g.seconds)," s, phases ",stage_mask," fire calls ",fire_calls)
		if f.state=="wire" and f.cable>=0: caught=true
		if g.mode=="clear" and not (rtb and caught and f.state=="parked"): return false
		if tick%120==0:
			g.look(DT)
			await process_frame
		if tick%1200==0:
			print("t=",tick/60," leg ",leg," ",Vector3i(rel)," speed ",roundi(f.speed)," hdg ",roundi(rad_to_deg(f.heading))," phase ",g.land.phase," broken ",g.land.broken," hits ",g.land.hits," KO ",g.land.knocked_out," line ",g.land.results," active ",g.land.committed," reinforced ",g.land.reinforced," push ",g.land.push," force ",g.land.attackers,"/",g.land.defenders)
		if g.mode!="flying": break
	var success:bool=released and hit and rtb and caught and fire_calls>0 and support>0 and stage_mask==7 and g.land.phase==3 and g.land.results.count("held" if g.japanese else "taken")==3
	success=success and g.mode=="clear" and f.state=="parked" and f.recoveries==1 and f.cable>=0 and g.records.get(g.record_id(code),0)>0
	print(g.carrier_name()," ",g.mode," t=",snappedf(g.seconds,0.1)," dropped=",2-f.ammo.bomb," hit=",hit," wire=",f.cable+1," phase=",g.land.phase," phases=",stage_mask," support=",support," calls=",fire_calls," fuel=",f.fuel," hp=",f.hp," ",f.reason)
	return success
