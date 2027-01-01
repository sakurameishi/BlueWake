extends RefCounted
# Friendly naval air group, entirely separate from the hostile air contacts.
const Frame=preload("res://airframes.gd")
const Flight=preload("res://flight.gd")
var contact=Flight.new()
var cas=preload("res://air_support.gd").new()
var automatic:=false
var relief_delay:=0.0
var airbase:=-1
var ready:=false
var serial:=0
var model
var land
var pos:=Vector3.ZERO
var vel:=Vector3.ZERO
var order:String
var label:String
var status:String
var bomber:=false
var vip:=false
var staged:=true
var dropped:=false
var dead:=false
var gone:=false
var landed:=false
var returning:=false
var hp:={"engine":1.0,"left":1.0,"right":1.0,"tail":1.0,"fuel":1.0}
var stores:={"bomb":0}
var target
var slot:=1.0
var speed:=0.0
var heading:=0.0
var bank:=0.0
var pitch:=0.0
var age:=0.0
var state:="queue"
var timer:=0.0
var smoke_t:=0.0
var fire_t:=0.0
var burst:=0
var break_t:=0.0
# Contacts stay in the sortie roster after leaving. Store indices so a fighter
# and an enemy tracking each other never form a RefCounted reference cycle.
var intercept_id:=-1
var scan_t:=0.0
var entry:=Vector3.ZERO
var tangent:=Vector3.ZERO
var glide_time:=0.0
var run_away:=0.0
var pattern_time:=0.0

func setup(g, task:String, objective, index:int, mission:bool, heavy:=false):
	land=g.land
	order=task
	target=objective
	bomber=order=="strike" or (order=="ground" and heavy)
	vip=mission
	slot=-1.0 if index==0 else 1.0
	stores.bomb=2 if bomber else 0
	if model==null:
		model=Frame.new()
		g.world.add_child(model)
		if land!=null and land.east:
			model.east=true
			model.build("player",g.japanese,int(bomber))
		else:model.build("player",g.japanese)
	contact.gear=0.0
	contact.strut=Vector3.ZERO
	contact.state="air"
	model.set_undercarriage(contact)
	pos=g.home.pos + Vector3(0,17.55,51)
	status="待飞"
	timer=0.2+index*4.8
	model.visible=not staged
	model.position=pos
	model.pose(g.t,0.88,0,0,0,0,0,stores,hp)

func hit(point:Vector3, weapon:String, g, damage_scale:=1.0):
	if dead or gone or staged or state in ["wire","secure","tow"]: return
	var local:Vector3=model.basis.transposed()*(point-pos)
	var part:="engine"
	if absf(local.x)>1.9: part="left" if local.x<0 else "right"
	elif local.z>1.6: part="tail"
	elif local.z>-1.2: part="fuel"
	var force:=0.32 if weapon=="enemy" else (0.21 if weapon=="flak" else 0.41)
	# The edge of a burst should pepper the formation, not damage every
	# wing as severely as a direct hit. The player still faces full flak.
	if weapon=="flak" and bomber and not automatic:
		force*=lerpf(1.0,0.36,smoothstep(5.0,26.0,point.distance_to(pos)))
	hp[part]=maxf(0,hp[part]-force*damage_scale)
	g.fx.flash(point,1.6)
	var total:float=hp.left+hp.right+hp.engine+hp.fuel+hp.tail
	if hp[part]<=0 or total<3.55:
		dead=true
		status="损失"
		g.wing.losses+=1
		g.fx.explode(pos,4.8)
		g.ops.radio(("前线 · " if land!=null and land.east else "舰桥 · ")+label+" 失联")
	elif total<4.35 and not returning and not vip:
		# A lightly damaged bomber already on final attack can clear the
		# defended area sooner by completing its run than turning across it.
		if order=="strike" and not dropped and target!=null and pos.distance_to(target.pos)<1900 and total>3.9 and minf(hp.engine,minf(hp.left,hp.right))>0.38:
			return
		if order=="scout" and not g.ops.contact and total>3.9 and pos.distance_to(g.ops.search_point)<2800 and minf(hp.engine,minf(hp.left,hp.right))>0.38:
			return
		g.ops.radio(label+" · 机体受损，脱离返航")
		rtb()
	elif total>4.57:
		g.ops.radio(label+" · 遭到攻击，请求掩护")

