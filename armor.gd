extends RefCounted
## One vehicle in hull coordinates. +Y up, -Z forward, original meters.
## Representative silhouettes and gameplay values. Each armor face is a
## single coarse plate. These are not physical firing tables.
const ROSTERS:=[["sherman","pershing","m16"],["chi_ha","ha_go","tk94","ta_se"]]
# Campaign-only. Network seat numbers still index the Pacific roster.
const EAST_ROSTERS:=[["t3485","is2","isu152"],["pz4","panther","stug3"]]
# Field guns have ballistics but no selectable chassis or network seat.
# Penetration, dispersion and sustained reload use the vehicle game scale.
const FIELD_GUNS:={
	"zis2":{"label":"ZiS-2 反坦克炮","caliber":57.0,"velocity":990.0,
		"pen":115.0,"reload":5.6,"arc":deg_to_rad(28.0),"size":Vector3(2.2,1.6,3.4)},
	"pak40":{"label":"PaK 40 反坦克炮","caliber":75.0,"velocity":790.0,
		"pen":128.0,"reload":6.8,"arc":deg_to_rad(32.5),"size":Vector3(2.3,1.6,3.6)}}
const TYPES:={
	"t3485":{
		"label":"T-34-85","class_label":"中型坦克","us":true,"aa":false,
		"size":Vector3(3.00,2.72,6.10),"turret_y":1.61,"crew":5,"speed":15.2,
		"caliber":85.0,"velocity":792.0,"reload":7.3,"ammo":56,"pen":126.0,
		"plates":Vector4(45,45,45,20),"slope":60.0,"mantlet":90.0,
		"tube":3.36,"arc":180.0
	},
	"is2":{
		"label":"IS-2 1944 型","class_label":"重型坦克","us":true,"aa":false,
		"size":Vector3(3.07,2.73,6.77),"turret_y":1.61,"crew":4,"speed":10.3,
		"caliber":122.0,"velocity":780.0,"reload":17.6,"ammo":28,"pen":196.0,
		"plates":Vector4(100,90,60,30),"slope":60.0,"mantlet":110.0,
		"tube":4.65,"arc":180.0
	},
	"isu152":{
		"label":"ISU-152","class_label":"重型自行火炮","us":true,"aa":false,
		"size":Vector3(3.25,2.48,6.77),"turret_y":1.40,"crew":5,"speed":10.0,
		"caliber":152.0,"velocity":600.0,"reload":22.4,"ammo":20,"pen":154.0,
		"plates":Vector4(90,75,60,30),"slope":30.0,"mantlet":100.0,
		"tube":3.57,"arc":5.0
	},
	"pz4":{
		"label":"四号 H 型","class_label":"中型坦克","us":false,"aa":false,
		"size":Vector3(2.88,2.68,5.92),"turret_y":1.60,"crew":5,"speed":10.6,
		"caliber":75.0,"velocity":750.0,"reload":5.8,"ammo":87,"pen":121.0,
		"plates":Vector4(80,30,20,12),"slope":10.0,"mantlet":50.0,
		"tube":3.02,"arc":180.0
	},
	"panther":{
		"label":"豹式 G 型","class_label":"中型坦克","us":false,"aa":false,
		"size":Vector3(3.27,2.99,6.87),"turret_y":1.79,"crew":5,"speed":12.8,
		"caliber":75.0,"velocity":935.0,"reload":6.7,"ammo":82,"pen":172.0,
		"plates":Vector4(80,50,40,17),"slope":55.0,"mantlet":100.0,
		"tube":4.40,"arc":180.0
	},
	"stug3":{
		"label":"三号突击炮 G 型","class_label":"突击炮","us":false,"aa":false,
		"size":Vector3(2.95,2.16,5.40),"turret_y":1.30,"crew":4,"speed":11.1,
		"caliber":75.0,"velocity":750.0,"reload":6.3,"ammo":54,"pen":121.0,
		"plates":Vector4(80,30,30,16),"slope":12.0,"mantlet":80.0,
		"tube":2.54,"arc":10.0
	},
	"sherman":{
		"label":"M4A3 谢尔曼","class_label":"中型坦克","us":true,"aa":false,
		"size":Vector3(2.62,2.74,5.84),"turret_y":1.68,"crew":5,"speed":11.3,
		"caliber":75.0,"velocity":619.0,"reload":6.0,"ammo":90,"pen":102.0,
		"plates":Vector4(63,38,38,19),"slope":46.0,"mantlet":89.0
	},
	"pershing":{
		"label":"M26 潘兴","class_label":"重型坦克","us":true,"aa":false,
		"size":Vector3(3.51,2.78,6.34),"turret_y":1.58,"crew":5,"speed":8.8,
		"caliber":90.0,"velocity":853.0,"reload":8.8,"ammo":70,"pen":165.0,
		"plates":Vector4(102,76,51,22),"slope":45.0,"mantlet":114.0
	},
	"m16":{
		"label":"M16 四联装","class_label":"半履带防空车","us":true,"aa":true,
		"size":Vector3(2.23,2.62,6.50),"turret_y":1.53,"crew":5,"speed":15.2,
		"caliber":12.7,"velocity":890.0,"reload":0.075,"ammo":3200,"pen":24.0,
		"plates":Vector4(13,6,6,0),"slope":12.0,"mantlet":8.0
	},
	"ha_go":{
		"label":"九五式 轻战车","class_label":"轻型坦克","us":false,"aa":false,
		"size":Vector3(2.07,2.18,4.38),"turret_y":1.36,"crew":3,"speed":11.9,
		"caliber":37.0,"velocity":675.0,"reload":4.1,"ammo":119,"pen":46.0,
		"plates":Vector4(12,12,10,6),"slope":18.0,"mantlet":12.0
	},
	"chi_ha":{
		"label":"九七式改 新炮塔","class_label":"中型坦克","us":false,"aa":false,
		"size":Vector3(2.34,2.38,5.52),"turret_y":1.48,"crew":5,"speed":10.5,
		"caliber":47.0,"velocity":810.0,"reload":4.6,"ammo":104,"pen":81.0,
		"plates":Vector4(25,20,20,8),"slope":21.0,"mantlet":33.0
	},
	"tk94":{
		"label":"九四式 豆战车","class_label":"超轻型战车","us":false,"aa":false,
		"size":Vector3(1.62,1.62,3.08),"turret_y":1.08,"crew":2,"speed":11.1,
		"caliber":6.5,"velocity":730.0,"reload":0.13,"ammo":1980,"pen":8.0,
		"plates":Vector4(12,8,8,4),"slope":20.0,"mantlet":12.0
	},
	"ta_se":{
		"label":"Ta-Se 试验防空车","class_label":"自行防空炮","us":false,"aa":true,
		"size":Vector3(2.13,2.40,4.78),"turret_y":1.40,"crew":3,"speed":12.5,
		"caliber":20.0,"velocity":830.0,"reload":0.21,"ammo":480,"pen":40.0,
		"plates":Vector4(16,12,10,0),"slope":18.0,"mantlet":10.0
	}
}

