extends Node3D
# All rays and positions in this file are in simulation coordinates. A hit is
# [point] on soil, [point, unit] on a vehicle or [point, site, piece] on cover.
const Foot=preload("res://ground_contact.gd")
const Stations=preload("res://tank_guns.gd")
const Unit=preload("res://ground_unit.gd")
const POWER:={
	"gun":Vector2(1.4,0.17), "rocket":Vector2(10,1.0), "bomb":Vector2(24,2.8),
	"raid":Vector2(24,2.8), "impact":Vector2(19,2.35), "shell":Vector2(18,1.8),
	"fuel":Vector2(17,1.3), "tank":Vector2(7.6,0.78), "rifle":Vector2(0.52,0.11)
}
var g
var terrain
var forts
var models
var units: Array=[]
var field_guns:Array=[]
var _street_probes:=0
# Five interleaved groups leave the sixth 60 Hz frame for front upkeep.
# Five is coprime to both the three-tick distant and nine-tick sight clocks.
var _groups:=[[],[],[],[],[]]
var driver
var last_armor:Dictionary={}
var _replay_serial:=0
var _next_serial:=0
var center:=Vector3(4250,0,-5450)
var code:String
var east:=false
var rng:=RandomNumberGenerator.new()
var clock:=0.0
var broken:=0
var hits:=0
var pilot_hits:=0
var friendly_hits:=0
var knocked_out:=0
var scars:=0
var marks:=[]
# Counters indexed by combat team (1 friendly, 2 hostile). Ground gunfire
# cannot consume the random stream for the ground battle or credit the pilot.
var air_hits:=[0,0,0]
var air_kills:=[0,0,0]
var mg_rounds:=[0,0,0]
var mg_rng:=RandomNumberGenerator.new()
var ground_rounds:=[0,0,0]
var flak_rounds:=[0,0,0]
var _cells:Dictionary={}
var _claims:Dictionary={}
var _haze
func _plume(p:Vector3,burning:bool):
	if DisplayServer.get_name()=="headless":return
	if _haze==null:
		_haze=preload("res://ground_haze.gd").new()
		add_child(_haze)
		_haze.build(preload("res://effects.gd")._maps[0],g.low_spec)
	_haze.mark(p,clock,burning)
const SPAN:=148.0

func _key(p:Vector3)->Vector2i:
	return Vector2i(floori(p.x/SPAN),floori(p.z/SPAN))

func _index(u):
	var k:=_key(u.pos)
	# Preserve insertion order for first-hit queries. The other two lists
	# avoid rechecking the whole friendly formation for each sight scan.
	if not _cells.has(k):_cells[k]=[[],[],[]]
	var group:Array=_cells[k]
	group[0].append(u)
	group[1+int(u.us)].append(u)

var _incoming:Array=[]
func _arrivals():
	for i in range(_incoming.size()-1,-1,-1):
		var shell:Array=_incoming[i]
		if shell[0]>clock:continue
		_incoming.remove_at(i)
		var contact:Array=shell[1]
		if contact.size()==2:
			var victim=contact[1]
			if victim.dead or not is_instance_valid(victim.model):continue
			if contact[0].distance_squared_to(victim.pos)>(21.0 if victim.kind in ["tank","at"] else 4.0):
				if shell[2]=="rifle":continue
				contact=[contact[0]]
		hit(contact,shell[2],shell[3],false,shell[4])

func _index_units():
	if _haze!=null:_haze.step(clock)
	_arrivals()
	_cells.clear()
	_claims.clear()
	for u in units:
		if not u.dead:_index(u)

# A ground update can move a vehicle across a seam before the next rebuild.
# Expand the swept bounds for motion, keeping the exact oriented box test.
func _near(p:Vector3,r:float,group:=0)->Array:
	var a:=_key(p-Vector3(r+8,0,r+8))
	var b:=_key(p+Vector3(r+8,0,r+8))
	if a==b:return _cells[a][group] if _cells.has(a) else []
	if group==0 and (b.x-a.x+1)*(b.y-a.y+1)>90:return units
	var result:=[]
	for x in range(a.x,b.x+1):
		for z in range(a.y,b.y+1):
			var key:=Vector2i(x,z)
			if _cells.has(key):result.append_array(_cells[key][group])
	return result


func _exit_tree():
	for u in units: u.release()

func point(x:float,z:float)->Vector3:
	var p:=center+Vector3(x,0,z)
	p.y=maxf(0,terrain.height_at(p))
	return p

func spawn(kind:String,us:bool,p:Vector3,angle:float,mg:=false,vehicle:=""):
	var u:=Unit.new()
	if east and kind=="tank" and vehicle.is_empty():vehicle="t3485" if us else "pz4"
	if kind=="tank" and vehicle.is_empty():vehicle="sherman" if us else "chi_ha"
	u.setup(self,models,kind,us,us!=g.japanese,p,angle,_next_serial,mg,vehicle)
	_next_serial+=1
	u.pose(terrain,0.0)
	u.reload=rng.randf_range(0.3,1.55)
	u.lane=p.x-center.x
	units.append(u)
	_groups[u.serial%_groups.size()].append(u)
	_index(u)
	return u

func _outside(a:Vector3,b:Vector3)->bool:
	return minf(a.y,b.y)>330.0 or (not east and (minf(a.x,b.x)>center.x+3850 or maxf(a.x,b.x)<center.x-3850 or minf(a.z,b.z)>center.z+3850 or maxf(a.z,b.z)<center.z-5390))

