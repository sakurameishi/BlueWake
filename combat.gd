extends RefCounted
# Projectiles are integrated in world space. Each frame tests a swept segment.
const Muzzle=preload("res://muzzle.gd")
const Effects=preload("res://effects.gd")
var g
var shots := []
var _flashes := []
var cooldown := 0.0
var heavy_cd := 0.0
var heat := 0.0
var overheated := false
var hit_time := 0.0
var last_hit := ""
var weapon := "rocket"
var cannon_count := 0
var sinks := 0
var allied_hits := 0
var allied_ship_hits := {}
const RELEASE_LIFE := {"rocket":6.0,"bomb":32.0,"torpedo":121.0}
const GRAVITY := 9.81
const WATER_Y := 0.1
const DAMAGE = {"left":"左翼","right":"右翼","engine":"发动机","tail":"尾翼","gear":"起落架","hook":"尾钩","fuel":"油箱","guns":"机炮"}

func _init(game):
	g = game

func spawn(k:String, pos:Vector3, v:Vector3, team:int, life:float):
	var shot := {"k":k,"pos":pos,"v":v,"team":team,"life":life,"wet":false,"travel":0.0,"trail":0.0,"wingman":false}
	shot.model = g.fx.tracer("enemy" if team==2 and k=="gun" else k)
	shot.model.position = pos
	# Ground guns may spawn after this frame's combat step. Keep the
	# whole trail behind the projectile and outside of the barrel.
	if k in ["gun","escort","enemy","aa","rifle","tank"]:
		shot.model.visible=false
	shots.append(shot)
	return shot

func gun_dir() -> Vector3: return -g.f.body.z

func muzzle(aircraft:Node3D, player:=false)->Vector3:
	if not player: g.sound.at("aa",aircraft.position,0.85)
	var node=aircraft.get_node_or_null("MuzzleFlash")
	if node==null:
		node=Muzzle.new()
		aircraft.add_child(node)
	if not node.visible: _flashes.append(node)
	return node.trigger(aircraft,player)

func shoot():
	var f = g.f
	if f.state!="air" or cooldown>0 or overheated: return
	if f.ammo.gun<1 or f.hp.guns<=0:
		g.ambience.dry(g.sound)
		return
	cooldown = 0.062 / maxf(f.hp.guns,0.39)
	heat += 0.023
	if heat>1:
		overheated = true
		f.notify("机炮过热  /  等待冷却")
	f.ammo.gun -= 1
	cannon_count += 1
	var offset:Vector3 = f.body*muzzle(g.aircraft,true)
	var point:Vector3 = f.p+offset
	var dir := gun_dir() + Vector3(randf_range(-0.003,0.003),randf_range(-0.003,0.003),0) - offset/420.0
	spawn("gun",point,dir.normalized()*810+f.vel,0,2.1)
	g.sound.play("gun",0.61)

func fish_ok() -> bool:
	var f=g.f
	return f.p.y>=7 and f.p.y<=65 and f.speed<115 and absf(f.pitch)<0.24 and absf(f.bank)<0.39

# Next live rack, before decrementing the ammunition count. The optical
# sight can sample the release without firing or changing the rack order.
func release_vectors() -> Array:
	var f=g.f
	var count:int=maxi(1,f.ammo[weapon])
	var side:int=-1 if count%2==0 else 1
	match weapon:
		"rocket":
			var point:Vector3=f.p+f.body*(g.aircraft.rocket_port(count) if f.east else Vector3(side*(3.6+0.44*floor((8-count)/2.0)),-0.6,-1.7))
			var dir:Vector3=(gun_dir()-f.body.x*side*0.007).normalized()
			return [point,f.vel+dir*380]
		"bomb":
			return [f.p+f.body*preload("res://flight.gd").bomb_port(count),f.vel]
		"torpedo":
			return [f.p+f.body*Vector3(0,-1.17,-1.25),f.vel]
	return [f.p,f.vel+gun_dir()*810.0]