const NAMES:={
	"left":"左履带","right":"右履带","engine":"发动机","breech":"炮闩",
	"turret":"炮塔座圈","ammo":"弹药架","commander":"车长","gunner":"炮手",
	"driver":"驾驶员","loader":"装填手","assistant":"副装填手","radio":"车体机枪手"
}
const CREW_ROLES:=["driver","gunner","loader","commander","radio"]
const TRACK_HEIGHT:=0.52
const QUAD_CAPACITY:=4*200
const QUAD_CHANGE:=5.0
# Only campaign AI lacks an inventory. Its feed still runs out between bursts.
var _ai_belt:=QUAD_CAPACITY
const FACES:=["正面","侧面","后部","顶部"]
var id:String
var parts:={"left":1.0,"right":1.0,"engine":1.0,"turret":1.0,"breech":1.0,"ammo":1.0}
var crew:={}
var dead:=false
var fire:=0.0
var repair:=0.0
var _spec:Dictionary
var _size:Vector3
var _pivot:Vector3
var _hull:AABB
var _turret:AABB
var _tracks:Array[AABB]=[]
var _hull_modules:=[]
var _turret_modules:=[]

static func traverse(type:String)->float:
	return deg_to_rad(float(TYPES[type].arc)) if TYPES.has(type) and TYPES[type].has("arc") else PI