func trace(a:Vector3,b:Vector3,pad:=0.0,with_units:=true,ignore_serial:=-1)->Array:
	if _outside(a,b): return []
	var result:Array=terrain.trace(a,b,pad)
	var end:Vector3=b if result.is_empty() else result[0]
	var cover:Array=forts.trace(a,end,pad)
	if not cover.is_empty():
		result=cover
		end=cover[0]
	if not with_units: return result
	var bounds:=AABB(a,Vector3.ZERO).expand(end).grow(pad+6.6)
	var best:=a.distance_squared_to(end)+0.01
	for u in _near((a+end)*0.5,maxf(absf(end.x-a.x),absf(end.z-a.z))*0.5+pad+7):
		if u.dead or u.serial==ignore_serial or not bounds.has_point(u.pos): continue
		var p=u.contact(a,end,pad)
		if p!=null and p.distance_squared_to(a)<best:
			result=[p,u]
			best=p.distance_squared_to(a)
	return result

func avoid(p:Vector3,heading:float,speed:float)->float:
	var path:=Vector3(sin(heading),0,-cos(heading))*speed
	var climb:=-1.0
	if _outside(p,p+path*5.0): return climb
	for t:float in [0.0,1.0,2.3,3.8,5.0]:
		var altitude:float=terrain.height_at(p+path*t)
		if altitude>0:
			climb=maxf(climb,atan2(altitude+52-p.y,maxf(42.0,(t-0.7)*speed)))
	return minf(climb,0.48)

func _destroy_fx(u):
	_plume(u.pos,true)
	g.fx.earth_hit(u.pos+Vector3.UP,4.2,code=="iwo")
	g.sound.at("boom",u.pos,0.7)

func _armour_hit(u,p:Vector3,kind:String,team:int,damage:float,direct:bool,shot:Dictionary)->Dictionary:
	var source:String=shot.get("source",kind)
	var ammo:String=shot.get("ammo_type","mg" if kind=="rifle" else "ap")
	var distance:float=shot.get("distance",0.0)
	var dir:Vector3=shot.get("direction",(u.aim_point()-p).normalized())
	if not direct or kind not in ["gun","rifle","tank"]:
		source="blast"
		ammo="he"
		distance=damage
		dir=(u.aim_point()-p).normalized()
	elif source=="tank":
		if east:source="pz4" if u.us else "t3485"
		else:source="chi_ha" if u.us else "sherman"
	var yaw:float=u.mount.rotation.y
	var result:Dictionary=u.impact(p,dir,distance,source,ammo,shot.get("caliber",0.0))
	if u==driver and g.armor!=null:
		g.armor.supply=0.0
		g.armor.hit_bearing=atan2(-dir.x,dir.z)
		g.armor._touch=0.55
	if team==0 and direct and shot.has("vehicle") and not u.friendly and result.has("entry"):
		_replay_serial+=1
		last_armor=result.duplicate()
		last_armor.merge({"serial":_replay_serial,"id":u.vehicle,"label":u.label,"yaw":yaw},true)
	return result

