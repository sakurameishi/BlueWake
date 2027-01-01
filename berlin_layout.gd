extends RefCounted
## Footprints in the Reichstag sector. East/south in metres. Keep the
## clearance tests independent of the lifetime of a particular operation.
## Courtyards are placed by hand along the districts, then checked against
## roads, river edges, columns, AT sectors and neighbouring walls at load.
const SIZES:={
	"tenement":Vector2(16,13),"ruin":Vector2(16,13),"archway":Vector2(16,13),
	"factory":Vector2(22,13),"masonry":Vector2(8,0.55),"barricade":Vector2(6,1.2),
	"wreck":Vector2(5.6,2.2),"trench":Vector2(30,9.2),"poplar":Vector2(3.2,3.2),
	"sandbags":Vector2(6,2.2),"stores":Vector2(5,5)}
const RAIL_BEDS:=[
	[Vector2(-877,-276),Vector2(-706,-336),Vector2(-645,-376),Vector2(-629,-472)],
	[Vector2(-907,-309),Vector2(-735,-371),Vector2(-685,-422)],
	[Vector2(-511,-851),Vector2(-516,-929),Vector2(-582,-1153)],
	[Vector2(-491,-850),Vector2(-488,-952),Vector2(-519,-1141)],
	[Vector2(-468,-852),Vector2(-457,-969),Vector2(-453,-1130)]]
const VIADUCT:=[Vector2(-984,-833),Vector2(-777,-849),Vector2(-566,-886),
	Vector2(-395,-875),Vector2(-214,-815),Vector2(-93,-735),Vector2(51,-657),Vector2(350,-599)]
const TILE:=64.0
var _items:=[]
var _lanes:={}
var _occupied:={}
var _points:Array
var _check:Callable
var _artillery:Array
var _solids:Array

func build(lines:Array,roads:Array,posts:Array,guns:Array,solids:Array,check:Callable)->Array:
	_points=posts
	_check=check
	_artillery=guns
	_solids=solids
	# Safety margins are measured from the outside of each footprint.
	for line in lines:_reserve(line,8.5)
	for line in roads:_reserve(line,5.65)
	for line in RAIL_BEDS:_reserve(line,4.4)
	_reserve(VIADUCT,6.3)
	for gun in guns:_reserve([gun[1],gun[2]],2.6)
	_emplacements()
	_station()
	_embassies()
	_canal()
	_pariser()
	_park()
	_street_cover(lines)
	return _items

# New cover is last in the placement order so no historical footprint,
# court or firing sector is displaced. Both ends of the bridge stay open.
func _street_cover(lines:Array):
	var rng:=RandomNumberGenerator.new()
	rng.seed=19450430
	for i in lines.size():
		if i==1:continue # Moltke bridge
		var line:PackedVector2Array=lines[i]
		var dist:=rng.randf_range(17,30)
		var side:=1.
		for j in range(1,line.size()):
			var length:=line[j-1].distance_to(line[j])
			var axis:=line[j-1].direction_to(line[j])
			while dist<length:
				var at:=line[j-1]+axis*dist
				dist+=rng.randf_range(23.,39.)
				side=-side
				for attempt in 4:
					var flank:=axis.orthogonal()*side*(1 if attempt%2==0 else -1)
					var p:=at+flank*rng.randf_range(13.5,21.5)
					var aim:=axis.rotated(rng.randf_range(-.55,.55))*(1 if rng.randf()<.5 else -1)
					var kind:="sandbags" if p.y> -108 or attempt>1 else ("masonry" if j%2==1 else "barricade")
					if _place(kind,p,atan2(-aim.x,-aim.y)):break
			dist-=length

func _cell(p:Vector2)->Vector2i:
	return Vector2i(floori(p.x/TILE),floori(p.y/TILE))