# The casemate's front trunnion is far ahead of the fixed crew compartment.
static func pivot(type:String)->Vector3:
	var spec:Dictionary=TYPES[type]
	var z:float={"m16":0.20,"tk94":0.23,"isu152":-0.327,"stug3":-0.30}.get(type,-0.08)
	return Vector3(0,spec.turret_y,spec.size.z*z)

# Server and client use the same ammo split and contact frame, including on slopes.
static func loadout(type:String)->Dictionary:
	var total:int=TYPES[type].ammo
	if type in ["m16","tk94"]:return {"mg":total}
	var result:={"ap":ceili(total*0.6),"he":floori(total*0.4)}
	if type!="ta_se":result.mg=900
	return result

static func slope(terrain,pos:Vector3,heading:float,size:Vector3)->Basis:
	var basis:=Basis(Vector3.UP,-heading)
	var fore:Vector3=-basis.z*(size.z*0.32)
	var side:Vector3=basis.x*(size.x*0.38)
	var tilt:=atan2(terrain.height_at(pos+fore)-terrain.height_at(pos-fore),size.z*0.64)
	var roll:=atan2(terrain.height_at(pos+side)-terrain.height_at(pos-side),size.x*0.76)
	return basis*Basis(Vector3.RIGHT,clampf(tilt,-0.5,0.5))*Basis(Vector3.BACK,clampf(roll,-0.4,0.4))