func hit(contact:Array,kind:String,team:int,cas:=false,shot:Dictionary={})->String:
	var p:Vector3=contact[0]
	var volcanic:=code=="iwo"
	if not POWER.has(kind):
		if kind=="torpedo":
			g.fx.earth_hit(p,2.8,volcanic,false)
			return "鱼雷触岸 · 失效"
		g.fx.earth_hit(p,0.55,volcanic,false)
		return ""
	var spec:Vector2=POWER[kind]
	# Direct kinetic rounds have no blast radius. The light automatic HE
	# shell cannot crater a runway like a full-size tank projectile.
	var vehicle:bool=shot.has("vehicle")
	var explosive:bool=vehicle and shot.ammo_type=="he"
	var caliber:float=shot.get("caliber",0.0)
	if vehicle:
		if explosive:
			var scale:=clampf(caliber/75.0,0.24,1.20)
			spec=Vector2(7.6*scale,0.78*scale)
		elif shot.ammo_type=="mg":
			spec=Vector2(0.45,0.12 if caliber<=8.0 else 0.22)
		else:
			spec=Vector2(0.64,clampf(caliber*0.011,0.25,1.0))
	var single:bool=not explosive and kind in ["rifle","gun"]
	var r:=spec.x
	var note:=""
	var strike_hit:=false
	var direct=contact[1] if contact.size()==2 else null
	var primary:Dictionary=contact[1] if contact.size()==3 else {}
	# Sample cover before the blast opens holes. Later shots can pass
	# through a breach, but a first hit cannot pass through an intact wall.
	var victims:Array=([direct] if direct!=null else []) if single else _near(p,r+8)
	if direct!=null and direct not in victims:victims=victims.duplicate()+[direct]
	for u in victims:
		if u.dead: continue
		var target:Vector3=u.aim_point()
		var distance:float=p.distance_to(target)
		if direct!=u and distance>r+2.0: continue
		var damage:=spec.y
		if u!=direct:
			if single:continue
			damage*=1.0-smoothstep(0.0,r+2.0,distance)
			if u.kind=="rifle":
				damage*=Foot.blast_scale(terrain,forts,p,u.pos,u.encounter.stance,false)
			elif not forts.trace(p.lerp(target,0.03),target).is_empty(): damage*=0.19
		if u.kind=="rifle":damage*=9.8
		if damage<=0.0:continue
		if u!=driver and u.kind in ["rifle","tank"]:
			var pressure:=minf(1.35,damage*2.0)
			if u.kind=="rifle" and not single and distance<r*.85:pressure=maxf(pressure,.9)
			u.encounter.incoming(clock,pressure)
		var armed:bool=u.mg_ready()
		var killed:=false
		var resolution:Dictionary={}
		if u.piece!=null:
			var mm:=caliber if caliber>0 else (20.0 if kind=="gun" else 7.62)
			var impact_note:String=u.piece.damage(u,p,damage,u==direct,single,mm)
			if u.turret<=0:killed=u.destroy(models)
			if team==0 and u==direct and not u.friendly:note=u.label+" · "+impact_note
		elif u.armor!=null:
			resolution=_armour_hit(u,p,kind,team,damage,u==direct,shot)
			killed=u.dead
			if not killed and u==direct:g.fx.flash(p,0.85)
			if u==driver and u==direct and resolution.get("hit_parts",[]).is_empty():
				g.sound.play("hit",0.52)
		else:
			killed=u.hurt(damage,p,models)
		if cas and team in [1,2] and u.friendly==(team==2):
			strike_hit=true
			if killed: air_kills[team]+=1
		if killed and u.kind!="rifle":_destroy_fx(u)
		if not u.friendly and team!=2:
			if not resolution.is_empty() and not resolution.penetrated and not killed and armed==u.mg_ready() and resolution.get("hit_parts",[]).is_empty():
				if u==direct:note=u.label+" · "+resolution.note
				continue
			if team==1: friendly_hits+=1
			if killed: knocked_out+=1
			if team==0:
				hits+=1
				pilot_hits+=1
			if u==direct and not resolution.is_empty():note=u.label+" · "+resolution.note
			elif note.is_empty():note=u.label+(" · 击毁" if killed else " · 命中")
			if armed and not killed and not u.mg_ready(): note="车顶机枪已摧毁"
	if strike_hit: air_hits[team]+=1
	if kind!="rifle" and (not vehicle or explosive or contact.size()==3):
		var destroyed:int=forts.blast(p,r,spec.y,contact if contact.size()==3 else [])
		broken+=destroyed
		if destroyed>=3 or kind in ["fuel","bomb","raid","impact"]:_plume(p,true)
		elif kind in ["tank","shell","rocket"] or (explosive and caliber>25):_plume(p,false)
		if not primary.is_empty():
			note=primary.label+(" · 坍塌" if primary.dead else (" · 破口" if destroyed>0 else " · 命中"))
		elif destroyed>0 and note.is_empty():
			note="摧毁 %d 处构件"%destroyed
		if destroyed>0 and team==0: hits+=1
	var small:bool=single or (explosive and caliber<=25)
	if not small and terrain.height_at(p)>0.0 and p.y-terrain.height_at(p)<r*0.68:
		var crater:Vector2={"gun":Vector2(3.0,0.8)*clampf(caliber/75.0,0.25,1.2),"fuel":Vector2(8,1.1),"rocket":Vector2(5,1.5),"tank":Vector2(3,0.8),"shell":Vector2(11,3.2)}.get(kind,Vector2(15,4))
		terrain.crater(p,crater.x,crater.y)
		scars+=1
		marks.append([p,crater.x])
		if marks.size()>200: marks.pop_front()
	if p.y<0.24 and terrain.height_at(p)<0.0: g.fx.splash(p,r*0.39)
	else: g.fx.earth_hit(p,clampf(r*0.58,0.39,12.8),volcanic,kind!="rifle")
	if not small: g.sound.at("boom",p,clampf(r/19.0,0.44,1.1))
	return note


# Reject a sight line early only when a point on it is inside the actual
# terrain. Uncertain or clear samples still need the full ray, including
# damaged walls and narrow ridges. Projectile traces always need first hit.
func _screened(a:Vector3,b:Vector3)->bool:
	var p:=a.lerp(b,0.5)
	if terrain.height_at(p)>p.y+0.02:return true
	p=a.lerp(b,0.25)
	if terrain.height_at(p)>p.y+0.02:return true
	p=a.lerp(b,0.75)
	if terrain.height_at(p)>p.y+0.02:return true
	return not terrain.trace(a,b).is_empty() or not forts.trace(a,b).is_empty()

# Scan on a staggered schedule. A target hidden by a ridge or intact facade
# may be acquired again after a wall is breached.
func _scan(u):
	var infantry:bool=u.kind=="rifle"
	var fixed:bool=u.kind=="at"
	var closest:=235.0 if infantry else 600.0
	var limit:=closest*closest
	var candidate=null
	var a:Vector3=u.pos+Vector3.UP*Foot.EYE[u.encounter.stance] if infantry else u.aim_point()
	var origin:Vector3=u.pos
	var nearby:=_near(a,closest,2-int(u.us))
	var ranked:=PackedVector2Array()
	var armor_threats:=PackedVector2Array()
	var nearest:=-1
	var best:=INF
	for i in nearby.size():
		var other=nearby[i]
		if other.dead:continue
		# Rank by foot position in a dense landing party. Only
		# the first visible candidate needs a full aim point and sight ray.
		if infantry and other.kind=="rifle":
			var sq:=origin.distance_squared_to(other.pos)
			if sq<=limit:
				ranked.append(Vector2(sq,i))
				if sq<best:
					best=sq
					nearest=i
			continue
		if a.distance_squared_to(other.pos)>limit+32.0:continue
		var b:Vector3=other.aim_point()
		var range_m:=a.distance_to(b)
		if range_m>closest: continue
		if infantry:
			# Perceiving an approaching tank and having the means to
			# engage it are separate decisions.
			if other.kind=="tank":armor_threats.append(Vector2(range_m,i))
			elif other.kind=="at":ranked.append(Vector2(range_m-15.0,i))
			continue
		# Allied tanks prioritise the gun that can kill them, then AA
		# threatening the pilot. Cover still prevents target acquisition.
		var score:=range_m
		if fixed:
			if not u.piece.valid_target(u,b) or range_m<14.0:continue
			if other.kind=="tank":score-=600.0
			elif other.kind=="at":score-=60.0
			elif range_m>210.0:continue
		elif u.kind=="tank":
			if u.spec.aa or u.vehicle=="tk94":
				# A machine gun crew covers infantry and open mounts instead of
				# expending every burst on the glacis of a heavy tank.
				if other.kind=="rifle":score-=100.0
				elif other.kind=="tank" and other.spec.plates.y>u.spec.pen:score+=380
				elif other.kind=="landing":continue
			elif other.kind=="tank" and other.turret>0: score-=360.0
			elif other.kind=="at" and other.turret>0:score-=300.0
			elif other.kind=="aa" and other.turret>0: score-=85.0
			elif other.kind=="landing" and other.cargo.is_empty(): continue
		ranked.append(Vector2(score,i))
	# Check cover in order of threat. Once the highest-ranked visible
	# target is found, the rest cannot change the outcome of this scan.
	if nearest>=0 and not _screened(a,nearby[nearest].aim_point()):
		candidate=nearby[nearest]
	else:
		ranked.sort()
		# City blocks can screen an entire enemy company. Keep the closest
		# threats and rotate the remaining sight tests through the formation.
		var budget:=mini(ranked.size(),10 if infantry else 16) if east else ranked.size()
		for j in budget:
			var k:=j
			if ranked.size()>budget and j>=5:
				k=5+posmod(j-5+(u.serial+floori(clock))*(budget-5),ranked.size()-5)
			var pair:=ranked[k]
			if int(pair.y)==nearest:continue
			var other=nearby[int(pair.y)]
			if _screened(a,other.aim_point()):continue
			candidate=other
			break
	u.target=candidate
	if candidate!=null:
		u.encounter.observe(clock,candidate.aim_point(),candidate.kind=="tank")
	armor_threats.sort()
	for pair in armor_threats:
		var b:Vector3=nearby[int(pair.y)].aim_point()
		if _screened(a,b):continue
		u.encounter.observe(clock,b,true)
		break

