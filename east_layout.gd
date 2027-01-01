extends RefCounted
## Local metres east/south, with separate references in the two sectors.
## See docs/east-maps.md for the survey, OSM and terrain data credits.
const Relief = preload("res://east_relief.gd")
const BERLIN:=Rect2(-900,-1100,1260,1590)
const SEELOW:=Rect2(-1350,-1450,3950,2900)
const BRIDGE:=Vector2(-498,-363.5)
const BRIDGE_AXIS:=Vector2(0.7336,0.6796)
# The Lehrter goods basin joined the Spree on the north bank. Positions
# are stored as pairs, so the drawn quay also defines the collision edge.
const HARBOUR:=[
	[Vector2(-288,-520),Vector2(-248,-521)],
	[Vector2(-295,-560),Vector2(-237,-567)],
	[Vector2(-344,-754),Vector2(-200,-754)],
	[Vector2(-343,-806),Vector2(-188,-827)],
	[Vector2(-311,-878),Vector2(-187,-878)],
	[Vector2(-286,-878),Vector2(-243,-878)],
	[Vector2(-275,-1030),Vector2(-229,-1025)],
	[Vector2(-313,-1190),Vector2(-257,-1190)]]
const SPREE:=[
	Vector2(-975,-35),Vector2(-912,-76),Vector2(-748,-143),Vector2(-670,-181),
	Vector2(-624,-209),Vector2(-580,-245),Vector2(-543,-291),Vector2(-498,-366),
	Vector2(-459,-419),Vector2(-421,-450),Vector2(-383,-469),Vector2(-331,-488),
	Vector2(-264,-495),Vector2(-203,-485),Vector2(-142,-461),Vector2(-79,-420),
	Vector2(-37,-383),Vector2(-4,-336),Vector2(14,-284),Vector2(26,-204),
	Vector2(45,-156),Vector2(83,-119),Vector2(121,-95),Vector2(166,-76),
	Vector2(230,-65),Vector2(281,-66),Vector2(415,-98)]
const RAIL:=[Vector2(-155,-1570),Vector2(-125,-1002),Vector2(-95,-385),Vector2(-85,-207),
	Vector2(-74,-104),Vector2(-57,-7),Vector2(-25,93),Vector2(171,549),Vector2(331,919),
	Vector2(423,1073),Vector2(472,1136),Vector2(597,1262),Vector2(880,1550)]
const HIGHWAY:=[Vector2(-1440,246),Vector2(-990,124),Vector2(-921,107),Vector2(-847,114),
	Vector2(-751,98),Vector2(-583,16),Vector2(-459,-24),Vector2(-274,-88),Vector2(-212,-99),
	Vector2(-74,-108),Vector2(11,-116),Vector2(314,-137),Vector2(453,-152),
	Vector2(994,-277),Vector2(1568,-409),Vector2(2210,-557),Vector2(2750,-682)]
# Narrow drainage cuts along boundaries of the fields. Gaps remain at lanes.
const DRAINS:=[
	[Vector2(963,-1500),Vector2(1142,-675)], [Vector2(1155,-620),Vector2(1212,-360)],
	[Vector2(1228,-297),Vector2(1320,128)],[Vector2(1334,190),Vector2(1430,622)],
	[Vector2(1445,685),Vector2(1620,1480)],[Vector2(584,-821),Vector2(638,-582)],[Vector2(650,-514),Vector2(711,-243)],
	[Vector2(726,-180),Vector2(814,224)],[Vector2(828,282),Vector2(900,600)],
	[Vector2(918,680),Vector2(1100,1490)]]
# The waterlogged north-south excavation in the Königsplatz, with rubble
# crossings kept clear of the assigned approaches.
const CUTS:=[
	[Vector2(-200,-125),Vector2(-194,-63)],[Vector2(-190,-21),Vector2(-186,35)],
	[Vector2(-180,75),Vector2(-176,128)]]