func _init(type:String):
	id=type
	_spec=TYPES[type]
	_size=_spec.size
	var w:=_size.x
	var l:=_size.z
	var y:float=_spec.turret_y
	var h:=_size.y-y
	_pivot=pivot(id)
	var z:=_pivot.z/l
	_hull=AABB(Vector3(-w*0.383,0.15*y,-l*0.49),Vector3(w*0.766,y*0.85,l*0.98))
	_turret=AABB(Vector3(-w*0.345,0,-0.18*l),Vector3(0.69*w,h,0.36*l))
	for x in [-0.5,0.34]:
		_tracks.append(AABB(Vector3(w*x,0,-l*0.465),Vector3(0.16*w,TRACK_HEIGHT*y,0.93*l)))
	for i in _spec.crew: crew[CREW_ROLES[i]]=1
	# The Ha-Go's commander loads and aims the gun. The third man sits
	# alongside the driver, not in the one-man turret.
	if id=="ha_go":
		crew.erase("loader")
		crew.radio=1
	elif id=="m16":
		crew.erase("radio")
		crew.assistant=1
	elif id=="isu152":
		crew.erase("radio")
		crew.assistant=1
	# Hull stations are fixed. The small TK and the half-track carry their
	# engine forward of the fighting compartment.
	var forward:=id in ["tk94","m16"]
	var engine_x:=-0.17 if id=="tk94" else 0.0
	var engine_z:=-0.30 if forward else 0.335
	var driver_z:=-0.085 if id=="m16" else -0.30
	var driver_x:=0.18 if (id=="tk94" or not _spec.us) and not _spec.has("arc") else -0.18
	if id=="is2":driver_x=0.0
	var engine_w:=0.33 if id=="tk94" else 0.62
	_station(_hull_modules,"engine",Vector3(engine_x*w,y*0.58,engine_z*l),Vector3(engine_w*w,y*0.61,l*0.26))
	_station(_hull_modules,"driver",Vector3(driver_x*w,y*0.67,driver_z*l),Vector3(0.21*w,0.55*y,0.16*l))
	if crew.has("radio") or id=="m16":
		_station(_hull_modules,"commander" if id=="m16" else "radio",Vector3(-driver_x*w,y*0.67,driver_z*l),Vector3(0.21*w,0.51*y,0.16*l))
	for sign_x in [-1.0,1.0]:
		_station(_hull_modules,"ammo",Vector3(sign_x*w*0.25,y*0.44,(0.19 if forward else 0.035)*l),Vector3(0.16*w,0.31*y,0.22*l))
	if traverse(id)<PI:
		# The housing and crew cannot follow the gun through its narrow arc.
		_turret=AABB(Vector3(-w*0.345,0,0),Vector3(w*0.69,h,-_pivot.z+l*0.183))
		_station(_hull_modules,"turret",_pivot+Vector3(0,h*0.44,0.07),Vector3(0.45*w,h*0.56,0.18))
		_station(_turret_modules,"breech",Vector3(0,0.44*h,0.58),Vector3(0.18*w,0.46*h,1.16))
		_station(_hull_modules,"gunner",Vector3(-0.17*w,y,-0.17*l),Vector3(0.16*w,1.09,0.14*l))
		_station(_hull_modules,"commander",Vector3(-0.17*w,y+0.18,0.02*l),Vector3(0.16*w,1.15,0.14*l))
		_station(_hull_modules,"loader",Vector3(0.16*w,y+0.07,-0.12*l),Vector3(0.16*w,1.08,0.17*l))
		if crew.has("assistant"):
			_station(_hull_modules,"assistant",Vector3(0.16*w,y+0.02,0.08*l),Vector3(0.16*w,1.04,0.14*l))
		return
	_station(_hull_modules,"turret",Vector3(0,y*0.97,z*l),Vector3(0.60*w,0.12*y,l*0.31))
	if id=="m16":
		# The gunner rotates between the four guns. Both ammunition
		# handlers are on the rear platform, outside the rotating mount.
		_station(_turret_modules,"gunner",Vector3(0,0.53,0.16),Vector3(0.45,0.95,0.49))
		for side in [-1.0,1.0]:
			_station(_turret_modules,"breech",Vector3(side*0.49,0.65,-0.10),Vector3(0.30,0.68,0.56))
			_station(_hull_modules,"loader" if side<0 else "assistant",Vector3(side*0.57,1.44,0.40),Vector3(0.44,0.92,0.49))
		return
	_station(_turret_modules,"breech",Vector3(0,0.46*h,-0.085*l),Vector3(0.18*w,0.36*h,l*0.18))
	_station(_turret_modules,"gunner",Vector3(-0.171*w,0.42*h,-0.045*l),Vector3(0.17*w,0.89*h,0.135*l))
	if crew.has("loader"):
		_station(_turret_modules,"loader",Vector3(0.18*w,0.36*h,0.005*l),Vector3(0.17*w,h,0.134*l))
	if crew.has("commander"):
		_station(_turret_modules,"commander",Vector3(-0.114*w,0.54*h,0.098*l),Vector3(0.18*w,0.85*h,l*0.112))

func _station(stations:Array,key:String,center:Vector3,extent:Vector3):
	stations.append([key,AABB(center-extent*0.5,extent)])

func layout(turret_yaw:=0.0)->Array:
	# Reproject the very same stations used by the shot rays. No mesh or
	# world-state references are retained during playback.
	var items:=[]
	var r:=Basis(Vector3.UP,turret_yaw)
	for i in 2:
		var key:="left" if i==0 else "right"
		items.append({"key":key,"label":NAMES[key],"center":_tracks[i].get_center(),
			"size":_tracks[i].size,"yaw":0.0})
	for rotating in [false,true]:
		for station in (_turret_modules if rotating else _hull_modules):
			var box:AABB=station[1]
			var key:String=station[0]
			items.append({"key":key,"label":"炮架" if key=="turret" and traverse(id)<PI else NAMES[key],
				"center":_pivot+r*box.get_center() if rotating else box.get_center(),
				"size":box.size,"yaw":turret_yaw if rotating else 0.0})
	return items

func alive_crew()->int:
	var count:=0
	for member in crew:count+=int(crew[member])
	return count

func speed_factor()->float:
	if dead or minf(parts.left,parts.right)<=0.0:return 0.0
	return parts.engine*(0.54 if crew.driver==0 else 1.0)*minf(parts.left,parts.right)