func _weapon(u,ammo_type:String)->Dictionary:
	if u.kind=="at":
		var id:="zis2" if u.us else "pak40"
		return {"vehicle":id,"source":id,"ammo_type":ammo_type,"serial":u.serial,
			"caliber":u.spec.caliber,"speed":u.spec.velocity,"secondary":false}
	var secondary:bool=ammo_type=="mg" and not u.vehicle in ["m16","tk94"]
	return {
		"vehicle":u.vehicle,"source":"rifle" if secondary else u.vehicle,
		"ammo_type":ammo_type,"serial":u.serial,
		"caliber":7.62 if secondary else u.spec.caliber,
		"speed":750.0 if secondary else u.spec.velocity,
		"secondary":secondary
	}

func _vehicle_shot(u,weapon:Dictionary,dir:Vector3,team:int,air:=false,remaining:=-1):
	var a:Vector3=weapon.get("muzzle",u.barrel())
	var caliber:float=weapon.caliber
	var speed:float=weapon.speed
	var quad:bool=u.vehicle=="m16"
	var frame:Basis=u.model.basis*u.mount.basis*u.gun.basis
	var life:=clampf(3150.0/speed,2.5,5.5)
	if weapon.has("ttl"):life=weapon.ttl
	var trunnion:Vector3=weapon.get("pivot",u.model.transform*(u.mount.transform*u.gun.position))
	for i in (4 if quad else 1):
		var offset:=Vector3.ZERO
		if quad:offset=frame*Vector3(0.463 if i%2 else -0.463,0.186 if i<2 else -0.186,0)
		var port:=a+offset
		# A wall enclosing the end of the tube prevents firing through it.
		var stop:=trace(trunnion,port,0.015,false)
		if not stop.is_empty():port=stop[0]-dir*0.025
		var shot:Dictionary=g.war.spawn("gun",port,(dir-offset/240.0).normalized()*speed,team,life)
		shot.ballistic=weapon.duplicate()
		shot.scale_hit=clampf(caliber/95.0,0.04,0.87)
		# Keep aircraft-hit intensity separate from kinetic penetration and
		# infantry lethality. AI retains a limited burst and dispersion budget.
		if air:shot.aa_scale=0.22 if caliber>15.0 else 0.055
		if weapon.secondary and g.fx.has_method("station_flash"):
			g.fx.station_flash(u.auxiliaries.stations[weapon.slot])
		else:g.fx.flash(port,clampf(caliber/23.0,0.42,3.5))
	if weapon.secondary:
		if team==0:u.mg_cooldown=weapon.gap
	else:
		u.recoil=1.0 if caliber>=35.0 else 0.19
		u.reload=u.spec.reload*u.piece.reload_factor() if u.piece!=null else u.armor.shot_delay(remaining)
	if caliber>=35:g.fx.smoke(a,1.3,false,true)
	var volume:=0.94 if team==0 else 0.54
	if weapon.secondary:volume*=0.76 if caliber>10 else 0.55
	g.sound.at("light" if caliber>=35 else "aa",a,volume)

# Station clocks run independently of the main gun, including with a
# broken breech. The physical barrel sets the ray even when using free look.
func fire_station(u,i:int,team:int)->bool:
	if u.dead or u.repairing or u.armor.dead or u.auxiliaries==null:return false
	if not u.auxiliaries.fire(i):return false
	var st:Dictionary=u.auxiliaries.stations[i]
	var weapon:={"vehicle":u.vehicle,"source":u.vehicle,"ammo_type":"mg",
		"serial":u.serial,"caliber":st.caliber,"speed":st.velocity,"gap":st.gap,
		"secondary":true,"slot":i,"mount":st.key,"muzzle":st.muzzle,"pivot":st.origin}
	var dir:Vector3=st.dir
	if team!=0:
		# Short controlled bursts. Keep auxiliary dispersion out of the
		# campaign RNG so adding a mount does not reroll the ground battle.
		var drift:=sin(clock*43+float(u.serial)*1.91+i)
		dir=(dir+Vector3(drift,cos(clock*19+i),-drift)*0.004).normalized()
		weapon.ttl=0.65
	_vehicle_shot(u,weapon,dir,team)
	ground_rounds[team]+=1
	return true