func _reserve(line,margin:float):
	for i in range(1,line.size()):
		var a:Vector2=line[i-1]
		var b:Vector2=line[i]
		var lo:=_cell(a.min(b)-Vector2.ONE*(margin+20.0))
		var hi:=_cell(a.max(b)+Vector2.ONE*(margin+20.0))
		var segment:=[a,b,margin]
		for y in range(lo.y,hi.y+1):
			for x in range(lo.x,hi.x+1):
				var tile:=Vector2i(x,y)
				if not _lanes.has(tile):_lanes[tile]=[]
				_lanes[tile].append(segment)

func _clear(center:Vector2,half:Vector2,angle:float,kind:String)->bool:
	var u:=Vector2.RIGHT.rotated(-angle)
	var v:=-u.orthogonal()
	var r:=half.length()
	if _check.call("berlin",center):return false
	for corner in [center+u*half.x+v*half.y,center+u*half.x-v*half.y,
			center-u*half.x+v*half.y,center-u*half.x-v*half.y]:
		if _check.call("berlin",corner):return false
	for i in _points.size():
		var extra:=28.0 if i in [0,8] else (13.5 if i<5 else 10.0)
		if center.distance_squared_to(_points[i])<pow(r+extra,2):return false
	for gun in _artillery:
		if center.distance_squared_to(gun[1])<pow(5.0+r,2):return false
	for shell in _solids:
		var local:Vector2=(center-Vector2(shell[0])).rotated(shell[2]).abs()-Vector2(shell[1])*0.5
		if local.max(Vector2.ZERO).length()<r+1.2:return false
	var tile:=_cell(center)
	for segment in _lanes.get(tile,[]):
		var m:float=segment[2]
		if kind in ["masonry","wreck","barricade","sandbags"] and m<7.0:m=minf(m,4.15)
		var q:Vector2=Geometry2D.get_closest_point_to_segment(center,segment[0],segment[1])
		if center.distance_squared_to(q)>pow(r+m,2):continue
		var extent:=half+Vector2.ONE*m
		var a:Vector2=(Vector2(segment[0])-center).rotated(angle)
		var b:Vector2=(Vector2(segment[1])-center).rotated(angle)
		if minf(a.x,b.x)>extent.x or maxf(a.x,b.x)< -extent.x:continue
		if minf(a.y,b.y)>extent.y or maxf(a.y,b.y)< -extent.y:continue
		var normal:=(b-a).orthogonal()
		if absf(normal.dot(a))<=extent.dot(normal.abs()):return false
	for other in _occupied.get(tile,[]):
		var d:Vector2=other[0]-center
		if d.length_squared()>pow(r+other[4]+0.28,2):continue
		var dot:=absf(u.dot(other[1]))
		var cross:=absf(v.dot(other[1]))
		var sz:Vector2=other[3]
		if absf(d.dot(u))>half.x+sz.x*dot+sz.y*cross+0.20:continue
		if absf(d.dot(v))>half.y+sz.x*cross+sz.y*dot+0.20:continue
		if absf(d.dot(other[1]))>sz.x+half.x*dot+half.y*cross+0.20:continue
		if absf(d.dot(other[2]))>sz.y+half.x*cross+half.y*dot+0.20:continue
		return false
	return true

func _place(kind:String,p:Vector2,yaw:float)->bool:
	var half:Vector2=SIZES[kind]*0.5
	if not _clear(p,half,yaw,kind):return false
	var row:=[kind,p,yaw]
	_items.append(row)
	var u:=Vector2.RIGHT.rotated(-yaw)
	var entry:=[p,u,-u.orthogonal(),half,half.length()]
	var c:=_cell(p)
	for y in range(c.y-1,c.y+2):
		for x in range(c.x-1,c.x+2):
			var k:=Vector2i(x,y)
			if not _occupied.has(k):_occupied[k]=[]
			_occupied[k].append(entry)
	return true