func _loaders()->float:
	var handling:=1.65 if crew.get("loader",1)==0 else 1.0
	if crew.get("assistant",1)==0:handling*=1.35
	return handling

func reload_factor()->float:
	# The M16's timer is the cycling interval of four belt-fed guns.
	# Neither ammunition handlers nor a replacement gunner cycle the bolts.
	if id=="m16":return 1.0
	return _loaders()*(1.45 if crew.gunner==0 else 1.0)

# A single inventory includes the rounds in the boxes. Every feed begins
# full, changes only on empty, and is replenished as a unit at the depot.
static func quad_loaded(total:int,changing:bool)->int:
	if total<=0 or changing:return 0
	return (total-1)%QUAD_CAPACITY+1

func shot_delay(remaining:=-1)->float:
	if id!="m16":return _spec.reload*reload_factor()
	if remaining<0:
		_ai_belt-=4
		if _ai_belt>0:return _spec.reload
		_ai_belt=QUAD_CAPACITY
	elif remaining==0 or remaining%QUAD_CAPACITY!=0:
		return _spec.reload
	return QUAD_CHANGE*_loaders()

const BASE_RADIUS:=30.0
const POST_RADIUS:=72.0
const DANGER_RADIUS:=110.0
const SERVICE_TIME:=7.0
const BASE_ID:=9

static func near_depot(p:Vector3,center:Vector3,r:float)->bool:
	return Vector2(p.x-center.x,p.z-center.z).length_squared()<=r*r

# A disconnected or captured post cannot rearm a vehicle. A threatened
# position remains on the map so the driver can choose another station.
static func depot_status(p:Vector3,base:Vector3,zones:Array,mask:int,unsafe:int)->int:
	if near_depot(p,base,BASE_RADIUS):return 2 if unsafe&(1<<BASE_ID) else 1
	for i in zones.size():
		if not near_depot(p,zones[i],POST_RADIUS):continue
		if (mask&(1<<i))==0:return 4
		return 2 if unsafe&(1<<i) else 1
	return 0

func depot_repair():
	if dead or fire>0:return
	for key in parts:parts[key]=1.0
	for key in crew:crew[key]=1
	repair=0.0

func step(d:float,repairing:=false)->bool:
	if dead:return false
	if fire>0.0:
		fire=maxf(0.0,fire-d)
		if fire<=0.0:
			dead=true
			repair=0.0
			return true
	if not repairing:
		repair=0.0
		return false
	var burning:=fire>0.0
	if not burning and not needs_repair():
		repair=0.0
		return false
	repair+=d/(3.0 if burning else 6.0)
	if repair>=0.99999:
		repair=0.0
		if burning:fire=0.0
		else:
			for key in parts:
				if key!="ammo":parts[key]=1.0
	return false

func needs_repair()->bool:
	if fire>0.0:return true
	for key in parts:
		if key!="ammo" and parts[key]<1.0:return true
	return false

func contact(a:Vector3,b:Vector3,pad:float,turret_yaw:=0.0)->Variant:
	var closest=_hull.grow(pad).intersects_segment(a,b)
	for track in _tracks:
		var hit=track.grow(pad).intersects_segment(a,b)
		if hit!=null and (closest==null or a.distance_squared_to(hit)<a.distance_squared_to(closest)):closest=hit
	if maxf(a.y,b.y)+pad<_pivot.y:return closest
	var r:=Basis.IDENTITY if traverse(id)<PI else Basis(Vector3.UP,turret_yaw)
	var inv:=r.transposed()
	var top=_turret.grow(pad).intersects_segment(inv*(a-_pivot),inv*(b-_pivot))
	if top!=null:
		var p:Vector3=_pivot+r*top
		if closest==null or a.distance_squared_to(p)<a.distance_squared_to(closest):return p
	return closest

