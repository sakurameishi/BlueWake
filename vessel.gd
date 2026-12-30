extends RefCounted

const NAMES = {"carrier":"航空母舰","battleship":"战列舰","cruiser":"重巡洋舰","destroyer":"驱逐舰"}
const SPEC = { # length, beam, armour, cruise speed, AA interval, deck
	"carrier":[254.0,34.0,1.0,6.0,2.4,16.0],
	"battleship":[236.0,33.0,1.44,6.0,1.7,8.5],
	"cruiser":[188.0,20.0,0.88,6.0,2.65,7.0],
	"destroyer":[120.0,12.0,0.53,7.0,3.4,5.0]}
const CNAME = {"bridge":"舰桥","deck":"甲板","guns":"主炮","aa":"防空炮","engine":"轮机","magazine":"弹药库","bow":"舰艏","stern":"舰艉"}
var kind:String
var friendly:bool
var pos:Vector3
var vel:Vector3
var course:Basis
var model
var length:float
var beam:float
var armour:float
var cruise:float
var height:float
var aa_clock:float
var gun_clock:float
var fire_clock := 0.0
var sink_clock := 0.0
var sinking := false
var gone := false
var parts := {"bridge":1.0,"aa":1.0,"guns":1.0,"deck":1.0,"bow":1.0,"stern":1.0,"engine":1.0,"magazine":1.0}
var boxes:Dictionary
var zones:Dictionary
var compartments := [0.0,0.0,0.0,0.0,0.0]
var leak := [0.0,0.0,0.0,0.0,0.0]
var flood := 0.0
var list := 0.0
var fire := 0.0
var flash := 0.0
var trim := 0.0
var sink_trim := 0.0
var roll_moment := 0.0
var breach_total := 0.0
var label:String
var target := Vector3.ZERO
var surface_id := -1
var tubes_cd := 0.0
var spreads := 0
var evasion := 0.0
var helm := 0.0
var speed_order := 1.0
var rudder_order := 0.0
var surface_slot := 0
var home_deck := false
var launch_clock := 66.0
var reserve := 3

func setup(mesh, type:String, allied:bool, xyz:Vector3, angle:float, swap_sides:=false):
	kind = type
	friendly = allied
	home_deck = allied and type=="carrier"
	pos = xyz
	model = mesh
	model.build(type,allied!=swap_sides)
	zones = model.zones()
	boxes = model.hit_boxes()
	label = ("母舰 · 朝凪" if swap_sides else "母舰 · 曙光") if home_deck else ("美军" if friendly!=swap_sides else "日军")+NAMES[kind]
	length = SPEC[kind][0]
	beam = SPEC[kind][1]
	armour = SPEC[kind][2] * (1.65 if home_deck else 1.0)
	cruise = 11.0 if home_deck else SPEC[kind][3]
	height = SPEC[kind][5]
	course = Basis(Vector3.UP,angle)
	vel = -course.z * cruise
	aa_clock = randf_range(1.5,4.5)
	gun_clock = randf_range(4,9)
	model.transform = Transform3D(course,pos)

func usable() -> bool:
	return not sinking and parts.deck > 0.07 and flood < 1.5

func local(v:Vector3) -> Vector3:
	return model.basis.transposed()*(v-pos)

func segment(a:Vector3,b:Vector3, width:float) -> Array:
	if sinking: return []
	var v := b-a
	var u := clampf((pos-a).dot(v)/maxf(v.length_squared(),0.0001),0,1)
	if (a+v*u).distance_squared_to(pos)>pow(length*0.55+width,2): return []
	var start := local(a)
	var end := local(b)
	var shortest := INF
	var name := ""
	var point := Vector3.ZERO
	for section in boxes:

		for box in boxes[section]:
			var hit = box.grow(width).intersects_segment(start,end)
			if hit!=null:
				var distance:float = start.distance_squared_to(hit)
				if distance<shortest:
					shortest = distance
					name = section
					point = hit
	# Continuous below-deck plating, tapered at the extremities.
	var plating := AABB(Vector3(-beam*0.39,-5,-length*0.435),Vector3(beam*0.78,5+height*0.88,length*0.87))
	var hull = plating.grow(width).intersects_segment(start,end)
	if hull != null and shortest == INF:
		name = compartment_name(hull.z)
		point = hull
	return [] if name == "" else [name,point]

func compartment_name(z:float) -> String:
	if z < -length*0.29: return "bow"
	if z > length*0.29: return "stern"
	if absf(z)>length*0.17: return "magazine"
	return "engine"

func break_part(k:String, value:float, lost:Array):
	if parts[k]<=0: return
	parts[k] = maxf(0,parts[k]-value)
	if parts[k]<=0: lost.append(k)