# One building bay is just over 16 metres. Each court has opposing entrances
# or a missing back bay. The alignment follows the frontage of the local road.
func _court(x:float,z:float,count:int,depth:int,angle:float,burn:int):
	var axis:=Vector2.RIGHT.rotated(-angle)
	var inward:=-axis.orthogonal()
	var base:=Vector2(x,z)
	var gate:=1+posmod(int(x+z*3),maxi(1,count-2))
	for side:int in [-1,1]:
		for k in count:
			var p:=base+axis*((k-(count-1)*0.5)*16.45)+inward*(depth*8.25+6.85)*side
			var kind:="ruin" if posmod(k*3+side+int(x),7)<burn else "tenement"
			if k==gate:kind="archway" if side==-1 or burn<4 else "masonry"
			if kind=="masonry":continue
			_place(kind,p,angle)
		for j in depth:
			var p:=base+axis*(count*8.225-6.52)*side+inward*((j-(depth-1)*0.5)*16.45)
			var kind:="ruin" if posmod(j+int(z)+side*2,7)<burn else "tenement"
			_place(kind,p,angle+PI/2)
	if depth>1 and count>3:
		for sign_x:int in [-1,1]:
			_place("masonry",base+axis*(count*8.225-17.86)*sign_x,angle+PI/2)

func _row(kind:String,x:float,z:float,tx:float,tz:float,step:float):
	var a:=Vector2(x,z)
	var b:=Vector2(tx,tz)
	var n:=floori(a.distance_to(b)/step)
	var yaw:=-(b-a).angle()
	for i in n+1:
		var t:=kind
		if kind=="tenement" and i%4==1:t="ruin"
		if kind=="ruin" and i%5==3:t="archway"
		_place(t,a.lerp(b,float(i)/maxi(1,n)),yaw)

func _emplacements():
	# The AT positions belong to the operation. Only the revetments are
	# built here. Keep the rear approach and axis of fire clear.
	for gun in _artillery:
		var p:Vector2=gun[1]
		var f:=p.direction_to(gun[2])
		var lateral:=f.orthogonal()
		for k:int in [-1,1]:
			var q:=p+lateral*(9.5*k)-f*1.5
			if not _place("sandbags",q,-f.angle()):_place("sandbags",q-f*5,-f.angle())
	for a in [
		["stores",-459,-595,0.09],["stores",-533,-608,-0.3],["sandbags",-514,-539,-0.8],
		["barricade",-555,-465,0.7],["barricade",-615,-432,-0.61],
		["wreck",-491,-515,0.45],["wreck",-524,-485,-0.23],["wreck",-579,-394,0.81],
		["sandbags",-430,-260,0.79],["barricade",-401,-338,0.8],
		["sandbags",-374,-275,0.6],["wreck",-369,-224,-0.6],
		["barricade",-316,-202,0.82],["barricade",-332,-119,0.73],
		["barricade",-323,-235,1.6],["stores",-343,-155,-0.08],
		["trench",-267,-80,1.63],["sandbags",-329,-22,0.25],
		["sandbags",-318,24,1.53],["barricade",-275,57,1.48],
		["sandbags",-257,-9,0.84],["trench",-216,-83,1.53],
		["wreck",-246,25,-0.63],["barricade",-170,41,0.72],
		["sandbags",-175,-74,1.42],["sandbags",-174,-10,1.72],
		["trench",-166,17,1.61],["sandbags",-166,95,1.41],["wreck",-133,41,0.95],
		["barricade",-112,-53,1.5],["sandbags",-113,18,1.74],
		["barricade",-70,38,1.61],["stores",-59,-45,1.62],
		["sandbags",-63,72,1.22],["sandbags",-62,-73,1.8],["trench",-37,-85,0.05],
		["sandbags",26,156,0.75],["stores",77,266,1.67],["barricade",-16,266,1.45],
		["wreck",13,211,1.07],["wreck",167,196,-0.44],["wreck",156,277,0.06],
		["wreck",-238,-401,1.17],["wreck",-294,83,0.76],["wreck",-199,147,0.28]]:
		_place(a[0],Vector2(a[1],a[2]),a[3])