func _damage(part:String,amount:float,result:Dictionary):
	if amount<=0:return
	if crew.has(part):
		if crew[part]==0 or amount<0.20:return
		crew[part]=0
	else:
		if parts[part]<=0:return
		parts[part]=maxf(0.0,parts[part]-amount)
		if part=="engine" and parts.engine<=0 and fire<=0:
			fire=12.0
			repair=0.0
	var label:String="炮架" if part=="turret" and traverse(id)<PI else NAMES[part]
	if label not in result.hit_parts:result.hit_parts.append(label)
	if parts.ammo<=0.0 or alive_crew()<2:dead=true

func _report(result:Dictionary)->Dictionary:
	var note:String=result.note
	if not result.hit_parts.is_empty():note+=" · "+"、".join(result.hit_parts)
	if parts.ammo<=0.0:note+=" · 弹药殉爆"
	elif dead:note+=" · 乘员不足，击毁"
	elif fire>0.0:note+=" · 起火"
	result.note=note
	result.killed=dead
	return result

func _blast(point:Vector3,power:float,result:Dictionary)->Dictionary:
	# Area damage has already been attenuated for cover and distance.
	# Weak blasts can only damage exposed running gear.
	var strength:=power/(0.72+float(_spec.plates.y)/132.0)
	result.face="冲击"
	result.note="爆震"
	var side:="left" if point.x<0 else "right"
	if strength>0.13:_damage(side,strength*1.6,result)
	if strength>0.45:_damage("turret" if point.y>_pivot.y else "engine",strength,result)
	if strength>0.8:
		_damage("breech",strength,result)
		_damage("gunner",strength,result)
	if strength>1.18:_damage("ammo",strength,result)
	return _report(result)

func _trace_modules(a:Vector3,b:Vector3,inv:Basis,power:float,hits:Dictionary):
	var ta:=inv*(a-_pivot)
	var tb:=inv*(b-_pivot)
	for station in _hull_modules:
		if station[1].intersects_segment(a,b)!=null:
			hits[station[0]]=maxf(hits.get(station[0],0.0),power)
	for station in _turret_modules:
		if station[1].intersects_segment(ta,tb)!=null:
			hits[station[0]]=maxf(hits.get(station[0],0.0),power)

func _face(point:Vector3,direction:Vector3,box:AABB)->int:
	# Closest entering face, including shots whose swept radius touched
	# a padded bound. The turret uses its own local frame.
	var best:=INF
	var face:=0
	for axis in 3:
		if absf(direction[axis])<0.0001:continue
		var gap:=absf(point[axis]-(box.position[axis] if direction[axis]>0 else box.end[axis]))
		if gap<best:
			best=gap
			if axis==0:face=1
			elif axis==1:face=3
			else:face=0 if direction.z>0.0 else 2
	return face