# The eastern roof gun is the actual secondary station. Air and ground
# targets draw from one belt and require the same surviving crew member.
func _roof_track(u):
	if not east or "roof" not in Stations.ROSTER[u.vehicle] or u.suppressed>0:return null
	var nearest:=390.0*390.0
	var choice=null
	for a in (g.planes if u.friendly else g.allies+[g.f]):
		if a==g.f:
			if a.state!="air":continue
		elif a.gone or a.dead or (not u.friendly and a.staged):continue
		var p:Vector3=a.p if a==g.f else a.pos
		var altitude:float=p.y-u.pos.y
		if altitude<10 or altitude>264:continue
		var sq:float=p.distance_squared_to(u.pos)
		if sq>=nearest:continue
		nearest=sq
		choice=a
	return choice

func _roof_burst(u,guns,i:int,aircraft):
	var s:Dictionary=guns.stations[i]
	var point:Vector3=aircraft.p if aircraft==g.f else aircraft.pos
	var time:float=s.origin.distance_to(point)/s.velocity
	var lead:Vector3=point+aircraft.vel*time+Vector3.UP*(4.905*time*(time+1.0/60.0))
	guns.aim(i,lead-s.origin)
	if not s.on or not s.ready or s.wait>0 or s.reload>0:return
	if fmod(clock+0.31*u.serial,2.65)>0.61:return
	if not trace(s.origin,lead,0.045,true,u.serial).is_empty():return
	for other in (g.allies+[g.f] if u.friendly else g.planes):
		if other==g.f:
			if other.state!="air":continue
		elif other.gone or other.dead or (u.friendly and other.staged):continue
		var friend:Vector3=other.p if other==g.f else other.pos
		if Geometry3D.get_closest_point_to_segment(friend,s.origin,lead).distance_squared_to(friend)<16*16:return
	var team:=1 if u.friendly else 2
	if fire_station(u,i,team):mg_rounds[team]+=1

func _support_guns(u,d:float):
	if not Stations.ROSTER.has(u.vehicle):return
	var enemy=u.target
	var valid:bool=enemy!=null and not enemy.dead and enemy.us!=u.us and enemy.kind in ["rifle","aa","at"]
	if valid and u.pos.distance_squared_to(enemy.pos)>280.0*280.0:valid=false
	var aircraft=_roof_track(u)
	if not valid and aircraft==null:return
	if u.auxiliaries==null:u.auxiliaries=Stations.new(u.vehicle)
	var guns=u.auxiliaries
	var point:Vector3=enemy.aim_point() if valid else u.aim_point()+u.gun_axis()
	if valid and enemy.kind=="at":point=enemy.piece.exposed(enemy)
	guns.step(d,u.armor,u.pos,u.model.basis,u.mount.rotation.y,u.gun.rotation.x,point-u.aim_point())
	var active:bool=u.suppressed<=0 and fmod(clock+u.serial*0.61,2.9)<0.56
	for i in guns.stations.size():
		var s:Dictionary=guns.stations[i]
		if s.key=="roof" and u.mg_mount!=null:continue
		if s.key=="roof" and aircraft!=null:
			_roof_burst(u,guns,i,aircraft)
			continue
		if not valid:continue
		var flight:float=s.origin.distance_to(point)/s.velocity
		var lead:Vector3=point+enemy.vel*flight+Vector3.UP*(4.905*flight*(flight+1.0/60.0))
		guns.aim(i,lead-s.origin)
		if not active or not s.on or not s.ready or s.wait>0 or s.reload>0:continue
		if s.dir.dot((lead-s.origin).normalized())<0.9998:continue
		var line:Array=trace(s.origin,s.muzzle+s.dir*(s.muzzle.distance_to(lead)+2.0),0.04,true,u.serial)
		if not line.is_empty() and (line.size()!=2 or line[1].us==u.us):continue
		fire_station(u,i,1 if u.friendly else 2)
	guns.pose(u.model,u.mg_mount!=null)

func fire_driver(ammo_type:String,remaining:=-1)->bool:
	var u=driver
	if u==null or u.dead or u.armor==null or u.armor.dead or u.repairing:return false
	if ammo_type not in ["he","ap","mg"]:return false
	if u.vehicle in ["m16","tk94"] and ammo_type!="mg":return false
	if u.vehicle=="ta_se" and ammo_type=="mg":return false
	var weapon:=_weapon(u,ammo_type)
	if weapon.secondary:
		if u.auxiliaries==null:u.auxiliaries=Stations.new(u.vehicle)
		u.auxiliaries.step(0.0,u.armor,u.pos,u.model.basis,u.mount.rotation.y,u.gun.rotation.x,u.gun_axis())
		return fire_station(u,0,0)
	if u.reload>0 or u.armor.parts.breech<=0:return false
	_vehicle_shot(u,weapon,u.gun_axis().normalized(),0,false,remaining)
	ground_rounds[0]+=1
	return true