func _station():
	# The city railway crossed above the throat of the Lehrter terminus.
	# Freight yards occupied the strip along the bend, not apartment blocks.
	_row("factory",-859,-442,-727,-408,22.5)
	_row("factory",-875,-347,-757,-393,22.5)
	_row("factory",-858,-252,-746,-292,22.5)
	_row("factory",-817,-201,-697,-254,22.5)
	_row("factory",-647,-269,-605,-316,22.5)
	_row("masonry",-688,-312,-658,-345,8.4)
	_row("masonry",-881,-434,-887,-383,8.4)
	_row("masonry",-674,-438,-679,-381,8.4)
	# Faces on either side of the station forecourt. Only the two small
	# lots are inhabited frontage, the rest is port and railway furniture.
	_row("factory",-617,-448,-611,-389,22.4)
	_row("masonry",-583,-404,-608,-378,8.3)
	_row("masonry",-530,-497,-480,-508,8.3)
	_row("factory",-535,-531,-454,-539,22.3)
	_row("factory",-453,-468,-357,-497,22.3)
	_row("ruin",-580,-549,-626,-493,16.4)
	_row("ruin",-557,-607,-555,-553,16.4)
	_row("factory",-440,-584,-336,-594,22.5)
	_row("masonry",-419,-551,-355,-557,8.5)
	_row("masonry",-543,-607,-465,-614,8.25)
	_court(-623,-594,5,2,-0.073,4)
	_court(-749,-595,6,4,-0.10,3)
	_court(-856,-588,4,5,-0.109,4)
	_court(-741,-719,5,2,-0.077,3)
	_court(-827,-708,5,3,-0.075,3)
	_court(-623,-716,5,1,-0.129,4)
	_row("ruin",-637,-664,-574,-655,16.4)
	_row("ruin",-618,-638,-577,-636,16.4)
	_row("factory",-876,-808,-693,-789,22.4)
	_row("factory",-669,-806,-571,-777,22.4)
	_row("factory",-400,-686,-419,-829,22.4)
	_row("factory",-371,-635,-363,-766,22.4)
	_row("factory",-360,-637,-314,-619,22.4)
	_row("masonry",-359,-789,-342,-622,8.4)
	_court(-824,-920,7,3,-0.028,4)
	_court(-836,-1031,6,5,-0.103,2)
	_court(-734,-1014,5,4,-0.114,3)
	_row("factory",-677,-918,-639,-1086,22.35)
	_row("factory",-579,-918,-615,-1083,22.35)
	_row("factory",-399,-909,-394,-1056,22.35)
	_row("factory",-355,-946,-361,-1093,22.35)

func _embassies():
	# Cleared lots north of the square, shell-damaged outer walls and a
	# surviving legation. Do not refill the proposed Great Hall site.
	_row("ruin",-399,-338,-342,-349,16.5)
	_row("ruin",-364,-389,-359,-349,16.5)
	_row("ruin",-382,-278,-361,-259,16.4)
	_row("masonry",-412,-270,-401,-260,8.4)
	_row("masonry",-362,-309,-364,-273,8.4)
	_row("masonry",-406,-353,-374,-400,8.4)
	_row("ruin",-321,-356,-257,-362,16.35)
	_row("masonry",-309,-389,-271,-391,8.3)
	_row("masonry",-263,-304,-263,-245,8.3)
	_row("masonry",-316,-308,-266,-307,8.3)
	_row("ruin",-213,-345,-127,-352,16.35)
	_row("ruin",-218,-313,-198,-260,16.35)
	_row("ruin",-155,-264,-157,-306,16.35)
	_row("ruin",-213,-252,-173,-255,16.35)
	_row("masonry",-145,-317,-105,-318,8.4)
	_row("masonry",-179,-387,-74,-363,8.4)
	_row("masonry",-204,-296,-166,-297,8.4)
	_row("masonry",-315,-211,-251,-215,8.4)
	_row("ruin",-295,-201,-256,-204,16.35)
	_row("masonry",-297,-161,-285,-125,8.4)
	_row("ruin",-278,-120,-266,-158,16.35)
	_row("masonry",-256,-121,-265,-144,8.4)
	_row("ruin",-208,-203,-114,-212,16.3)
	_row("ruin",-124,-173,-119,-123,16.4)
	_row("masonry",-209,-163,-144,-171,8.4)
	_row("masonry",-146,-127,-151,-175,8.4)
	_row("masonry",-54,-147,-58,-180,8.4)
	_row("ruin",-465,-109,-381,-116,16.4)
	_row("ruin",-529,-153,-508,-186,16.4)
	_row("masonry",-373,-109,-323,-114,8.4)
	_row("ruin",-544,-104,-597,-101,16.4)
	_row("masonry",-636,-147,-679,-134,8.4)
	_row("masonry",-480,-76,-513,-72,8.4)