# centre, local x/z extents, yaw, effective building height. Keep the same
# order as in east_scenery. One visual component can have several volumes.
const CITY:=[
	[Vector2(0,0),Vector2(97,137),0.058,28.0], # Reichstag
	[Vector2(-54,3),Vector2(18,52),0.058,24.0],
	[Vector2(-388,-9),Vector2(94,108),0.058,17.0], # Kroll
	[Vector2(-426,-198),Vector2(120,74),-0.747,19.0], # former General Staff
	[Vector2(-483,-744),Vector2(105,208),-0.069,18.0], # Lehrter hall
	[Vector2(-483,-640),Vector2(142,27),-0.069,24.0],
	[Vector2(111,242),Vector2(12,65),0.06,21.0], # Brandenburg Gate
	[Vector2(-296,-261),Vector2(46,38),0.05,17.0]] # old Swiss legation
const COUNTRY:=[
	[Vector2(-1037,199),Vector2(38,17),0.17,18.0],
	[Vector2(-117,-366),Vector2(13,43),0.058,10.0]]
static var _river:=PackedVector2Array()

static func bounds(code:String)->Rect2:
	return BERLIN if code=="berlin" else SEELOW

static func names(code:String)->Array:
	if code=="berlin":
		return ["莱尔特车站","毛奇桥北","毛奇桥南","内政部","使馆区","克罗尔歌剧院","国王广场","国会大厦","勃兰登堡门"]
	return ["奥得低地","屈斯特林公路","田间排水渠","一号公路东段","泽洛车站","铁路切口","北侧高坡","泽洛高地","泽洛镇"]

static func posts(code:String)->Array[Vector2]:
	if code=="berlin":
		return [Vector2(-493,-577),Vector2(-577,-437),Vector2(-418,-289),
			Vector2(-333,-184),Vector2(-333,-291),Vector2(-307,-58),
			Vector2(-237,-38),Vector2(-88,6),Vector2(48,246)]
	return [Vector2(2210,-557),Vector2(1568,-409),Vector2(1084,-643),
		Vector2(650,-197),Vector2(-43,-365),Vector2(-74,-108),Vector2(-426,-524),
		Vector2(-285,-83),Vector2(-921,107)]

static func spawn(code:String,side:int)->Vector2:
	return posts(code)[0 if side==0 else 8]

static func routes(code:String)->Array:
	if code=="berlin":
		return [[0,1,Vector2(-539,-557),Vector2(-571,-515),Vector2(-593,-479)],
			[1,2,Vector2(-532,-395),Vector2(-464,-332)],
			[2,3,Vector2(-382,-255),Vector2(-347,-221)],
			[2,4,Vector2(-388,-318),Vector2(-352,-320)], [3,4,Vector2(-346,-238),Vector2(-344,-271)],
			[3,6,Vector2(-288,-180),Vector2(-252,-149),Vector2(-243,-98)],
			[4,5,Vector2(-355,-261),Vector2(-354,-224),Vector2(-330,-170),Vector2(-308,-121)],
			[4,6,Vector2(-330,-323),Vector2(-241,-332),Vector2(-236,-268),
				Vector2(-232,-181),Vector2(-222,-143),Vector2(-224,-89)],
			[5,6,Vector2(-267,-43)],
			[5,8,Vector2(-294,43),Vector2(-283,111),Vector2(-223,129),Vector2(-213,257)],
			[6,7,Vector2(-191,-42),Vector2(-133,-28)],
			[6,8,Vector2(-229,58),Vector2(-137,55),Vector2(-89,125),Vector2(-69,225)],
			[7,8,Vector2(-81,91),Vector2(39,107)]]
	return [[0,1],[0,2,Vector2(1976,-871),Vector2(1437,-738),Vector2(1151,-650)],
		[1,2,Vector2(1405,-698),Vector2(1151,-650)],
		[1,3,Vector2(994,-277)],[2,3,Vector2(908,-444),Vector2(739,-229)],
		[2,4,Vector2(671,-559),Vector2(343,-426),Vector2(137,-358)],
		[3,4,Vector2(453,-152),Vector2(233,-231),Vector2(94,-307)],
		[3,5,Vector2(453,-152),Vector2(314,-137),Vector2(11,-116)],
		[4,5,Vector2(-43,-207)],
		[4,6,Vector2(-60,-492),Vector2(-137,-534),Vector2(-274,-497)],
		[5,7,Vector2(-212,-99)],[6,7,Vector2(-349,-378),Vector2(-310,-234)],
		[6,8,Vector2(-698,-464),Vector2(-847,-255),Vector2(-905,-90)],
		[7,8,Vector2(-459,-24),Vector2(-583,16),Vector2(-751,98),Vector2(-847,114)]]