func rtb():
	returning=true
	intercept_id=-1
	if state=="mission":
		state="return"
		status="返航"

func _fly(d:float, goal:Vector3, cruise:float, omega:float):
	var delta:=goal-pos
	var yaw:=wrapf(atan2(delta.x,-delta.z)-heading,-PI,PI)
	var limit:float=omega*(0.62+0.38*minf(hp.left,hp.right))
	var turn:=clampf(yaw/d,-limit,limit)
	var target_bank:=atan(turn*speed/9.81)
	if state=="climb" and (land==null or not land.east):
		# The aircraft can lift off over the planks, before the bow. Ease
		# into a shallow departure bank only once the wingtips are clear.
		var clearance:=smoothstep(127.0,179.0,contact._deck_origin.z-pos.z)
		target_bank=clampf(target_bank,-0.35,0.35)*clearance
	bank=move_toward(bank,target_bank,d*1.65)
	heading=wrapf(heading+turn*d,-PI,PI)
	var vertical:=atan2(delta.y,maxf(90,Vector2(delta.x,delta.z).length()))
	if land!=null: vertical=maxf(vertical,land.avoid(pos,heading,speed))
	pitch=move_toward(pitch,clampf(vertical,-0.40,0.45 if land!=null else 0.39),0.49*d)
	speed=move_toward(speed,cruise*(0.83+0.17*hp.engine),5.4*d)
	vel=Vector3(sin(heading)*cos(pitch),sin(pitch),-cos(heading)*cos(pitch))*speed
	pos+=vel*d

func _pick_threat(g,center:Vector3,course:Vector3)->int:
	var best:=-1
	var score:=INF
	for i in g.planes.size():
		var enemy=g.planes[i]
		if enemy.dead or enemy.gone or (enemy.bomber and enemy.returning): continue
		if land!=null and land.east and enemy.airbase>=0 and g.fields[enemy.airbase].traffic==enemy:continue
		var dist:float=center.distance_to(enemy.pos)
		var range_m:float=pos.distance_to(enemy.pos)
		var raid:bool=enemy.bomber
		if order=="cap" and dist>(4900 if raid else 2400): continue
		if order=="escort" and dist>2450: continue
		# Compare projected risks to the protected aircraft, not just range.
		var closing:float=(enemy.vel-course).dot(enemy.pos.direction_to(center))
		var value:=dist+range_m*0.36-clampf(closing,-60,140)*3.0
		if order=="cap" and raid:
			value-=7000
			if enemy.torpedo_run: value-=630
		elif order=="escort":
			if raid: value+=2650
			elif dist<1200 and enemy.vel.normalized().dot(enemy.pos.direction_to(center))>0.83:
				value-=1650
		# Keep a committed pass. Spread a pair over separate inbound threats,
		# but converge when there is only one priority attacker.
		if i==intercept_id: value-=500
		for other in g.allies:
			if other==self or other.dead or other.gone or other.returning: continue
			if other.intercept_id==i: value+=2100
		if value<score:
			score=value
			best=i
	return best