func _canal():
	# Invalidenstraße and the hospital quarter: separate pavilions in
	# walled courts. Do not place inhabited rows inside the dock basin.
	_court(-149,-1030,6,5,0.01,3)
	_court(-56,-1016,4,5,0.05,2)
	_court(92,-998,6,5,0.09,2)
	_court(218,-1005,6,3,0.173,3)
	_court(147,-899,7,2,0.096,4)
	_court(266,-908,5,3,0.134,2)
	_court(-76,-905,6,2,0.093,3)
	_row("tenement",-101,-837,23,-849,16.4)
	_row("tenement",-121,-873,-166,-875,16.4)
	_court(185,-751,7,3,0.116,2)
	_court(36,-716,4,2,0.152,2)
	_court(264,-755,4,4,0.112,3)
	_court(-78,-601,6,3,0.21,3)
	_court(26,-553,4,3,0.145,3)
	_court(163,-541,6,2,0.05,2)
	_court(261,-559,5,3,0.165,3)
	_court(170,-380,7,5,0.121,4)
	_court(266,-393,4,5,0.124,3)
	_court(47,-403,4,2,0.109,4)
	_court(51,-290,3,4,0.166,3)
	_court(196,-210,6,2,0.118,3)
	_court(290,-199,5,4,0.137,4)
	_row("ruin",154,-131,262,-155,16.4)
	_row("masonry",-149,-556,-65,-530,8.4)

func _pariser():
	# Keep the square immediately east of the gate clear. Flank the ruins
	# of the street fronts with narrower rear wings and service alleys.
	_court(151,25,6,1,0.068,4)
	_court(291,18,6,2,0.067,4)
	_court(155,126,7,3,0.075,4)
	_court(297,128,6,3,0.093,4)
	_row("ruin",281,191,340,188,16.4)
	_row("masonry",275,257,346,256,8.4)
	_court(176,326,6,2,0.065,4)
	_court(302,307,5,3,0.091,5)
	_court(153,444,6,3,0.16,4)
	_court(318,430,4,4,0.097,3)
	_row("masonry",104,325,104,373,8.3)
	_row("masonry",103,121,209,113,8.3)

func _park():
	# Arc-shaped earthworks on either side of the east-west avenue. The
	# trench sections are physical fortifications, separated at crossings.
	for v in [[-862,80,-711,27],[-686,43,-578,81],[-560,88,-488,53],
			[-796,161,-686,119],[-670,147,-522,125],[-491,192,-435,156],
			[-431,201,-360,212],[-221,194,-153,142],[-156,184,-60,189],
			[-730,437,-649,388],[-550,438,-487,318],[-404,370,-308,334],
			[-328,411,-249,370],[-219,417,-128,392],[-48,391,38,360]]:
		_row("trench",v[0],v[1],v[2],v[3],34.0)
	for r in [[-859,239,-521,221],[-618,175,-478,162],[-635,101,-544,36],
			[-125,182,12,161],[-889,334,-377,304],[-586,447,-394,396],
			[-409,155,-320,149],[-517,259,-307,251],[-744,112,-817,217],
			[-873,58,-689,-37],[-801,375,-605,314],[-241,193,-122,176],
			[-116,312,-46,460],[-702,41,-615,127]]:
		_row("poplar",r[0],r[1],r[2],r[3],24.8)