# The cockpit uses the same discrete update as advance(). Trace solid
# ground and surviving structures, never aircraft, vessels or ground units.
func optical_impact(y:float=WATER_Y) -> Vector3:
	if not RELEASE_LIFE.has(weapon): return Vector3.INF
	var release:=release_vectors()
	var p:Vector3=release[0]
	var v:Vector3=release[1]
	var remaining:float=RELEASE_LIFE[weapon]
	var dt:=1.0/60.0
	while remaining>0.0:
		remaining-=dt
		v.y-=GRAVITY*dt
		var next:=p+v*dt
		var crosses:=p.y>=y and next.y<=y and v.y<0.0
		# A raised reference plane cuts the swept segment. At sea level
		# preserve the actual entry frame, including its horizontal travel.
		if crosses and y>WATER_Y:
			next=p.lerp(next,(p.y-y)/(p.y-next.y))
			next.y=y
		if g.land!=null or (g.online!=null and g.online.active and g.online.ground!=null):
			var ground:Array=(g.land if g.land!=null else g.online.ground).trace(p,next,0.13,false)
			if not ground.is_empty(): return ground[0]
		if crosses and y>WATER_Y: return next
		if next.y<=WATER_Y:
			return Vector3(next.x,WATER_Y,next.z) if y<=WATER_Y else Vector3.INF
		p=next
	return Vector3.INF

func drop():
	var f = g.f
	if f.state!="air" or heavy_cd>0: return
	if f.ammo[weapon]<=0:
		g.ambience.dry(g.sound)
		f.notify("挂架已空  /  返舰整备",1.7)
		return
	if weapon=="torpedo" and not fish_ok():
		f.notify("鱼雷投放限制  /  高度 7–65 m · 速度 <414 km/h · 保持平稳",2.8)
		return
	var release:=release_vectors()
	f.ammo[weapon] -= 1
	spawn(weapon,release[0],release[1],0,RELEASE_LIFE[weapon])
	match weapon:
		"rocket":
			heavy_cd = 0.23
			g.sound.play("rocket")
		"bomb":
			heavy_cd = 0.38
			g.sound.play("release")
		"torpedo":
			heavy_cd = 1.0
			g.sound.play("release")

func impact(y:float=0.0) -> Vector3:
	var f = g.f
	var vel:Vector3 = f.vel + (gun_dir()*380 if weapon=="rocket" else Vector3.ZERO)
	var time:float = (vel.y+sqrt(maxf(0,vel.y*vel.y+19.62*(f.p.y-y))))/9.81
	if g.land!=null and weapon in ["rocket","bomb"]:
		# Follow the prediction arc across ridges instead of solving for sea level.
		var a:Vector3=f.p
		var steps:=clampi(ceili(time*vel.length()/56.0),4,140)
		for i in range(1,steps+1):
			var t:=time*float(i)/steps
			var b:Vector3=f.p+vel*t+Vector3.DOWN*4.905*t*t
			var hit:Array=g.land.trace(a,b,0.0,false)
			if not hit.is_empty(): return hit[0]
			a=b
	return Vector3(f.p.x+vel.x*time,y,f.p.z+vel.z*time)