func _screen(g) -> Array:
	# Escorts pair with live strike aircraft. Without a strike group the
	# player's aircraft becomes their lead. CAP defends the home carrier.
	var center:Vector3=g.home.pos
	var course:Vector3=g.home.vel
	if land!=null and land.east:center=land.goal()
	if order=="escort":
		if g.f.state=="air":
			center=g.f.p
			course=g.f.vel
		var leaders:=[]
		for a in g.allies:
			if not a.bomber or a.dead or a.gone or a.staged: continue
			if not a.returning or a.pos.distance_to(g.home.pos)>1800:
				leaders.append(a)
		var sweep:bool=g.ops.id=="recon" or (g.ops.id=="escort" and not automatic)
		if g.ops.id=="recon" and leaders.is_empty():
			for a in g.allies:
				if a.order=="scout" and not a.dead and not a.gone and not a.returning and not a.staged:
					leaders.append(a)
		if not leaders.is_empty():
			var leader=leaders[-1] if slot>0 else leaders[0]
			# One wingman stays with a separated player. Keep both protecting
			# the strike group while the player is still in formation.
			var screen:bool=sweep and not leader.returning and (not automatic or slot>0)
			if screen or slot>0 or g.f.state!="air" or g.f.p.distance_to(leader.pos)<700:
				center=leader.pos
				course=leader.vel
				if screen and leader.bomber:
					center+=course.normalized()*(660 if automatic or g.ops.id=="escort" else 350)
	if scan_t<=0 or intercept_id>=g.planes.size() or (intercept_id>=0 and (g.planes[intercept_id].dead or g.planes[intercept_id].gone)):
		intercept_id=_pick_threat(g,center,course)
		scan_t=0.28
	return [g.planes[intercept_id] if intercept_id>=0 else null,center,course]

# Hold fire if a friendly would cross the shot during its time of flight.
func _crossing(delta:Vector3,relative:Vector3,flight:float)->bool:
	var time:=clampf(-delta.dot(relative)/maxf(0.01,relative.length_squared()),0.0,flight)
	return (delta+relative*time).length_squared()<14.0*14.0

func _clear_shot(g,aim:Vector3)->bool:
	var flight:=aim.length()/608.0
	var bullet:=aim.normalized()*608.0
	if g.f.state=="air" and _crossing(g.f.p-pos,g.f.vel-bullet,flight): return false
	for a in g.allies:
		if a==self or a.gone or a.dead or a.staged: continue
		if _crossing(a.pos-pos,a.vel-bullet,flight): return false
	return true

func _fighter(d:float,g):
	scan_t-=d
	var contacts:=_screen(g)
	var enemy=contacts[0]
	var center:Vector3=contacts[1]
	var course:Vector3=contacts[2]
	if break_t>0:
		_fly(d,pos+vel*2.0+Vector3(slot*125,96,0),112,0.29)
		return
	if enemy==null:
		if order=="cap" or course.length()<25:
			var phase:=age*0.116+slot*PI*0.5
			status="巡逻"
			_fly(d,center+Vector3(850*sin(phase),310+slot*24,850*cos(phase)-780),100,0.33)
		else:
			status="护航"
			var forward:=course.normalized()
			var point:=center+forward.cross(Vector3.UP)*slot*95+Vector3.UP*44-forward*68
			var close:float=point.distance_to(pos)
			var pace:=clampf(course.length()+clampf((point-pos).dot(forward)*0.19,-24,40),71,143)
			_fly(d,point+forward*minf(195,close*0.42+50),pace,0.41)
		return
	status="截击"
	var distance:float=pos.distance_to(enemy.pos)
	if distance<125:
		break_t=1.8
	var lead:Vector3=enemy.pos
	for i in 3: lead=enemy.pos+enemy.vel*pos.distance_to(lead)/608
	var aim:=lead-pos
	var alignment:=vel.normalized().dot(aim.normalized())
	var assist:bool=automatic and g.land==null
	# Stay on the intercept, but give a player lined up on a nearby target
	# room for their own burst. An explicitly ordered sweep retains its aim.
	var defer:bool=false
	if assist and g.f.state=="air" and enemy.pos.distance_squared_to(g.f.p)<850*850:
		defer=(-g.f.body.z).dot(g.f.p.direction_to(enemy.pos))>0.981
	if not defer and distance<(675 if assist else 795) and distance>100 and fire_t<=0 and alignment>0.97 and _clear_shot(g,aim):
		# Angular error translates to a smaller shot group as range closes.
		var spread:=1.4+distance*0.0075+(1.0-alignment)*65.0
		if assist: spread*=1.55
		var miss:=Vector3(randf_range(-1,1),randf_range(-0.7,0.7),randf_range(-1,1))*spread
		var muzzle_offset:Vector3=model.basis*g.war.muzzle(model)
		var bullet=g.war.spawn("escort",pos+muzzle_offset,(aim+miss-muzzle_offset).normalized()*608,1,1.55)
		bullet.wingman=true
		bullet.support=assist
		burst=(burst+1)%(5 if assist else 6)
		fire_t=(1.48 if assist else 1.05) if burst==0 else 0.13
	# Steer to a cut-off point on a crossing pass. Use the shorter gun lead
	# only in firing range and slow down when settling behind the target.
	var pursuit:=maxf(0.0,distance-670.0)
	var desired:Vector3=lead+enemy.vel*minf(4.0,pursuit/220.0)
	desired+=aim.normalized().cross(Vector3.UP)*slot*minf(102.0,pursuit*0.12)
	desired.y=maxf(desired.y,48)
	var pace:=clampf(enemy.vel.length()+(distance-305.0)*0.13,83.0,133.0)
	_fly(d,desired,pace,0.45)