static func lines(code:String)->Array:
	var p:=posts(code)
	var result:=[]
	for edge in routes(code):
		var line:=PackedVector2Array([p[edge[0]]])
		for i in range(2,edge.size()):line.append(edge[i])
		line.append(p[edge[1]])
		result.append(line)
	return result

static func roads(code:String)->Array:
	var a:=[]
	if code=="berlin":
		for points in [
			[Vector2(-942,-492),Vector2(-592,-474),Vector2(-538,-553),Vector2(-313,-564)],
			[Vector2(-872,-710),Vector2(-685,-682),Vector2(-595,-676),Vector2(-566,-556),Vector2(-544,-525),Vector2(-500,-470)],
			[Vector2(-706,-977),Vector2(-693,-776),Vector2(-681,-563),Vector2(-676,-489)],
			[Vector2(-946,-788),Vector2(-697,-763),Vector2(-563,-729),Vector2(-537,-623),Vector2(-498,-583)],
			[Vector2(-552,-590),Vector2(-412,-595),Vector2(-382,-650),Vector2(-407,-793)],
			[Vector2(-575,-494),Vector2(-495,-463),Vector2(-438,-484),Vector2(-354,-529)],
			[Vector2(-700,-280),Vector2(-617,-332),Vector2(-546,-444),Vector2(-493,-479)],
			[Vector2(-592,-474),Vector2(-577,-437),Vector2(-418,-289),Vector2(-295,-152),Vector2(-241,-128)],
			[Vector2(-418,-289),Vector2(-388,-318),Vector2(-280,-329),Vector2(-99,-333)],
			[Vector2(-346,-240),Vector2(-346,-346),Vector2(-328,-410)],
			[Vector2(-247,-396),Vector2(-241,-332),Vector2(-233,-181),Vector2(-229,-105)],
			[Vector2(-303,-222),Vector2(-241,-228),Vector2(-108,-241),Vector2(-88,-184)],
			[Vector2(-192,-176),Vector2(-170,-123),Vector2(-83,-128)],
			[Vector2(-447,-240),Vector2(-476,-173),Vector2(-552,-109),Vector2(-597,-53)],
			[Vector2(-333,-184),Vector2(-125,-196),Vector2(-44,-186)],
			[Vector2(-674,-69),Vector2(-483,-86),Vector2(-306,-95),Vector2(-124,-105),Vector2(63,-118)],
			[Vector2(-475,-84),Vector2(-457,125),Vector2(-444,275)],
			[Vector2(-309,-116),Vector2(-287,144),Vector2(-265,262)],
			[Vector2(-245,-134),Vector2(-221,162),Vector2(-212,258),Vector2(-191,528)],
			[Vector2(-82,-187),Vector2(-66,100),Vector2(-58,251)],
			[Vector2(65,-83),Vector2(76,122),Vector2(79,235)],
			[Vector2(-465,127),Vector2(-278,115),Vector2(-81,97),Vector2(85,85),Vector2(372,68)],
			[Vector2(-980,310),Vector2(-259,264),Vector2(110,242),Vector2(411,221)],
			[Vector2(80,488),Vector2(72,250),Vector2(69,117)],
			[Vector2(274,490),Vector2(263,387),Vector2(239,223),Vector2(228,61),Vector2(220,-16)],
			[Vector2(115,389),Vector2(255,373),Vector2(405,360)],
			[Vector2(287,-1101),Vector2(316,-753),Vector2(332,-402),Vector2(351,-133)],
			[Vector2(24,-1031),Vector2(72,-683),Vector2(80,-519),Vector2(105,-221),Vector2(133,-162)],
			[Vector2(-171,-612),Vector2(72,-655),Vector2(310,-685)],
			[Vector2(-65,-444),Vector2(111,-464),Vector2(332,-492)],
			[Vector2(-111,-788),Vector2(62,-808),Vector2(319,-846)],
			[Vector2(108,-260),Vector2(309,-291)],
			[Vector2(-399,130),Vector2(-487,238),Vector2(-636,334),Vector2(-904,417)],
			[Vector2(-229,261),Vector2(-134,393),Vector2(-82,521)]]:
			a.append(PackedVector2Array(points))
	else:
		a.append(PackedVector2Array(HIGHWAY))
		for points in [
			[Vector2(-803,-1477),Vector2(-740,-829),Vector2(-847,-255),Vector2(-921,107),Vector2(-801,397),Vector2(-294,1490)],
			[Vector2(-583,16),Vector2(-635,298),Vector2(-454,652)],
			[Vector2(-1320,34),Vector2(-1141,71),Vector2(-1083,147),Vector2(-1051,360),Vector2(-949,683)],
			[Vector2(-1260,306),Vector2(-1044,260),Vector2(-824,298),Vector2(-635,298)],
			[Vector2(-124,-93),Vector2(-177,-301),Vector2(-158,-466),Vector2(-229,-1180)],
			[Vector2(233,-231),Vector2(134,-180),Vector2(94,-307),Vector2(-43,-365)],
			[Vector2(422,-145),Vector2(569,219),Vector2(726,850),Vector2(986,1468)],
			[Vector2(2,-115),Vector2(39,122),Vector2(311,696),Vector2(757,1357)],
			[Vector2(2391,-888),Vector2(1151,-650),Vector2(671,-559),Vector2(343,-426),Vector2(137,-358)]]:
			a.append(PackedVector2Array(points))
	return a