func _fire(u,d:float)->bool:
	var v=u.target
	if v==null or v.dead or u.repairing:return false
	var fixed:bool=u.kind=="at"
	if fixed and (u.suppressed>0 or u.turret<=0):return false
	# A running rifleman faces his destination. Aiming during a dash
	# would turn him straight back into the fire he was trying to avoid.
	var moving:bool=u.encounter.phase!="march" and u.vel.length_squared()>0.01
	if u.kind=="rifle" and (moving or u.encounter.stance==Foot.DOWN):return false
	var p:Vector3=v.aim_point()
	if u.kind=="rifle" and v.kind=="at":p=v.piece.exposed(v)
	if not u.train(p,d) or u.reload>0:return true
	if moving and u.kind=="tank" and u.spec.caliber>=30:return true
	var a:Vector3=u.barrel()
	var r:=p.distance_to(a)
	var tank:bool=u.kind=="tank" or fixed
	if r<0.7 or r>(630 if tank else 251):return false
	var team:=1 if u.friendly else 2
	var speed:=530.0
	var ammo_type:="mg"
	var weapon:={"serial":u.serial,"source":"rifle","ammo_type":"mg"}
	if tank:
		if not u.vehicle in ["m16","tk94"]:ammo_type="ap" if v.kind=="tank" else "he"
		weapon=_weapon(u,ammo_type)
		speed=weapon.speed
	var error:float=(0.0041 if tank else 0.016)*r
	var lead:Vector3=p+v.vel*(r/speed)
	u.reload=0.29
	if fixed and (not u.piece.valid_target(u,lead) or not trace(u.aim_point(),a,0.03,true,u.serial).is_empty()):return true
	if ammo_type=="he":
		for ally in _near(lead,9):
			if ally.us!=u.us or ally.dead or ally==u:continue
			if ally.pos.distance_squared_to(lead)<64:return true
	var block:=trace(a,lead,0.03,true,u.serial)
	if not block.is_empty() and (block.size()!=2 or block[1].us==u.us):
		if block.size()==2:u.encounter.obstructed(clock)
		return true
	var dir:Vector3=lead-a+Vector3(rng.randf_range(-error,error),rng.randf_range(-error,error),rng.randf_range(-error,error))
	var distant:bool=a.distance_squared_to(g.cam.position)>1700*1700 and a.distance_squared_to(g.f.p)>1700*1700
	if distant:
		# Resolve distant fire with a delayed impact. The same source,
		# armour, range and impact angle rules apply as up close.
		var end:=a+dir.normalized()*(r+38.0)
		var strike:=trace(a,end,0.03,true,u.serial)
		if not strike.is_empty():
			weapon.direction=dir.normalized()
			weapon.distance=a.distance_to(strike[0])
			_incoming.append([clock+weapon.distance/speed,strike,"gun" if tank else "rifle",team,weapon])
		if tank:u.reload=u.spec.reload*u.piece.reload_factor() if fixed else u.armor.shot_delay()
	elif tank:
		var time:=r/speed
		dir.y+=4.905*time*(time+1.0/60.0)
		weapon.ttl=(r+48.0)/speed
		_vehicle_shot(u,weapon,dir.normalized(),team)
	else:
		var shot:Dictionary=g.war.spawn("rifle",a,dir.normalized()*speed,team,(r+38.0)/speed)
		shot.ballistic=weapon
		g.fx.flash(a,0.66)
		g.sound.at("aa",a,0.29)
	# Only count a close pass in an unobstructed firing lane. The target
	# learns it is under fire, never the unseen shooter's location.
	if v!=driver and v.kind in ["rifle","tank"] and (block.is_empty() or block[1]==v):
		var miss:=dir.normalized().cross(lead-a).length()
		if miss<4.5:v.encounter.incoming(clock,0.95 if tank else 0.42)
	ground_rounds[team]+=1
	if fixed:u.piece.fired+=1
	if tank:
		if u.spec.caliber<30:
			u.volley=(u.volley+1)%5
			if u.volley==0:u.reload+=rng.randf_range(1.1,1.9)
	elif u.mg_ready() and u.volley<3:
		u.volley+=1
		u.reload=0.105
	else:
		u.volley=0
		u.reload=rng.randf_range(1.15,2.65)
	return true

# Mobile anti-aircraft guns use the same ammunition against aircraft and
# ground forces. Terrain blocks acquisition as well as each live projectile.
func _mobile_aa(u,d:float)->bool:
	if u.repairing or u.turret<=0:return false
	var pool:Array=g.planes if u.friendly else g.allies+[g.f]
	var aim:=Vector3.ZERO
	var best:=890.0
	for plane in pool:
		if plane==g.f:
			if plane.state!="air":continue
		elif plane.dead or plane.gone or (not u.friendly and plane.staged):continue
		var p:Vector3=g.f.p if plane==g.f else plane.pos
		var distance:float=u.pos.distance_to(p)
		if p.y-u.pos.y<5 or distance>best:continue
		var t:float=distance/u.spec.velocity
		var next:Vector3=p+plane.vel*t+Vector3.UP*4.905*t*t
		if not trace(u.aim_point(),next,0.03,false).is_empty():continue
		aim=next
		best=distance
	if aim==Vector3.ZERO:return false
	if not u.train(aim,d) or u.reload>0:return true
	var a:Vector3=u.barrel()
	var spread:=clampf(best*0.028,5.0,27.0)
	var offset:=Vector3(mg_rng.randf_range(-1,1),mg_rng.randf_range(-1,1),mg_rng.randf_range(-1,1))*spread
	var dir:=aim+offset-a
	if dir.y<0 or not trace(a,aim+offset,0.03,true,u.serial).is_empty():return true
	var team:=1 if u.friendly else 2
	var weapon:=_weapon(u,"mg" if u.vehicle=="m16" else "he")
	weapon.ttl=(dir.length()+90.0)/weapon.speed
	_vehicle_shot(u,weapon,dir.normalized(),team,true)
	u.volley=(u.volley+1)%4
	if u.volley==0:u.reload+=mg_rng.randf_range(0.75,1.4)
	flak_rounds[team]+=1
	return true