func _strike(d:float,g):
	if target==null or target.sinking or target.gone:
		rtb()
		return
	if vip and not g.ops.escort_released:
		# Form up over the outbound rendezvous until the player flies
		# alongside or assigns cover on the chart. Do not bomb unattended.
		var hold:Vector3=g.home.pos+Vector3(slot*220,265,-2940)
		hold+=Vector3(520*sin(age*0.16),slot*22,520*cos(age*0.16))
		status="等候领航"
		_fly(d,hold,82,0.24)
		return
	var cruise:=82.0 if vip else 94.0
	var horizontal:Vector3=target.pos-pos
	horizontal.y=0
	var range_m:=horizontal.length()
	var relative:Vector3=vel-target.vel
	var time:float=range_m/maxf(50,speed-target.vel.dot(horizontal.normalized()))
	var objective:Vector3=target.pos+target.vel*time+target.course.z*slot*target.length*0.115
	var point:=objective
	point.y=184+slot*16
	point.x+=slot*clampf((range_m-900)*0.055,0,72)
	status="投弹航线" if range_m<1750 else "编队"
	# Check both racks separately against the future deck in ship space.
	# Semi-implicit gravity adds half a step to the integrated velocity.
	var release:Vector3=pos+model.basis*Vector3(-2.6 if stores.bomb==2 else 2.6,-0.82,-0.2)
	var dy:float=release.y-target.pos.y-target.height
	var vy:=vel.y-0.5*9.81*d
	var fall:float=(vy+sqrt(maxf(0,vy*vy+19.62*dy)))/9.81
	var error:Vector3=release+relative*fall-target.pos
	var deck:Vector3=target.course.transposed()*error
	var track:=Vector3(relative.x,0,relative.z).normalized()
	var along:float=absf(track.dot(target.course.z))
	var interval:=lerpf(0.09,0.30,along*along)
	var ahead:float=(target.course.z*slot*target.length*0.115-error).dot(track)
	var window:float=interval*0.5*relative.length() if stores.bomb==2 else 0.0
	var ready:bool=dy>0 and relative.dot(horizontal)>0 and ahead<=window+1.0
	ready=ready and absf(deck.x)<target.beam*0.40 and absf(deck.z)<target.length*0.36
	if fire_t<=0 and ready and stores.bomb>0 and run_away<=0:
		var round_=g.war.spawn("bomb",release,vel,1,19)
		round_.wingman=true
		stores.bomb-=1
		dropped=true
		fire_t=interval
		if stores.bomb==0:
			g.ops.radio(label+" · 投弹完毕，脱离目标")
			state="egress"
			status="脱离"
			timer=4.0
			return
	# Make room for a full turn instead of releasing the second rack into
	# the sea after a near miss, damage or an evasive change of course.
	if run_away<=0 and range_m<360 and stores.bomb>0: run_away=14.0
	if run_away>0:
		run_away-=d
		status="重新进场"
		point=pos+vel.normalized()*380
		point.y=200
	_fly(d,point,cruise,0.25)