static func solids(code:String)->Array:
	return CITY if code=="berlin" else COUNTRY

static func bank(side:float)->PackedVector2Array:
	var a:=PackedVector2Array()
	for i in SPREE.size():
		var d:Vector2=SPREE[mini(i+1,SPREE.size()-1)]-SPREE[maxi(i-1,0)]
		a.append(SPREE[i]+d.orthogonal().normalized()*side*(31.0 if i<11 else 28.0))
	return a

static func river(code:String)->PackedVector2Array:
	if code!="berlin":return PackedVector2Array()
	if _river.is_empty():
		var near_bank:=bank(1)
		_river=near_bank.slice(0,12)
		for pair in HARBOUR:_river.append(pair[0])
		for j in range(HARBOUR.size()-1,-1,-1):_river.append(HARBOUR[j][1])
		_river.append_array(near_bank.slice(13))
		var back:=bank(-1)
		back.reverse()
		_river.append_array(back)
	return _river

static func at_sites(code:String)->Array:
	# Positions and reference points for the gun sectors, in local metres.
	if code!="berlin":return []
	return [[true,Vector2(-598,-437),Vector2(-433,-298)],
		[true,Vector2(-548,-431),Vector2(-392,-303)],
		[true,Vector2(-399,-514),Vector2(-346,-259)],
		[false,Vector2(-421,-276),Vector2(-576,-439)],
		[false,Vector2(-310,-142),Vector2(-349,-243)],
		[false,Vector2(-99,-68),Vector2(-265,-38)]]

static func physical_barrier(code:String,p:Vector2)->bool:
	if not bounds(code).has_point(p):return true
	if code=="berlin":
		if p.y<0 and Geometry2D.is_point_in_polygon(p,river(code)):
			return absf((p-BRIDGE).cross(BRIDGE_AXIS))>10.0
		if p.x>-210 and p.x< -162:
			for pair in CUTS:
				if Geometry2D.get_closest_point_to_segment(p,pair[0],pair[1]).distance_squared_to(p)<29:return true
	elif p.x>575 and p.x<1630:
		for pair in DRAINS:
			if Geometry2D.get_closest_point_to_segment(p,pair[0],pair[1]).distance_squared_to(p)<11:return true
	return false

static func blocked(code:String,p:Vector2)->bool:
	if physical_barrier(code,p):return true
	for row in solids(code):
		var q:Vector2=p-row[0]
		if absf(q.x)>140 or absf(q.y)>140:continue
		q=q.rotated(row[2]).abs()
		if q.x<row[1].x*0.5+1.5 and q.y<row[1].y*0.5+1.5:return true
	return false