func naval_fire(s,d:float):
	if s.sinking: return
	var fleet:bool=g.fleet!=null
	if fleet: g.fleet.fire(s)
	if s.friendly:
		var nearest := 2150.0
		var best
		for a in g.planes:
			var dist:float = a.pos.distance_to(s.pos)
			if not a.dead and not a.gone and dist<nearest:
				best = a
				nearest = dist
		if best!=null:
			if s.surface_id<0: s.target = best.pos
			if s.aa_clock<=0 and s.parts.aa>0:
				s.aa_clock = 0.72 if s==g.home else s.SPEC[s.kind][4]*1.45
				var shore_support:bool=s.kind=="cruiser" and g.land!=null and s==g.land.support
				if shore_support: s.aa_clock*=0.4
				var origin:Vector3 = s.pos+Vector3(-14,15,-28) if s==g.home else s.pos+s.course*Vector3(-s.beam*0.4,s.height+2,-s.length*0.18)
				g.sound.at("aa",origin)
				if fleet or shore_support: g.fx.flash(origin,1.34)
				var shot:Dictionary=spawn("escort",origin,intercept(origin,best.pos,best.vel,595,12),1,3.8)
				if shore_support: shot.aa_scale=0.24
		return
	# Suppress ship position leaks and remote artillery until contact.
	if not g.ops.contact: return
	var f=g.f
	var range_air:float = s.pos.distance_to(f.p) if f.state=="air" else INF
	var range_ship:float = s.pos.distance_to(g.home.pos)
	var aa_point:Vector3 = f.p
	var aa_vel:Vector3 = f.vel
	for ally in g.allies:
		if ally.gone or ally.dead or ally.staged: continue
		var dist:float = s.pos.distance_to(ally.pos)
		if dist<range_air:
			aa_point = ally.pos
			aa_vel = ally.vel
			range_air = dist
	if s.surface_id<0: s.target = aa_point if range_air<1920 else g.home.pos
	if s.aa_clock<=0 and s.parts.aa>0 and range_air<1920:
		var mult := 1.0 if s.parts.bridge>0 else 2.4
		s.aa_clock = s.SPEC[s.kind][4]*mult/maxf(0.5,s.parts.aa)*randf_range(0.75,1.2)
		var side := 1 if s.local(aa_point).x>0 else -1
		var src:Vector3 = s.pos+s.course*Vector3(side*s.beam*0.42,s.height+1.4,randf_range(-s.length*0.31,s.length*0.31))
		var flak:bool = range_air>530
		var v := intercept(src,aa_point,aa_vel,460,(29.0 if flak else 19.0)*mult)
		spawn("flak" if flak else "aa",src,v,2,range_air/460.0 if flak else 2.0)
		g.fx.flash(src,1.32)
		g.sound.at("aa",src)
	if fleet: return
	if s.gun_clock<=0 and s.parts.guns>0 and range_ship<(6100 if s.kind=="battleship" else 3200):
		s.gun_clock = (34 if s.kind=="battleship" else 43)*(1 if s.parts.bridge>0 else 2)
		var source:Vector3 = s.pos+s.course*Vector3(15 if s.kind=="carrier" else 0,s.height+4,-s.length*0.27)
		var t:float = maxf(range_ship/421.0,0.25)
		var goal:Vector3 = g.home.pos+g.home.vel*t+Vector3(randf_range(-103,103),11,randf_range(-178,178))
		var v:Vector3 = (goal-source)/t+Vector3.UP*4.905*t
		spawn("shell",source,v,2,t+4)
		g.fx.flash(source,2.1)
		g.sound.at("heavy" if s.kind=="battleship" else "medium",source)

func intercept(origin:Vector3, point:Vector3, v:Vector3, speed:float, spread:float) -> Vector3:
	var lead := point
	for i in 3: lead = point+v*(origin.distance_to(lead)/speed)
	return (lead-origin+Vector3(randf_range(-spread,spread),randf_range(-spread,spread),randf_range(-spread,spread))).normalized()*speed

func step(d:float):
	for i in range(_flashes.size()-1,-1,-1):
		var flash=_flashes[i]
		if is_instance_valid(flash): flash.advance(d)
		if not is_instance_valid(flash) or not flash.visible: _flashes.remove_at(i)
	hit_time -= d
	heavy_cd -= d
	cooldown -= d
	heat = maxf(0,heat-d*0.18)
	if heat<0.29: overheated = false
	for i in range(shots.size()-1,-1,-1):
		var s = shots[i]
		# Only island AA carries aa_scale. The effect observes the mesh,
		# never creates another projectile, and uses no simulation RNG.
		if s.has("aa_scale") and not s.has("traced") and g.fx is Effects:
			g.fx.follow_aa(s.model,s.pos,s.v,s.team,s.get("field_mg",false))
			s.traced=true
		if advance(s,d):
			s.model.queue_free()
			shots.remove_at(i)