func _mission(d:float,g):
	var endurance:=INF if vip else (240.0 if bomber else 137.0)
	if automatic and order in ["cap","escort"]:
		# Stagger relief instead of withdrawing a complete screen together.
		endurance=(53.0 if serial<=2 else 83.0)+(16.0 if slot>0 else 0.0)
		if intercept_id>=0: endurance+=18.0
		if land!=null and land.east:endurance=129.0+8.0*slot
	if g.land==null and not automatic and order=="escort":
		for a in g.allies:
			if a.bomber and not a.dead and not a.gone and a.pos.distance_to(g.home.pos)>1800:
				endurance=240.0
				break
	if age>endurance+relief_delay and automatic and order in ["cap","escort"] and age<310 and not g.ops.done:
		# Do not leave an entire screen waiting for the same landing lane.
		# Damaged aircraft and direct recalls bypass the relief schedule.
		if g.wing.recovery_count()>=2: relief_delay+=9.0
	if age>endurance+relief_delay:
		g.ops.radio(label+" · 油量到限，返航")
		rtb()
		return
	match order:
		"strike": _strike(d,g)
		"ground":
			var desired:Vector3=cas.guide(self,g,d,1)
			status=cas.status
			if cas.done: rtb()
			else: _fly(d,desired,93 if bomber else 106,0.34)
		"scout":
			if g.ops.contact:
				rtb()
				return
			status="搜索"
			var point:Vector3=g.ops.search_point
			# A threatened scout climbs out of the patrol layer and crosses
			# the search area before starting a wider orbit.
			var pursued:bool=hp.engine+hp.left+hp.right+hp.tail+hp.fuel<4.95
			point.y=885 if pursued else 420
			if pos.distance_to(point)<535: point+=Vector3(sin(age*0.16),0,cos(age*0.16))*1120
			_fly(d,point,144 if pursued else 123,0.32)
		_: _fighter(d,g)


func _approach(d:float,g,wing):
	if land!=null and land.east:
		status="等待跑道"
		var orbit:=Vector3(780*cos(age*0.11),245+slot*33,1010+780*sin(age*0.11))
		_fly(d,g.home.world(orbit),90,0.32)
		return
	# Form a staggered downwind stack astern. Only the cleared aircraft
	# descends to base, others orbit separate fixes away from the runway.
	var relative:Vector3=pos-g.home.pos
	var level:=int(serial/2)%4
	var fix:=Vector3(slot*(420+level*56),118+level*29,1470+level*110)
	var clear:bool=wing.final_plane==null and wing.deck_cd<=0 and wing.launch_gap<=0 and not wing.deck_reserved() and g.home.usable()
	var gap:=relative.distance_to(fix)
	if gap<330 or (absf(relative.x)<710 and relative.z>1420 and relative.z<1960):
		if clear:
			wing.final_plane=self
			state="base"
			status="转弯进近"
			pattern_time=0
			return
		status="等待"
	if status=="等待" and not clear:
		var phase:=age*0.21+serial
		fix+=Vector3(slot*345*(1.0+sin(phase)),0,345*cos(phase))
	_fly(d,g.home.pos+fix,77 if gap<710 else 114,0.46)

func _wave_off(wing):
	if wing.final_plane==self: wing.final_plane=null
	wing.go_arounds+=1
	state="waveoff"
	status="复飞"
	speed=clampf(vel.length(),53,96)
	pitch=maxf(0,pitch)
	timer=6.2

func _base(d:float,g,wing):
	var relative:Vector3=pos-g.home.pos
	pattern_time+=d
	if wing.deck_reserved() or not g.home.usable() or pattern_time>30:
		_wave_off(wing)
		return
	if absf(relative.x)<165 and relative.z>810 and relative.z<1650 and absf(heading)<0.74 and relative.y<155:
		entry=relative
		glide_time=clampf((entry.z-94.0)/44.0,16.0,36.0)
		tangent=(vel-g.home.vel).normalized()*minf(305,entry.z*0.29)
		state="final"
		timer=glide_time
		status="进近"
		return
	_fly(d,g.home.pos+Vector3(0,68,830),66,0.46)