func strike(local_point:Vector3,local_dir:Vector3,range_m:float,source:String,ammo_type:String,turret_yaw:=0.0,round_mm:=0.0)->Dictionary:
	var hit_parts:Array[String]=[]
	var fragments:Array[Vector3]=[]
	var res:={"note":"未击穿","penetrated":false,"killed":false,
		"direction":local_dir.normalized(),"entry":local_point,"exit":local_point,"fragments":fragments,"hit_parts":hit_parts,
		"face":"","thickness":0.0,"penetration":0.0}
	if dead:
		res.note="残骸"
		return res
	if source=="blast":return _blast(local_point,range_m,res)
	var dir:=local_dir.normalized()
	if dir.is_zero_approx():return res
	# The broad collision sweep is padded by projectile radius. Preserve a
	# real plate contact when the centerline enters a few cm farther along.
	var exact=contact(local_point-dir*0.22,local_point+dir*0.32,0.0,turret_yaw)
	if exact!=null:
		local_point=exact
		res.entry=exact
		res.exit=exact
	var plate_point:=local_point
	var caliber:=7.7
	var pen:=8.0
	if ammo_type=="mg" and round_mm>0:
		caliber=round_mm
		pen=24.0 if round_mm>=12.0 else 8.0
	elif source in ["aa","gun"]:
		caliber=20.0
		pen=33.0 if source=="gun" else 30.0
	elif FIELD_GUNS.has(source) and ammo_type!="mg":
		caliber=FIELD_GUNS[source].caliber
		pen=FIELD_GUNS[source].pen
	elif TYPES.has(source) and (ammo_type!="mg" or source in ["tk94","m16"]):
		caliber=TYPES[source].caliber
		pen=TYPES[source].pen
	if ammo_type=="he" and caliber>=20.0:pen=caliber*0.32
	else:pen*=1.0/(1.0+maxf(0.0,range_m)/(3600.0 if caliber>30.0 else 1040.0))
	res.penetration=pen
	var power:=clampf(caliber/31.0,0.21,1.8)
	if absf(local_point.x)>=_size.x*0.31 and local_point.y<=_pivot.y*TRACK_HEIGHT+0.045:
		res.face="履带"
		res.thickness=10.0
		if pen<10.0:return res
		_damage("left" if local_point.x<0 else "right",power,res)
		var second=_hull.intersects_segment(local_point+dir*0.018,local_point+dir*9.0)
		if second==null or absf(dir.x)<0.18 or dir.x*local_point.x>=0:
			res.note="履带命中"
			return _report(res)
		plate_point=second
		pen-=10.0
		res.penetration=pen
		res.spall_origin=plate_point
	var high:=plate_point.y>_pivot.y+0.012
	var inv:=Basis(Vector3.UP,-turret_yaw)
	var shield:=Basis.IDENTITY if traverse(id)<PI else inv
	var ray:Vector3=shield*dir if high else dir
	var face:=_face(shield*(plate_point-_pivot),ray,_turret) if high else _face(plate_point,ray,_hull)
	var thickness:float=_spec.plates[face]
	if high and face==0:thickness=_spec.mantlet
	if high and _spec.aa and face==2:thickness=0.0
	var cosine:=absf(ray.z)
	if face==1:cosine=absf(ray.x)
	elif face==3:cosine=absf(ray.y)
	elif face==0 and not high:
		var slope:=deg_to_rad(_spec.slope)
		cosine=maxf(0.0,ray.z*cos(slope)-ray.y*sin(slope))
	res.thickness=thickness/maxf(cosine,0.08)
	res.face=(("战斗室" if traverse(id)<PI else "炮塔") if high else "车体")+FACES[face]
	if cosine<0.34 and caliber<thickness*3.0 and ammo_type!="he":
		res.note="跳弹"
		return _report(res)
	if pen<res.thickness:
		if ammo_type=="he" and caliber>=37.0 and high:_damage("turret",0.25,res)
		return _report(res)
	res.penetrated=true
	res.note="击穿"
	var remaining:=clampf((pen-res.thickness)/maxf(pen,1.0),0.0,1.0)
	var length:=minf(_size.z,0.55+caliber*0.024+remaining*2.5)
	var end:=plate_point+dir*length
	# Reverse trace from outside the hull truncates the replay at exit.
	var back=contact(plate_point+dir*12.0,plate_point,0.0,turret_yaw)
	if back!=null and plate_point.distance_to(back)<length:end=back
	res.exit=end
	var hits:={}
	_trace_modules(plate_point,end,inv,power,hits)
	# Deterministic fragment fan. Effects and other vehicles' random streams
	# cannot change which stations were in the cone.
	if caliber>=20.0 and thickness>0.0:
		var axis:=dir.cross(Vector3.UP if absf(dir.y)<0.95 else Vector3.RIGHT).normalized()
		var across:=axis.cross(dir)
		var count:=7 if caliber>40.0 else 4
		var reach:=minf(length,0.50+caliber*0.017)
		for i in count:
			var angle:=TAU*float(i)/float(count)
			var off:=axis*cos(angle)+across*sin(angle)
			var fragment:=plate_point+(dir+off*(0.65 if ammo_type=="he" else 0.42)).normalized()*reach
			fragments.append(fragment)
			_trace_modules(plate_point,fragment,inv,power*0.28,hits)
	# Adjacent fan rays sample the same cloud. A station touched by three
	# such rays should not take the full fragment damage three times.
	for key in hits:_damage(key,hits[key],res)
	return _report(res)