# Rifle teams interrupt ground fire for a short burst. Tank pintles and
# main turrets have separate axes and reload clocks. Neither has a flak fuse.
func _close_air(u,d:float)->bool:
	if not u.mg_ready(): return false
	var infantry:bool=u.kind=="rifle"
	if infantry and u.encounter.stance==Foot.DOWN:return false
	var speed:=560.0 if infantry else 640.0
	var reach:=260.0 if infantry else 365.0
	u.mg_cooldown-=d
	u.mg_firing=false
	var aim:=Vector2.INF
	var lead:=Vector3.ZERO
	var pool:Array=g.planes if u.friendly else g.allies+[g.f]
	if u.mg_cooldown<=0.4 and u.suppressed<=0:
		for aircraft in pool:
			if aircraft==g.f:
				if aircraft.state!="air": continue
			elif aircraft.gone or aircraft.dead or (not u.friendly and aircraft.staged): continue
			var at:Vector3=g.f.p if aircraft==g.f else aircraft.pos
			var distance:float=u.pos.distance_to(at)
			if distance>reach or at.y-u.pos.y<10 or at.y-u.pos.y>218: continue
			var point:Vector3=at+aircraft.vel*(distance/speed)
			var angles:Vector2=u.mg_angles(point)
			if angles==Vector2.INF: continue
			aim=angles
			lead=point
			reach=distance
	if aim==Vector2.INF:
		u.mg_follow=false
		return not u.mg_turn(Vector2.ZERO,d)
	if not u.mg_turn(aim,d) or u.mg_cooldown>0: return true
	var origin:Vector3=u.mg_barrel()
	var miss:=mg_rng.randf_range(8.0,17.0)
	var goal:=lead+Vector3(mg_rng.randf_range(-miss,miss),mg_rng.randf_range(-miss,miss),mg_rng.randf_range(-miss,miss))
	var dir:Vector3=goal-origin
	if dir.y<0 or not trace(origin,lead,0.02,false).is_empty() or not trace(origin,goal,0.02,true,u.serial).is_empty():
		u.mg_cooldown=0.65
		u.mg_follow=false
		return true
	# Do not fire through a friendly aircraft crossing the sight line.
	var nearby:Array=g.allies+[g.f] if u.friendly else g.planes
	for other in nearby:
		if other==g.f:
			if other.state!="air": continue
		elif other.dead or other.gone or (u.friendly and other.staged): continue
		var pos:Vector3=other.p if other==g.f else other.pos
		if pos.distance_squared_to(lead)<22.0*22.0: return true
		if pos.distance_squared_to(Geometry3D.get_closest_point_to_segment(pos,origin,goal))<121: return true
	var team:=1 if u.friendly else 2
	var shot:Dictionary=g.war.spawn("escort" if u.friendly else "enemy",origin,dir.normalized()*speed,team,dir.length()/speed+0.09)
	shot.ballistic={"serial":u.serial,"source":"rifle","ammo_type":"mg"}
	shot.field_mg=true
	shot.aa_scale=0.10
	mg_rounds[team]+=1
	g.fx.flash(origin,0.62 if infantry else 0.84)
	g.sound.at("aa",origin,0.32 if infantry else 0.44)
	u.mg_firing=true
	u.mg_follow=not u.mg_follow
	u.mg_cooldown=0.1 if u.mg_follow else mg_rng.randf_range(1.70,2.75)
	return true

func _anti_air(u,d:float):
	var closest:=970.0
	var priority:=INF
	var track=null
	var pool:Array=g.planes if u.friendly else g.allies+[g.f]
	for plane in pool:
		if plane==g.f:
			if plane.state!="air": continue
		elif plane.gone or plane.dead or (not u.friendly and plane.staged): continue
		var at:Vector3=g.f.p if plane==g.f else plane.pos
		var distance:float=u.pos.distance_to(at)
		# Spread batteries across attackers instead of converging every
		# mount on the player. The extra streams retain their visible paths.
		var cost:float=distance+(_claims[plane].size()*260 if _claims.has(plane) else 0)
		if distance<970 and cost<priority and at.y>u.pos.y+2:
			priority=cost
			closest=distance
			track=plane
	if track==null:
		u.mg_follow=false
		return
	if not _claims.has(track):_claims[track]={}
	var mounts:Dictionary=_claims[track]
	if not mounts.has(u.serial):mounts[u.serial]=mounts.size()
	var guns:int=mounts[u.serial]
	var t:=closest/465.0
	var p:Vector3=(g.f.p if track==g.f else track.pos)+track.vel*t
	if not u.train(p,d) or u.reload>0: return
	var a:Vector3=u.barrel()
	if not terrain.trace(a,p).is_empty() or not forts.trace(a,p).is_empty():
		u.mg_follow=false
		return
	# The twin mount re-aims between rounds. Only the lead round of a
	# distant pair can carry a time fuse, fixed when the round leaves.
	var err:=mg_rng.randf_range(9,34)
	var dir:=p-a+Vector3(mg_rng.randf_range(-err,err),mg_rng.randf_range(-err,err),mg_rng.randf_range(-err,err))
	var timed:bool=not u.mg_follow and guns==0 and closest>550.0 and mg_rng.randf()<0.09
	var kind:="flak" if timed else ("escort" if u.friendly else "aa")
	var shot:Dictionary=g.war.spawn(kind,a,dir.normalized()*465,1 if u.friendly else 2,dir.length()/465 if timed else 2.5)
	# Divide the former battery damage budget over intersecting arcs.
	# The first mount retains its full effectiveness in an isolated pass.
	if not timed:shot.ballistic={"serial":u.serial,"source":"aa","ammo_type":"ap"}
	shot.aa_scale=0.28/(1.0+4.0*guns)
	flak_rounds[1 if u.friendly else 2]+=1
	g.fx.flash(a,1.36)
	g.sound.at("aa",a,0.82)
	u.mg_follow=not u.mg_follow
	u.reload=0.10 if u.mg_follow else mg_rng.randf_range(0.55,0.78)