func _final(d:float,g,wing):
	if wing.deck_reserved() or not g.home.usable():
		_wave_off(wing)
		return
	var u:=clampf(1-timer/glide_time,0,1)
	var deck:=Vector3(slot*0.6,Flight.HEIGHT,94+slot*4)
	var approach:=deck+Vector3(0,0.070,1)*glide_time*14
	var next:Vector3=g.home.pos+entry.bezier_interpolate(entry+tangent,approach,deck,u)
	vel=(next-pos)/d
	pos=next
	heading=atan2(vel.x,-vel.z)
	bank=move_toward(bank,0,d)
	pitch=asin(clampf(vel.normalized().y,-0.18,0.18))+0.067
	if pos.y-g.home.pos.y>Flight.HEIGHT+0.12: return
	# Hand off to the same tyre, shock absorber, hook sweep and braking
	# model as the player. A missed wire results in an actual go-around.
	contact.respot(g.home)
	contact.state="rollout"
	contact.p=pos
	contact._arrival=Basis(Vector3.RIGHT,pitch)
	contact._settle_age=0.0
	contact._heave_v=minf(vel.y,-0.3)
	contact.brakes=false
	contact.ground_v=clampf(g.home.vel.z-vel.z,36,47)
	contact.hook_cmd=1
	contact.hook=1
	contact._ride(d,contact.ground_v)
	state="rollout"
	status="接地"
	g.sound.at("touch",pos,0.65)

func _roll(d:float,g,wing):
	contact.step(d,g.home,0,0,0,0,false,false)
	pos=contact.p
	vel=contact.vel
	speed=contact.speed
	heading=0
	pitch=Flight.GROUND_PITCH
	bank=0
	if contact.state=="wire" and state!="wire":
		state="wire"
		status="挂索"
		g.sound.at("wire",pos,0.65)
	elif contact.state=="parked":
		state="secure"
		status="退索"
		timer=1.8
	elif contact.state=="rollout" and pos.z-g.home.pos.z<48:
		_wave_off(wing)

func _clear_deck(d:float,g):
	pos+=g.home.vel*d
	vel=g.home.vel
	contact._deck_origin=g.home.pos
	if state=="secure" and timer<=0:
		contact.cable=-1
		state="tow"
		status="移出跑道"
		timer=3.0
	if state=="tow":
		var u:=clampf(1-timer/3.0,0,1)
		heading=-1.24*smoothstep(0,0.66,u)
		vel+=Vector3(sin(heading),0,-cos(heading))*4.7
		pos+=(vel-g.home.vel)*d
		contact._roll_wheels(d,4.7)
		contact.hook=move_toward(contact.hook,0.0,d)
		if timer<=0: landed=true
	contact.p=pos

func _gear(d:float,g):
	if state in ["rollout","wire","secure","tow"]: return
	contact.p=pos
	contact._deck_origin=g.home.pos
	contact.body=model.basis
	if state=="launch":
		contact.state="deck"
		contact.gear=1.0
		contact._seat_gear()
		contact._roll_wheels(d,speed)
		return
	contact.state="air"
	var landing:=state in ["base","final"]
	var down:bool=landing or (state=="climb" and (pos.z-g.home.pos.z> -127 or pos.y-g.home.pos.y<Flight.HEIGHT+5))
	contact.gear=move_toward(contact.gear,1.0 if down else 0.0,0.5*d)
	contact.hook=move_toward(contact.hook,1.0 if landing else 0.0,0.85*d)
	contact.strut=contact.strut.move_toward(Vector3.ZERO,1.6*d)
	contact.gear_cmd=1 if down else 0
	contact._roll_wheels(d,0.0)