static func height_at(code:String,x:float,z:float)->float:
	if code=="berlin":return 35.0
	var h:=Relief.sample(x,z)
	# Lower the road through the saddle. The DEM otherwise smooths over
	# the narrow entrance to the city west of the railway.
	if x<310 and x> -750 and z<200 and z> -250:
		var road:float=-109.0-0.086*(x+74)+maxf(0,-x-225)*0.235
		var cut:=(1.0-smoothstep(10.0,93.0,absf(z-road)))*smoothstep(-750,-536,x)*(1.0-smoothstep(88,310,x))
		h=lerpf(h,lerpf(9,46,smoothstep(-30.0,572.0,-x)),cut)
	return h+0.35*sin(x*0.039+z*0.027)*sin(z*0.021)

# Draw from the same geometry for AI order validation and dressing. Only the
# named buildings are fixed. Each house and position gets its own damage model.
static func _clear(p:Vector2, paths:Array, radius:float)->bool:
	for road:PackedVector2Array in paths:
		for i in range(1,road.size()):
			if Geometry2D.get_closest_point_to_segment(p,road[i-1],road[i]).distance_squared_to(p)<radius*radius:return false
	return true

static func _safe(code:String,p:Vector2,r:float)->bool:
	if blocked(code,p):return false
	for row in solids(code):
		var v:Vector2=(p-Vector2(row[0])).rotated(row[2]).abs()-Vector2(row[1])*0.5
		if v.max(Vector2.ZERO).length()<r+1.0:return false
	for q in posts(code):
		if q.distance_squared_to(p)<(r+14)*(r+14):return false
	return true

static func _rank(a:Array,paths:Array,code:String,first:Vector2,last:Vector2,kind:String,spacing:float):
	var n:=floori(first.distance_to(last)/spacing)+1
	var heading:=-(last-first).angle()
	var s:=6.8 if kind=="farm" else 3.1
	for i in n:
		var p:=first.lerp(last,float(i)/maxi(n-1,1))
		if not _safe(code,p,s) or not _clear(p,paths,s+6):continue
		var neighbour:=false
		for item in a:
			if p.distance_squared_to(item[1])<0.88*spacing*spacing:
				neighbour=true
				break
		if neighbour:continue
		a.append([kind,p,heading])

static func fortifications(code:String)->Array:
	var tracks:=lines(code)
	if code=="berlin":
		return preload("res://berlin_layout.gd").new().build(tracks,roads(code),posts(code),at_sites(code),CITY,blocked)
	var a:=[]
	var parcels:=[
		[-1239,162,-1111,130],[-1146,216,-1085,198],[-998,84,-906,72],[-831,77,-697,40],
		[-913,152,-756,132],[-752,135,-574,58],[-677,85,-656,229],[-562,46,-419,-8],
		[-1061,-28,-883,-79],[-812,-43,-696,-77],[-765,341,-490,327],
		[-967,231,-891,211],[-1289,-68,-1182,-32],[-1024,344,-882,322],
		[-168,-256,-151,-190],[259,-256,310,-288],[137,-277,185,-308]]
	for i in parcels.size():
		var b:Array=parcels[i]
		_rank(a,tracks,code,Vector2(b[0],b[1]),Vector2(b[2],b[3]),"farm",20.5)
	for r in [[-293,-694,-174,-584],[-464,-616,-320,-502],[-629,-379,-482,-261],
		[-400,145,-195,253],[-303,188,-92,392],[415,-388,529,-414],[382,-170,634,-222],
		[1248,-299,1491,-357],[743,175,788,332],[-243,500,83,602]]:
		_rank(a,tracks,code,Vector2(r[0],r[1]),Vector2(r[2],r[3]),"poplar",16.2)
	# Defensive lines at the rail platform, defile and forward slope
	# rather than uniformly distributed rings around every objective.
	var positions:=[
		["stores",2242,-532,0.25],["post",2216,-598,0.22],["sandbags",2179,-585,1.73],
		["trench",1536,-445,1.9],["stores",1592,-391,0.27],["sandbags",1421,-408,1.85],
		["trench",1062,-678,1.72],["sandbags",1031,-659,1.93],
		["trench",678,-160,-1.35],["sandbags",623,-223,-1.34],
		["barricade",571,-162,1.8],["sandbags",595,-257,-1.8],
		["trench",131,-350,-1.47],["sandbags",150,-210,-1.27],
		["trench",-75,-553,-1.54],["revetment",-70,-464,-1.52],
		["bunker",-72,-401,-1.50],["sandbags",-61,-338,-1.77],
		["post",-120,-438,0.15],["trench",-66,-287,-1.28],
		["barricade",-32,-94,-1.38],["sandbags",-48,-130,-1.22],
		["sandbags",-110,-86,-1.03],["trench",-143,-140,-1.45],
		["bunker",-156,-44,-1.2],["trench",-144,-28,-1.3],
		["bunker",-262,-191,-1.9],["trench",-212,-217,-1.13],
		["sandbags",-342,-108,-1.8],["barricade",-307,-53,-1.32],
		["revetment",-287,-15,-1.5],["trench",-241,-2,-1.26],
		["trench",-343,-516,-1.07],["bunker",-367,-478,-1.47],
		["sandbags",-401,-567,-1.91],["stores",-499,-530,0.83],
		["barricade",-843,97,1.51],["stores",-939,135,-0.09],["post",-784,38,0.52]]
	for row in positions:
		var p:=Vector2(row[1],row[2])
		if not _safe(code,p,4.0) or not _clear(p,tracks,8):continue
		var valid:=true
		for prior in a:
			var gap:=14.0 if prior[0]=="farm" else 7.5
			if p.distance_squared_to(prior[1])<gap*gap:
				valid=false
				break
		if valid:a.append([row[0],p,row[3]])
	_field_cover(a,tracks)
	return a