func _traversable(u,p:Vector3)->bool:
	if p.y<0.26 or absf(p.y-u.pos.y)>1.35: return false
	if east:
		if terrain.blocked(p):return false
		if u.kind=="tank":
			var edge:Vector3=Vector3(cos(u.heading),0,sin(u.heading))*u.spec.size.x*0.45
			if terrain.blocked(p+edge) or terrain.blocked(p-edge):return false
	if driver!=null and u!=driver and not driver.dead:
		# Keep advancing squads and the next tank from marching through the
		# player's hull. Units already inside this margin may move out.
		var radius:float=(driver.spec.size.z*0.48)+(u.spec.size.z*0.46 if u.kind=="tank" else 0.28)
		var gap:=p.distance_squared_to(driver.pos)
		if gap<radius*radius and gap<u.pos.distance_squared_to(driver.pos):return false
	var clearance:=1.15 if u.kind=="tank" else 0.33
	if east and u.kind=="tank":clearance=u.spec.size.x*0.49
	if code=="berlin":
		var keep:=(clearance+1.44)*(clearance+1.44)
		for mount in field_guns:
			var gap:=p.distance_squared_to(mount.pos)
			if gap<keep and not mount.dead and gap<u.pos.distance_squared_to(mount.pos):return false
	var above:=Vector3.UP*(clearance+0.33)
	return forts.trace(u.pos+above,p+above,clearance).is_empty()

func _street_detour(u,goal:Vector3,angle:float):
	# Probe only when the direct step was blocked. Follow an opening long
	# enough to clear a corner; never use a waypoint to bypass the swept
	# collision test. A later blast can open the direct route again.
	if clock<u.detour_next or _street_probes>=4:return
	_street_probes+=1
	u.detour_next=clock+0.77+0.047*(u.serial%7)
	var tank:bool=u.kind=="tank"
	var pad:float=u.spec.size.x*0.49 if tank else 0.33
	var rise:=Vector3.UP*(pad+0.33)
	var reach:=9.0 if tank else 5.4
	var best:=INF
	for turn:float in [0.78,-0.78,1.52,-1.52,2.06,-2.06]:
		var yaw:float=angle+turn*u.route_side
		var p:Vector3=u.pos+Vector3(sin(yaw),0,-cos(yaw))*reach
		p.y=terrain.height_at(p)
		if not _traversable(u,p) or terrain.blocked(u.pos.lerp(p,0.5)) or forts.obstructed(p,pad):continue
		var cost:=p.distance_to(goal)+absf(turn)
		var next:=p.move_toward(goal,reach+4.0)
		if terrain.blocked(next) or not forts.trace(p+rise,next+rise,pad).is_empty():cost+=reach
		if cost>=best:continue
		best=cost
		u.detour=p
		u.detour_until=clock+3.3
	if best<INF:
		u.blocked=0.0
		u.detour_next=clock+1.45

func _move_unit(u,d:float,goal:Vector3,speed:float):
	u.vel=Vector3.ZERO
	var urban:=code=="berlin"
	if urban:
		speed*=forts.rubble_speed(u.pos)
		if u.detour_until>clock:
			if u.pos.distance_squared_to(u.detour)>1.4 and u.encounter.phase!="evade":goal=u.detour
			else:u.detour_until=-1.0
	var delta:Vector3=goal-u.pos
	delta.y=0.0
	if delta.length_squared()<1.0 or u.tracks<=0.0: return
	var facing:=atan2(delta.x,-delta.z)
	var turn:float=1.05 if u.kind=="tank" else 3.9
	# Back out with the hull facing the threat. Retain the same collision
	# checks and track animation (signed travel) as forward movement.
	var reverse:bool=u.kind=="tank" and u.encounter.phase=="evade" and cos(facing-u.heading)<0.0
	if reverse:facing+=PI
	u.heading=rotate_toward(u.heading,facing,turn*d)
	u.blocked=maxf(u.blocked-d,0.0)
	var amount:=speed*d*(-0.65 if reverse else 1.0)
	if u.blocked>0.0: u.heading=rotate_toward(u.heading,facing,-turn*d*0.72)
	if u.suppressed>0 and u.kind=="rifle": amount*=0.36
	for diff:float in [0.0,0.86,-0.86,1.52,-1.52]:
		var course:float=u.heading+u.route_side*diff
		var dir:=Vector3(sin(course),0,-cos(course))
		var p:Vector3=u.pos+dir*amount
		p.y=terrain.height_at(p)
		if not _traversable(u,p):
			if urban and diff==0 and not reverse and u.detour_until<=clock:
				_street_detour(u,goal,facing)
				if u.detour_until>clock:
					u.route_side=1.0 if wrapf(atan2(u.detour.x-u.pos.x,u.pos.z-u.detour.z)-u.heading,-PI,PI)>0 else -1.0
			continue
		u.vel=(p-u.pos)/d
		u.pos=p
		if diff!=0.0:
			u.heading=course
			u.blocked=0.0 if urban and u.detour_until>clock else 1.5
			if diff<0: u.route_side=-u.route_side
		return

func _remains(u,d:float):
	if u.burn_time<=0: return
	u.burn_time-=d
	u.smoke_time-=d
	if u.smoke_time<=0:
		u.smoke_time=0.26
		g.fx.smoke(u.pos+Vector3.UP*1.5,3.4,u.burn_time>9.0)
