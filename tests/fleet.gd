extends SceneTree
# Two complete sorties. Exercise the normal controls, moving targets and arrestor wires.
const Game=preload("res://game.gd")
const DT=1.0/60.0
enum {LAUNCH, RUN, BREAK, DOWNWIND, BASE, FINAL, APPROACH}
var g

func _initialize():
	if DisplayServer.get_name()!="headless":
		quit(2)
		return
	call_deferred("run")

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	var us:bool=await sortie(false)
	var jp:bool=await sortie(true)
	g.queue_free()
	await process_frame
	if us and jp: print("FLEET PASS")
	else: print("FLEET FAIL")
	quit(0 if us and jp else 1)

# Aim the pointer in the desired direction without changing the actual flight path.
func point_at(course:float,altitude:float):
	var f=g.f
	var lead:=clampf(wrapf(course-f.heading,-PI,PI),-0.84,0.84)
	var pitch:=clampf((altitude-f.p.y)/maxf(150,f.speed*3.0),-0.16,0.18)
	if f.speed<f.stall_speed()+5: pitch=minf(pitch,0.025)
	f.point((lead-wrapf(f.target_h-f.heading,-PI,PI))/0.00168,(f.target_p-pitch)/0.00133)

# Centre the pair on the predicted flight deck, allowing for the release interval.
func bombing_run():
	var f=g.f
	var cv=g.flagship
	var delta:Vector3=cv.pos-f.p
	var closing:Vector3=f.vel-cv.vel
	closing.y=0
	var eta:=maxf(0.0,delta.dot(closing)/maxf(closing.length_squared(),1))
	var intercept:Vector3=delta+cv.vel*eta
	if eta>2.0: point_at(atan2(intercept.x,-intercept.z),175)
	if f.ammo.bomb==0 or g.war.heavy_cd>0: return
	var deck_y:float=cv.pos.y+cv.height
	var fall:float=(f.vel.y+sqrt(f.vel.y*f.vel.y+19.62*maxf(0,f.p.y-deck_y)))/9.81
	var deck_center:Vector3=cv.pos+Vector3.UP*cv.height+cv.vel*fall
	var miss:Vector3=g.war.impact(deck_y)-deck_center
	var ahead:float=-miss.dot(closing.normalized())
	if ahead<=0.2*closing.length() and ahead> -90:
		g.war.drop()
		print("Release at ",snappedf(g.seconds,0.1)," s, predicted deck offset ",Vector3i(miss))

func sortie(jp:bool)->bool:
	g.japanese=jp
	seed(27)
	g.restart(false,false,"fleet")
	# Isolate the final attack and voluntary carrier recovery. The long
	# battle, reinforcements and counterstrikes run in sea_campaign.gd.
	g.ops.stage=g.ops.STAGES
	var f=g.f
	var cv=g.flagship
	if g.ops.id!="fleet" or f.state!="deck" or f.ammo.bomb!=2 or g.ops.done: return false
	g.open_chart()
	# Take fighter cover over the enemy fleet. The next automatic
	# section guards our carrier while we cross the enemy patrol.
	if not g.order("escort"): return false
	g.close_chart()
	g.flight_key(KEY_2)
	g.flight_key(KEY_B)
	var leg:=LAUNCH
	var hit:=false
	var wide_exit:=false
	var rtb:=false
	var caught:=false
	for tick in 60*340:
		var rel:Vector3=f.p-g.home.pos
		var speed:=110.0
		if f.state=="air" and not g.guidance:
			if leg==LAUNCH:
				g.flight_key(KEY_G)
				g.flight_key(KEY_F)
				leg=RUN
			if leg==RUN:
				bombing_run()
				if f.p.z<cv.pos.z-90:
					# A damaged wing now pulls towards the weaker side.
					# Leave the attack corridor with a climbing offset when
					# already hit hard, then rejoin the same carrier circuit.
					wide_exit=minf(f.hp.left,f.hp.right)<0.8
					leg=BREAK
			if leg==BREAK:
				speed=96
				point_at(PI-0.09,260 if wide_exit else 183)
				if f.heading>2.8: leg=DOWNWIND
			if leg in [DOWNWIND,BASE,FINAL]:
				# Fly around the moving carrier, then turn onto its stern from the right.
				if leg==DOWNWIND and rel.z>1480: leg=BASE
				if leg==BASE and rel.x<310 and rel.z>1280: leg=FINAL
				var aim:=Vector3(890,170,1830)
				if wide_exit and rel.z<0:aim=Vector3(1380,250,1830)
				speed=108 if rel.z<500 else 94
				if leg==BASE:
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
		var pull:=0.8 if f.state=="deck" and rel.z-f.ground_v*DT < -82.0 else 0.0
		g.simulate(DT,throttle,0,0,pull,f.state=="deck",brake)
		if g.mode=="victory": g.choose(1)
		# Only player hits update last_hit. Fleet artillery must not satisfy this check.
		if f.ammo.bomb<2 and g.war.hit_time>0 and g.war.last_hit.begins_with(cv.label): hit=true
		if g.ops.done and not rtb:
			if not cv.sinking or f.state!="air" or f.recoveries!=0 or g.mode!="flying": return false
			rtb=g.navigate and g.selected==g.home
		if f.state=="wire" and f.cable>=0: caught=true
		if g.mode=="clear" and not (rtb and caught and f.state=="parked"): return false
		if tick%60==0:
			g.look(DT)
			await process_frame
		if tick%900==0:
			print("Fleet ",tick/60," s leg ",leg," ",Vector3i(rel)," speed ",roundi(f.speed)," hdg ",roundi(rad_to_deg(f.heading))," deck ",cv.parts.deck," hit ",hit)
		if g.mode!="flying": break
	var success:bool=hit and f.ammo.bomb==0 and cv.sinking and g.war.sinks>=1 and rtb and caught
	success=success and g.mode=="clear" and f.state=="parked" and f.recoveries==1 and f.cable>=0 and g.records.get(g.record_id("fleet"),0)>0
	print(g.carrier_name()," fleet ",g.mode," t=",snappedf(g.seconds,0.1)," hit=",hit," wire=",f.cable+1," hp=",f.hp," ",f.reason)
	return success