func damage(k:String, pt:Vector3, weapon:String, factor:=1.0) -> Array:
	var lost := []
	if sinking: return lost
	var zone := clampi(floori((pt.z/length+0.5)*5.0),0,4)
	var deep := compartment_name(pt.z)
	var mul := factor / armour
	if home_deck: mul *= 0.46
	if weapon=="gun":
		if k in ["guns","bridge","aa","deck"]: break_part(k,(0.065 if k!="deck" else 0.003)*mul,lost)
		return lost
	flash = 0.32
	var force:float = {"rocket":0.34,"bomb":1.29,"torpedo":1.82,"shell":0.52,"raid":0.68,"impact":1.08}[weapon]*mul
	var limit:float = 0.012 if weapon=="rocket" else (0.043 if weapon=="torpedo" else 0.034)
	var breach:float = {"rocket":0.14,"bomb":1.03,"torpedo":1.85,"shell":0.16,"raid":0.45,"impact":0.60}[weapon]*mul
	break_part(k,force,lost)
	if k != deep:
		break_part(deep,force*(0.20 if weapon=="rocket" else 0.68),lost)
	if weapon in ["torpedo","bomb","raid","shell","impact"]:
		if k != "deck": break_part("deck",force*0.45,lost)
		for section in ["bridge","aa","guns"]:
			if section==k: continue
			for box in boxes[section]:
				if box.grow(22 if weapon=="bomb" else 15).has_point(pt):
					break_part(section,force*0.65,lost)
					break
	if weapon in ["rocket","impact"] and pt.y>height*0.55: breach *= 0.2
	if "magazine" in lost:
		breach += 1.2
		fire += 0.65
		break_part("guns",1,lost)
		break_part("deck",0.57,lost)
	flash += 0.06
	fire = minf(1,fire+force*0.29)
	# Weight the side by the size of the breach. A later glancing hit
	# cannot reverse a list caused by a much larger underwater hole.
	roll_moment+=breach*clampf(pt.x/(beam*0.21),-1,1)
	breach_total+=breach
	var adjacent := clampi(zone+(-1 if zone>=2 else 1),0,4)
	for i in [zone,adjacent]:
		var tear:float = breach * (0.78 if i==zone else 0.44)
		leak[i] = minf(0.095,leak[i]+limit*tear)
		compartments[i] = minf(1.0,compartments[i] + tear*0.43)
	flood=0.0
	for water in compartments: flood+=water
	return lost

func _flooding(d:float):
	flood=0
	for i in 5:
		var ingress:float=leak[i]
		if sinking:
			var deck:Vector3=model.transform*Vector3(0,height,(i-2)*length*0.2)
			# Open compartments fill rapidly once the deck is awash.
			ingress+=0.25*smoothstep(0,4,-deck.y)
		compartments[i]=minf(1.0,compartments[i]+ingress*d)
		leak[i]=maxf(0,leak[i]-0.00046*d*maxf(0.28,parts.engine))
		flood+=compartments[i]

func _trim_moment()->float:
	# In local space -Z is the bow. Negative pitch lowers the bow.
	return ((compartments[4]-compartments[0])+0.5*(compartments[3]-compartments[1]))/maxf(1.0,flood)

func update(d:float, g):
	if gone: return
	flash = maxf(0,flash-d)
	aa_clock -= d
	gun_clock -= d
	fire_clock -= d
	var side:=roll_moment/maxf(0.001,breach_total)
	if sinking:
		sink_clock += d
		pos.y -= d*(0.32+sink_clock*0.22)
		vel *= maxf(0,1.0-d*0.27)
		list=clampf(list-side*d*0.045,-1.35,1.35)
		trim=move_toward(trim,sink_trim,d*0.029)
		_flooding(d)
		if sink_clock>25:
			gone = true
			model.visible = false
			return
	else:
		_flooding(d)
		var structural:float = (1-parts.bow)+(1-parts.stern)+(1-parts.engine)+(1-parts.magazine)+(1-parts.deck)*0.72
		if flood>=1.85 or (flood>=0.96 and structural>=2.2) or (flood>=1.32 and (parts.engine<=0 or parts.magazine<=0)):
			sinking = true
			sink_trim=clampf(_trim_moment()*0.86,-0.47,0.47)
			g.ship_down(self)
		# Keep the carrier on the western supply route for the full
		# island action, accelerating into wind for actual deck launches.
		if home_deck and g.land!=null:
			var launching:bool=g.f.state=="deck" and not g.f.runway
			var ordered:=1.0 if launching or pos.z> -1550 else 0.26
			speed_order=move_toward(speed_order,ordered,d*0.18)
		vel = -course.z * cruise * speed_order * (0.17+0.83*parts.engine) * (0.72+0.28*parts.stern) * (1-0.18*flood)
		if parts.engine<=0: vel = Vector3.ZERO
		if g.fleet!=null and not g.combat and not home_deck: vel = g.home.vel
		if not home_deck:
			pos.y = -flood*1.3
			# +Z roll lifts starboard. Flooding on +X must lower it.
			list = move_toward(list,-side*flood*0.089,d*0.025)
			trim = move_toward(trim,_trim_moment()*0.045,d*0.009)
		if home_deck and parts.deck>0.07 and parts.bridge>0 and fire<0.26:
			parts.deck=minf(1,parts.deck+0.0025*d)
		fire = maxf(fire-d*0.010,0)
		if g.combat: g.war.naval_fire(self,d)
	pos += vel*d
	model.transform = Transform3D(course*Basis(Vector3.BACK,list)*Basis(Vector3.RIGHT,trim),pos)
	if (fire>0.04 or sinking) and fire_clock<=0:
		fire_clock = 0.19 if fire>0.32 else 0.38
		# Retain the original damage tick's random sample for wash drift.
		var drift:=randf_range(-4,4)
		if sinking: g.fx.foundering(self,drift)
	if sinking and not g.wreckage.burning_on(self):
		fire=move_toward(fire,0,d*0.85)
	if g.frames%4==0 or flash>0.35: model.pose(g.t,parts,local(target))