# Short, staggered entrenchments in the low fields and behind the railway.
# Stone walls belong on the village side of the heights. Leave the drains,
# roads, troop assembly areas and the passage through the saddle open.
static func _field_cover(items:Array,tracks:Array):
	var roads_n:=roads("seelow")
	var rng:=RandomNumberGenerator.new()
	rng.seed=19450416
	for line:PackedVector2Array in tracks:
		var dist:=rng.randf_range(22,42)
		var bank:=1.
		for j in range(1,line.size()):
			var axis:=line[j-1].direction_to(line[j])
			var len_m:=line[j-1].distance_to(line[j])
			while dist<len_m:
				var at:=line[j-1]+axis*dist
				dist+=rng.randf_range(35,58)
				bank=-bank
				var forward:=axis.rotated(rng.randf_range(-.38,.38))*(1 if rng.randf()<.55 else -1)
				var low:=at.x>0
				for attempt in 4:
					var kind:="sandbags"
					if attempt==0 and rng.randf()<.47:kind="trench" if low else "barricade"
					var r:=15.7 if kind=="trench" else 4.1
					var lateral:=axis.orthogonal()*bank*(1 if attempt<2 else -1)
					var p:=at+lateral*(r+rng.randf_range(9.5,16.2))+axis*rng.randf_range(-6,6)
					if not _field_safe(items,p,r,forward,tracks,roads_n):continue
					items.append([kind,p,atan2(-forward.x,-forward.y)])
					if r<5 and rng.randf()<.46:
						var q:=p+lateral*9.-forward*7.
						if _field_safe(items,q,4.1,-lateral,tracks,roads_n):
							items.append(["sandbags",q,atan2(lateral.x,lateral.y)])
					break
			dist-=len_m

static func _field_safe(items:Array,p:Vector2,r:float,face:Vector2,tracks:Array,roads_n:Array)->bool:
	if not _safe("seelow",p,r) or not _clear(p,tracks,r+9.) or not _clear(p,roads_n,r+6.):return false
	for pair in DRAINS:
		if Geometry2D.get_closest_point_to_segment(p,pair[0],pair[1]).distance_squared_to(p)<(r+4.)*(r+4.):return false
	for item in items:
		var gap:float=r+{"farm":8.6,"trench":15.7,"bunker":8.6,"post":13.4,"revetment":9.2}.get(item[0],4.5)
		if p.distance_squared_to(item[1])<gap*gap:return false
	var h:=height_at("seelow",p.x,p.y)
	for sign_ in [-1.,1.]:
		var end:Vector2=p+face.orthogonal()*sign_*r*.93
		if absf(height_at("seelow",end.x,end.y)-h)>.58:return false
	return true