func _fragment_scale(origin:Vector3,at:Vector3)->float:
	var distance:=origin.distance_to(at)
	if distance>=17.0 or not g.land.trace(origin,at,0.02,false).is_empty(): return 0.0
	return 1.0-smoothstep(2.0,17.0,distance)

func _field_burst(s,point:Vector3):
	g.fx.explode(point,5.6,true)
	g.sound.at("flak",point)
	if s.team==2 and g.f.state=="air":
		var power:float=s.aa_scale*_fragment_scale(point,g.f.p)
		if power>0: damage_pilot(point,0.095*power)
	for plane in (g.planes if s.team==1 else g.allies):
		if plane.dead or plane.gone or (s.team==2 and plane.staged): continue
		var power:float=s.aa_scale*_fragment_scale(point,plane.pos)
		if power<=0: continue
		if s.team==1: plane.hit(point,"flak",false,g,power)
		else: plane.hit(point,"flak",g,power)

func advance(s,d:float) -> bool:
	var k:String = s.k
	var a:Vector3 = s.pos
	var field_fuse:bool=k=="flak" and s.has("aa_scale")
	if field_fuse: d=minf(d,s.life)
	s.life -= d
	if k in ["bomb","rocket","shell","raid","gun","torpedo"] and not s.wet: s.v.y -= GRAVITY*d
	s.pos += s.v*d
	var b:Vector3 = s.pos
	var dirt: Array=[]
	var round_data:Dictionary=s.get("ballistic",{})
	if g.land!=null:
		# Clip the segment before testing aircraft. A ridge stops rounds,
		# and a vehicle can only be hit through an actual breach in a wall.
		if not round_data.is_empty():
			dirt=g.land.trace(a,b,0.025,true,round_data.serial)
		else:
			dirt=g.land.trace(a,b,0.02 if k in ["gun","enemy","escort","aa"] else 0.13,
				k not in ["flak","aa","enemy","escort"])
		if not dirt.is_empty(): b=dirt[0]
	var halfway := (a+b)*0.5
	s.model.position = b
	var axis:Vector3=s.v.normalized()
	if not axis.is_zero_approx():
		s.model.basis=Basis.looking_at(axis,Vector3.UP if absf(axis.y)<0.999 else Vector3.RIGHT)
	if k in ["gun","escort","enemy","aa","rifle","tank"]:
		s.model.visible=true
		var distance:float=g.cam.position.distance_to(b)
		var width:=clampf(distance/460.0,0.28,1.8)
		var length:=1.0
		if s.get("field_mg",false) or k=="rifle" or round_data.has("vehicle"):
			width=clampf(distance/535.0,0.08,0.83)
			if round_data.get("caliber",0)>30:width*=1.6
			length=lerpf(0.36,0.54 if k=="rifle" else 0.43,smoothstep(55.0,260.0,distance))
		elif k=="gun":
			width=clampf(distance/350.0,0.46,1.9)*(0.44 if s.team==2 else 1.0)
			if s.team==2: length=0.66
		var trail_len:=8.4 if k=="gun" and s.team!=2 else 12.7
		s.travel+=a.distance_to(b)
		s.model.scale=Vector3(width,width,minf(length,maxf(0.001,s.travel/trail_len)))
	s.trail -= d
	if s.wet:
		s.travel += a.distance_to(b)
		if s.trail<=0:
			if s.get("marine",false):
				g.fx.fish_wake(b,s.v)
				s.trail=0.12
			else:
				g.fx.foam(b+Vector3.UP*0.68,1.55)
				s.trail=0.1
	elif k=="rocket" and s.trail<=0 and s.life>4.8:
		s.trail = 0.034
		g.fx.smoke(a,0.8,false,true)
	# Island time fuses run to the preset point even if the target moves.
	# A wall or hillside intercepting the round prevents an airburst.
	if field_fuse and dirt.is_empty() and b.y>WATER_Y:
		if s.life>0: return false
		_field_burst(s,b)
		return true
	if s.team!=2 and k in ["gun","escort","rocket"]:
		for plane in g.planes:
			if plane.dead or plane.gone or halfway.distance_squared_to(plane.pos)>650: continue
			var closest := Geometry3D.get_closest_point_to_segment(plane.pos,a,b)
			var pt:Vector3 = plane.model.basis.transposed()*(closest-plane.pos)
			var scale := 1.53 if plane.bomber else 1.0
			if (pt/Vector3(7.2,2.12,5.4)).length()<=scale or (k=="escort" and pt.length()<(5.6 if s.get("support",false) else 8.5)):
				var factor:=1.0
				if round_data.has("vehicle"):factor=clampf(round_data.caliber/20.0,0.27,3.0)
				plane.hit(closest,k,s.team==0,g,s.get("aa_scale",factor))
				if plane.dead and s.team==1 and s.wingman:
					g.wing.kills+=1
					g.ops.radio("友军  /  击落敌方"+plane.label)
				if s.team==0:
					g.ops.engaged=true
					hit_time = 0.24
					last_hit = plane.label+"  命中"
				g.fx.flash(closest,1.7)
				return true
	if s.team==2 and not field_fuse and k in ["enemy","flak","aa","gun"]:
		var nearest := Geometry3D.get_closest_point_to_segment(g.f.p,a,b)
		var dist:float = nearest.distance_to(g.f.p)
		if k=="flak" and s.life<=0 and dirt.is_empty():
			g.fx.explode(b,5.6,true)
			g.sound.at("flak",b)
			if b.distance_to(g.f.p)<26: damage_pilot(b,0.095)
			for ally in g.allies:
				if ally.dead or ally.gone or ally.staged: continue
				if b.distance_to(ally.pos)<26: ally.hit(b,k,g)
			return true
		var radius:=6.1 if k in ["enemy","gun"] else 7.1
		# Resolve a physical round against only the first aircraft it crosses.
		var hit=null
		var first:=INF
		if g.f.state=="air" and dist<radius:
			hit=g.f
			first=nearest.distance_squared_to(a)
		for ally in g.allies:
			if ally.dead or ally.gone or ally.staged or halfway.distance_squared_to(ally.pos)>650: continue
			var near:=Geometry3D.get_closest_point_to_segment(ally.pos,a,b)
			if near.distance_to(ally.pos)<radius and near.distance_squared_to(a)<first:
				hit=ally
				first=near.distance_squared_to(a)
				nearest=near
		if hit!=null:
			if k=="flak":
				g.fx.explode(nearest,5.6,true)
				g.sound.at("flak",nearest)
			var scale_aa:float=s.get("aa_scale",clampf(round_data.get("caliber",20.0)/20.0,0.27,3.0))
			if hit==g.f: damage_pilot(nearest,(0.14 if k in ["enemy","gun"] else 0.16)*scale_aa)
			else: hit.hit(nearest,k,g,scale_aa)
			return true
	if minf(a.y,b.y)<54 and (s.team==0 or k in ["raid","shell","bomb","torpedo"]):
		for ship in g.ships:
			if ship.friendly!=(s.team==2) or ship.sinking: continue
			var hit:Array = ship.segment(a,b,0.05 if k=="gun" else 0.42)
			if hit.is_empty(): continue
			if k=="torpedo" and (not s.wet or s.travel<170):
				if s.team==0: g.f.notify("鱼雷未完成解保  /  入水后需航行 170 m")
				g.fx.splash(b,3)
				return true
			var where:Vector3 = hit[1]
			var scale_hit:float=s.get("scale_hit",1.0)
			# The flagship's protection applies to artillery and ship-launched
			# torpedoes only. Aircraft ordnance keeps its usual striking power.
			if s.get("marine",false) and ship.kind=="carrier": scale_hit*=0.70
			if s.team==0 and ship==g.flagship: g.ops.attack_open=true
			var lost:Array = ship.damage(hit[0],where,k,scale_hit)
			var contact:Vector3 = ship.model.transform*where
			if k!="gun":
				ship.model.mark_hit(hit[0],where,k)
				g.wreckage.naval_hit(ship,where,hit[0],k,lost,g.fx)
				g.sound.at("boom",contact,1.0 if k!="rocket" else 0.72)
			else: g.fx.flash(contact,1.1)
			if s.get("marine",false):
				g.fleet.hits[int(s.team==1)]+=1
				if k=="torpedo": g.fleet.torpedo_hits[int(s.team==1)]+=1
			if ship==g.home:
				g.f.notify("母舰中弹  /  "+ship.CNAME[hit[0]],2.4)
				if k=="torpedo": g.ops.radio(g.carrier_name()+"  /  遭鱼雷命中，损管组堵漏中")
			elif s.get("marine",false):
				if k=="torpedo" or "magazine" in lost:
					g.ops.radio("舰队  /  "+ship.label+(" 弹药库殉爆" if "magazine" in lost else " 遭鱼雷命中"))
			elif ship.friendly:
				if k=="torpedo": g.ops.radio("舰队  /  "+ship.label+" 遭鱼雷命中")
			elif s.team==1:
				allied_hits+=1
				allied_ship_hits[ship]=int(allied_ship_hits.get(ship,0))+1
				if g.ops.contact: g.ops.radio("攻击队  /  命中"+ship.label+"的"+ship.CNAME[hit[0]])
			elif g.ops.contact:
				hit_time = 0.48 if k=="gun" else 2.4
				last_hit = ship.label+" · "+ship.CNAME[hit[0]]+" 中弹"
				if lost.size()>0:
					var sections:=PackedStringArray()
					for section in lost: sections.append(ship.CNAME[section])
					last_hit = ship.label+" · "+" / ".join(sections)+" 损毁"
					hit_time = 3.1
			return true
	if not dirt.is_empty():
		var note:String
		round_data.direction=axis
		round_data.distance=s.travel
		var ground_kind:String="rifle" if s.get("field_mg",false) else ("gun" if round_data.get("source")=="aa" else k)
		if s.get("designated",false):
			note=g.land.designated_hit(dirt,ground_kind,s.team,s.get("cas",false),round_data)
		else:
			note=g.land.hit(dirt,ground_kind,s.team,s.get("cas",false),round_data)
		if s.team==0 and not note.is_empty():
			last_hit=note
			hit_time=1.6 if round_data.has("vehicle") else (0.46 if k=="gun" else 2.4)
		return true
	if b.y<=WATER_Y and not s.wet:
		if k=="torpedo":
			s.wet = true
			s.pos.y = -0.57
			s.v.y = 0
			s.v = s.v.normalized()*26
			s.life = 55.0 if s.team==2 else 99.0
			g.fx.splash(b,2.5)
			g.sound.at("launch",b)
			return false
		if s.get("marine",false):
			g.fx.shell_splash(b,s.battery)
		else:
			g.fx.splash(b,0.62 if k in ["gun","aa","enemy","escort"] else 4.5)
		if k in ["shell","raid","bomb","rocket"]: g.sound.at("splash",b,0.55 if k=="rocket" else 1.0)
		return true
	return s.life<=0

func damage_pilot(point:Vector3, force:float):
	if g.f.state!="air": return
	var local:Vector3 = g.f.body.transposed()*(point-g.f.p)
	var part := "engine"
	if absf(local.x)>2: part = "left" if local.x<0 else "right"
	elif local.z>1.2: part = "tail"
	elif local.y< -0.6 and g.f.gear>0.5: part = "gear"
	elif local.z> -1: part = "fuel"
	if randf()<0.14: part = "guns"
	if g.f.hook>0.8 and local.z>2: part = "hook"
	g.f.hurt(part,force)
	g.sound.play("hit",0.65)
	g.f.notify("受损  /  "+DAMAGE[part],1.6)