func step(d:float,g,wing):
	if gone: return
	if airbase>=0 and g.land!=null and g.fields[airbase].cycle(self,d,true):return
	# Preserve deck spacing even when recovery temporarily blocks the launch queue.
	if staged and (wing.deck_reserved() or wing.final_plane!=null or not g.home.usable()):
		return
	timer-=d
	fire_t-=d
	break_t-=d
	smoke_t-=d
	if staged:
		pos=g.home.pos+Vector3(slot*0.9,Flight.HEIGHT,54 if bomber else 44)
		if timer>0 or wing.launch_gap>0: return
		var field_only:bool=land!=null and g.japanese
		var base=g.airbase_for(true) if field_only or (land!=null and order in ["escort","ground"] and slot<0) else null
		if base!=null and base.depart(self,true):
			wing.launches+=1
			wing.launch_gap=7.0
			staged=false
			state="launch"
			status="机场起飞"
			return
		if field_only:
			timer=1.0
			status="等待机场"
			return
		wing.launches+=1
		wing.launch_gap=6.5 if bomber else 6.0
		if vip and slot>0:wing.launch_gap=11.0
		staged=false
		model.visible=true
		state="launch"
		speed=0.0
		vel=g.home.vel+Vector3.FORWARD*speed
		status="起飞"
	age+=d
	if dead:
		var previous:=pos
		vel.y-=11*d
		pos+=vel*d
		pitch-=d*0.6
		bank+=d*slot*2.1
		if g.crash.falling_ai(self,previous,d): return
	else:
		match state:
			"launch":
				speed+=d*(8.9 if bomber else 9.7)
				vel=g.home.vel+Vector3.FORWARD*speed
				pos+=vel*d
				pitch=0.044+0.044*smoothstep(50,90,g.home.pos.z-pos.z)
				if pos.z-g.home.pos.z<=(-102.0 if bomber else -86.0):
					state="climb"
					timer=4.6
					speed=vel.length()
			"climb":
				var vector:=Vector3(slot*(98 if bomber else 138),102 if bomber else 154,-455)
				if land!=null and land.east:vector=g.home.basis*vector
				_fly(d,pos+vector,91,0.25)
				if timer<=0: state="return" if returning else "mission"
			"mission": _mission(d,g)
			"egress":
				_fly(d,pos+vel*4+Vector3.UP*55,106,0.25)
				if timer<=0:
					state="mission"
					rtb()
			"return": _approach(d,g,wing)
			"base": _base(d,g,wing)
			"final": _final(d,g,wing)
			"rollout","wire": _roll(d,g,wing)
			"secure","tow": _clear_deck(d,g)
			"waveoff":
				var vector:=Vector3(slot*240,175,-530)
				if land!=null and land.east:vector=g.home.basis*vector
				_fly(d,pos+vector,89,0.31)
				if timer<=0:
					state="return"
					status="重新进场"
	if dead and smoke_t<=0:
		var nearby:bool=pos.distance_squared_to(g.cam.position)<300.0*300.0
		smoke_t=0.0 if nearby else 0.08
		g.fx.falling_trail(pos,vel,d if nearby else 0.08,nearby)
	elif not dead and (hp.engine<0.75 or hp.fuel<0.59) and smoke_t<=0:
		smoke_t=0.16
		g.fx.smoke(pos,1.45,false)
	model.transform=Transform3D(Basis(Vector3.UP,-heading)*Basis(Vector3.RIGHT,pitch)*Basis(Vector3.BACK,-bank),pos)
	var deck:bool=state in ["launch","climb","base","final","wire","rollout","waveoff","secure","tow"]
	if deck or contact.gear>0 or contact.hook>0:
		_gear(d,g)
		model.set_undercarriage(contact)
	var fps_divisor:=4 if pos.distance_squared_to(g.f.p)<900.0*900.0 else 10
	if deck or (g.frames+serial)%fps_divisor==0:
		var rpm:=0.0 if dead or state=="tow" else (0.32 if state in ["wire","secure"] else 0.89)
		model.pose(g.t,rpm,contact.gear,contact.hook,contact.gear,bank,pitch,stores,hp)
