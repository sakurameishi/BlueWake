extends RefCounted
## Shared survey. Rendering, authoritative terrain collision and the roadway
## graph start from exactly the same height grid. No tree or GPU is needed.
const Survey=preload("res://iwo_survey.gd")
const Theatre=preload("res://theatre.gd")
# World-space grid. Air strikes replace only intersected sectors with
# 2 m triangles. The same triangles are used by the collision queries.
const CELL:=24.0
const LEFT:=-3840.0
const NORTH:=-5376.0
const NX:=320
const NZ:=384
const PITCH:=NX+1
const SEA_FLOOR:=-24.0
const CORNER:=Vector2(LEFT,NORTH)
# Compressed central and southern Okinawa. The Bishi estuary opens west.
# The northern mountains fall outside the playable sector.
const OKINAWA_EDGE:=[
	Vector2(-2560,-4300),Vector2(-2340,-4440),Vector2(-1750,-4350),Vector2(-1280,-4530),
	Vector2(-610,-4410),Vector2(-110,-4660),Vector2(210,-4590),Vector2(660,-4750),
	Vector2(890,-4590),Vector2(1680,-4880),Vector2(2340,-4720),Vector2(2540,-4070),
	Vector2(2250,-3690),Vector2(1990,-3650),Vector2(1880,-3560),Vector2(1880,-3220),
	Vector2(1690,-2960),Vector2(1900,-2700),Vector2(2190,-2790),Vector2(2400,-2630),
	Vector2(2780,-2600),Vector2(3070,-2240),Vector2(3430,-2100),Vector2(3500,-1940),
	Vector2(3080,-1870),Vector2(2800,-2030),Vector2(2190,-2120),Vector2(2000,-2200),
	Vector2(1860,-1930),Vector2(1380,-1860),Vector2(1210,-1540),Vector2(1240,-1200),
	Vector2(1060,-1090),Vector2(1050,-700),Vector2(1210,-350),Vector2(1090,20),
	Vector2(1180,340),Vector2(960,700),Vector2(1010,1150),Vector2(1090,1290),
	Vector2(1070,1570),Vector2(1470,1820),Vector2(1560,1700),Vector2(1810,1780),
	Vector2(2350,2160),Vector2(2110,2480),Vector2(1900,2450),Vector2(1750,2840),
	Vector2(1430,3030),Vector2(810,3130),Vector2(590,3370),Vector2(230,3270),
	Vector2(-480,3490),Vector2(-860,3440),Vector2(-1200,3630),Vector2(-1590,3560),
	Vector2(-1910,3390),Vector2(-2120,3180),Vector2(-2460,3070),Vector2(-2570,2750),
	Vector2(-2840,2640),Vector2(-3020,2410),Vector2(-2890,2210),Vector2(-2600,2200),
	Vector2(-2790,1990),Vector2(-2640,1860),Vector2(-2550,1560),Vector2(-2400,1510),
	Vector2(-2260,1220),Vector2(-2090,1160),Vector2(-2140,1020),Vector2(-1800,910),
	Vector2(-1770,620),Vector2(-1510,310),Vector2(-1440,30),Vector2(-1550,-200),
	Vector2(-1400,-360),Vector2(-1320,-630),Vector2(-1520,-770),Vector2(-1410,-960),
	Vector2(-1690,-1210),Vector2(-1620,-1490),Vector2(-1825,-1745),Vector2(-1870,-2040),
	Vector2(-1920,-2350),Vector2(-2000,-2500),Vector2(-2010,-2560),Vector2(-2050,-2760),
	Vector2(-2088,-2890),Vector2(-2110,-3070),Vector2(-2137,-3300),Vector2(-2270,-3480),
	Vector2(-2240,-3820),Vector2(-2460,-4030)
]
class Field:
	var centre:Vector2
	var right:Vector2
	var back:Vector2
	var half_length:float
	var half_width:float
	var altitude:float
	var heading:float
	var index:int
	func _init(spec:Dictionary):
		centre=Vector2(spec.center.x,spec.center.z)
		altitude=spec.center.y
		half_length=spec.half_length
		half_width=spec.half_width
		heading=spec.heading
		right=Vector2(cos(heading),sin(heading))
		back=Vector2(-right.y,right.x)
		index=spec.index
	func local(p:Vector2)->Vector2:
		var d:=p-centre
		return Vector2(d.dot(right),d.dot(back))

var _grid:=PackedFloat32Array()
var _biome:=PackedVector2Array()
var _shoreline:=PackedVector2Array()
var _fields:Array[Field]=[]
var _noise:=FastNoiseLite.new()
var _okinawa:=false
static var _maps:={}

# Never mutate a cached survey. A new match has its own sparse impact grid.
static func survey(code:String):
	if not _maps.has(code):_maps[code]=new(code)
	return _maps[code]

func _init(code:String):
	if _maps.has(code):
		var other=_maps[code]
		_grid=other._grid
		_biome=other._biome
		_shoreline=other._shoreline
		_fields=other._fields
		_noise=other._noise
		_okinawa=other._okinawa
		return
	_okinawa=code=="okinawa"
	_noise.seed=194504 if _okinawa else 194502
	_noise.frequency=0.005
	_noise.fractal_octaves=4
	_noise.fractal_gain=0.53
	_shoreline=PackedVector2Array(OKINAWA_EDGE) if _okinawa else Survey.path(Survey.COAST,1.0)
	var coast:=Survey.shore(PITCH,NZ+1,CORNER,CELL,1.0,328.0,_shoreline)
	_grid.resize(coast.size())
	_biome.resize(_grid.size())
	for def in Theatre.fields(code):_fields.append(Field.new(def))
	for j in NZ+1:
		var z:=NORTH+j*CELL
		for i in PITCH:
			var x:=LEFT+i*CELL
			var k:=j*PITCH+i
			var d:=coast[k]
			if d<=0:
				_grid[k]=maxf(SEA_FLOOR,d*0.13)
				_biome[k]=Vector2(d,0)
			elif _okinawa:_sample_okinawa(x,z,k,d)
			else:_sample_iwo(x,z,k,d)
	for j in NZ+1:
		for i in PITCH:
			var k:=j*PITCH+i
			if _grid[k]<=0:continue
			var point:=CORNER+Vector2(i,j)*CELL
			for f in _fields:_grade_field(f,point,k)
	_build_paths(code)

func _grade_field(f:Field,at:Vector2,k:int):
	var p:=f.local(at).abs()
	if p.x>390 or p.y>f.half_length+2140:return
	var inland:=smoothstep(7,166,_biome[k].x)
	var apron:float=(1.0-smoothstep(208,390,p.x))*(1.0-smoothstep(f.half_length+54,f.half_length+310,p.y))*inland
	var clear:float=1.0-smoothstep(118,223,p.x)
	var ceiling:=f.altitude+maxf(0,p.y-f.half_length-50)*0.052
	var grade:=lerpf(_grid[k],minf(_grid[k],ceiling),clear)
	_grid[k]=lerpf(grade,f.altitude,apron)
	_biome[k].y*=1.0-apron

func _sample_iwo(x:float,z:float,k:int,d:float):
	var ash:=_noise.get_noise_2d(x*0.48,z*0.48)
	var rock:=_noise.get_noise_2d(x*1.64+86,z*1.64)
	var shelf:=smoothstep(10.0,385.0,480.0-z+0.33*x+74*ash)
	var north:=smoothstep(450.0,1680.0,-z)
	var isthmus:=1.0-smoothstep(-2160.0,-1080.0,x-0.22*z)
	var beach:=smoothstep(1100.0,1840.0,0.75*x+z+560)
	var inland:=d+8.0*ash+5.0*rock
	# Low black-sand terraces on the southeast landing beaches.
	var steps:=4.1*smoothstep(32,55,inland)+4.3*smoothstep(81,109,inland)
	steps+=5.0*smoothstep(147,176,inland)
	var apron:=smoothstep(0,lerpf(118,284,beach),d)
	var h:=17.0+26.0*smoothstep(480,1740,1840.0-z)+shelf*34.0+12*north
	h+=5.0*ash+2.0*rock+(ash*14.0+rock*6.0)*shelf
	h=lerpf(h,17+8.0*ash+3.0*rock,isthmus)
	h=lerpf(h,4.5+steps+ash*1.7+rock*0.8,beach*(1.0-smoothstep(140,305,d)))
	# Broken plateau with isolated high points and a steep quarry face
	# set back from the East Boat Basin. Grid mountains are in metres.
	if z<1160:
		var pt:=Vector2(x,z)
		h+=28.0*(1.0-smoothstep(25,330,pt.distance_to(Vector2(1093,-268))))
		h+=17.0*(1.0-smoothstep(35,338,pt.distance_to(Vector2(-67,-1152))))
		h+=19.0*(1.0-smoothstep(27,365,pt.distance_to(Vector2(1197,-1940))))
		h+=21.0*(1.0-smoothstep(23,384,pt.distance_to(Vector2(1963,-1137))))
		var ledge:=1.0-smoothstep(116,410,pt.distance_to(Vector2(675,655)))
		h+=ledge*(14.0+28.0*(1.0-smoothstep(739,793,z+ash*17.0)))
		h-=19.0*(1.0-smoothstep(32,170,pt.distance_to(Vector2(762,-907))))
	h=maxf(1,h)*apron+minf(d*0.078,4.9)*(1.0-apron)
	var vent:=0.0
	if x< -1750.0 and z>2120:
		# Suribachi rises directly above the narrow southwest shore. Preserve
		# the inner bowl and an irregular high rim around its map position.
		var delta:=Vector2(x,z)-Survey.local(Survey.PLACES.suribachi_crater,1.0)
		var radius:=Vector2(delta.x*1.12,delta.y*0.96).length()
		vent=1.0-smoothstep(295,605,radius)
		var theta:=atan2(delta.y,delta.x)
		var ribs:=_noise.get_noise_2d(sin(theta)*430+radius*0.39,cos(theta)*430)
		var r:=radius+9*rock+7.0*sin(theta*3.0)+6.0*cos(theta*5.0)
		var crown:=smoothstep(28,106,r)
		var relief:float=1.0-smoothstep(98,515,r+23*ribs)
		var cone:=7+relief*(91+crown*(65+3*sin(theta*2)+4*ribs+5*rock))
		cone+=relief*(1.0-relief)*4*(9*rock+14*ribs)
		h=lerpf(h,maxf(h,cone*smoothstep(0,92,d)),vent)
	var cover:=smoothstep(-0.39,0.58,ash+rock*0.34+0.08*shelf)
	cover*=smoothstep(62,202,d)*(1.0-vent*0.86)
	_grid[k]=h
	_biome[k]=Vector2(d,cover)

func _sample_okinawa(x:float,z:float,k:int,d:float):
	var ridge:=_noise.get_noise_2d(x*0.44,z*0.44)
	var stone:=_noise.get_noise_2d(x*1.27,z*1.27+145)
	var spine:=smoothstep(-790,370,x+ridge*190)
	var south:=smoothstep(-420,440,z)
	var h:=15.0+smoothstep(10,490,d)*14.0+8.0*ridge+3.0*stone
	h+=spine*(42+36*ridge+10*stone)
	h+=south*(9.0+12.0*ridge+6.0*stone)
	# Kakazu, Urasoe and the Shuri ridges run across the southbound
	# advance. Low saddles, rather than parallel rows, connect the valleys.
	if z> -310:
		var bend:=z-0.19*(x+780)+ridge*72+stone*17
		h+=39.0*(1.0-smoothstep(35,216,absf(bend-360)))*(1.0-smoothstep(300,840,absf(x+780)))
		var escarpment:=z+0.28*(x+1110)+ridge*64
		h+=58.0*(1.0-smoothstep(73,294,absf(escarpment-980)))*(1.0-smoothstep(310,920,absf(x+1110)))
		h+=68.0*(1.0-smoothstep(119,665,Vector2((x+1350)*0.54,z-1970+117*sin(x*0.003)).length()))
		h+=38.0*(1.0-smoothstep(22,345,Vector2(x-310,z-1430).length()))
		h*=0.41+0.59*smoothstep(-2580,-1670,x)
	# Shallow ford at the Bishi. The channel widens toward the west.
	if z< -1860 and z> -3140 and x<0:
		var bank:=absf(z-_river_z(x))
		var ford:=1.0-smoothstep(24,47,absf(x+1510))
		var valley:=1.0-smoothstep(13,192,bank)
		var depth:=1.0+ford*4.4+smoothstep(-1800,-410,x)*23
		h=lerpf(h,depth+smoothstep(14,69,bank)*5.0,valley*(1.0-smoothstep(-560,0,x)))
	var ramp:=smoothstep(0,201+spine*58,d)
	var cover:=smoothstep(-0.67,0.38,ridge+stone*0.31)*smoothstep(32,135,d)
	_grid[k]=maxf(1,h)*ramp+minf(d*0.067,2.4)*(1.0-ramp)
	_biome[k]=Vector2(d,cover)

func _river_z(x:float)->float:
	var t:=x+1510
	return -2490.0+sin(t*0.011)*24.0+sin(t*0.0045)*42.0-0.041*t

# A single map for roads and secondary airstrips. Draw it once per island,
# at 4 m per texel, rather than evaluating every road at every fragment.
func _build_paths(code:String):
	var widths:=PackedFloat32Array()
	widths.resize(_grid.size())
	for line:PackedVector2Array in Theatre.lines(code):
		for i in range(1,line.size()):
			_grade_path(widths,line[i-1],line[i],116,0)
	if not _okinawa:
		for id:String in Survey.AIRSTRIPS:
			if id.ends_with("_main"):continue
			var ends:=Survey.path(Survey.AIRSTRIPS[id],1.0)
			var altitude:float=99.0 if id.begins_with("AF3") else _fields[0 if id.begins_with("AF1") else 1].altitude
			_grade_path(widths,ends[0],ends[1],146,altitude)
	# Condition steep road sections after cutting the airfields. Lock the
	# runway, hangars and shoulders to their published landing elevation.
	var lanes:=PackedInt32Array()
	for k in widths.size():
		if widths[k]<=0 or _biome[k].x<58:continue
		var pt:=CORNER+Vector2(k%PITCH,k/PITCH)*CELL
		var locked:=false
		for f in _fields:
			var p:=f.local(pt).abs()
			if p.x<=205 and p.y<=f.half_length+43:
				locked=true
				break
		if not locked:lanes.append(k)
	for iteration in (15 if _okinawa else 12):
		var copy:=_grid.duplicate()
		for k in lanes:
			var h:float=(copy[k-1]+copy[k+1]+copy[k-PITCH]+copy[k+PITCH])*0.18
			h+=(copy[k-PITCH-1]+copy[k-PITCH+1]+copy[k+PITCH-1]+copy[k+PITCH+1])*0.07
			_grid[k]=lerpf(copy[k],h,widths[k])

func _grade_path(widths:PackedFloat32Array,a:Vector2,b:Vector2,width:float,altitude:float):
	var first:=((a.min(b)-CORNER-Vector2.ONE*width)/CELL).ceil()
	var last:=((a.max(b)-CORNER+Vector2.ONE*width)/CELL).floor()
	var delta:=b-a
	var inv:=1.0/maxf(delta.length_squared(),0.00001)
	for j in range(maxi(1,first.y),mini(NZ,last.y+1)):
		for i in range(maxi(1,first.x),mini(NX,last.x+1)):
			var k:=j*PITCH+i
			if _grid[k]<=0:continue
			var pt:=CORNER+Vector2(i,j)*CELL-a
			var r:=(pt-delta*clampf(pt.dot(delta)*inv,0,1)).length()
			if r>=width:continue
			var f:=1.0-smoothstep(width*0.42,width,r)
			if altitude>0:
				_grid[k]=lerpf(_grid[k],altitude,f*smoothstep(5.0,115.0,_biome[k].x))
				_biome[k].y*=1.0-f
			else:widths[k]=maxf(widths[k],f)

func _base(x:float,z:float)->float:
	var i:=int(x)
	var j:=int(z)
	var k:=i+j*PITCH
	var u:=x-i
	var v:=z-j
	if u+v<=1.0:
		return _grid[k]*(1.0-u-v)+_grid[k+1]*u+_grid[k+PITCH]*v
	return _grid[k+PITCH+1]*(u+v-1.0)+_grid[k+PITCH]*(1.0-u)+_grid[k+1]*(1.0-v)

var _fine:={}

func dress_battlefield(_zones:Array,_sites:Array):
	# Client-only terrain mask. Pre-existing craters are off in the sandbox.
	pass

func height_at(p:Vector3)->float:
	var x:=(p.x-LEFT)/CELL
	var z:=(p.z-NORTH)/CELL
	if x<0 or x>=NX-1 or z<0 or z>=NZ-1:return SEA_FLOOR
	if _fine.is_empty():return _base(x,z)
	var i:=floori(p.x/2)
	var j:=floori(p.z/2)
	var k:=Vector2i(i,j)
	var a:=p.x*0.5-i
	var b:=p.z*0.5-j
	if not (_fine.has(k) or _fine.has(k+Vector2i.RIGHT) or _fine.has(k+Vector2i.DOWN) or _fine.has(k+Vector2i.ONE)):
		return _base(x,z)
	if a+b<=1:
		return _y(k)*(1.0-a-b)+_y(k+Vector2i.RIGHT)*a+_y(k+Vector2i.DOWN)*b
	return _y(k+Vector2i.ONE)*(a+b-1.0)+_y(k+Vector2i.DOWN)*(1.0-a)+_y(k+Vector2i.RIGHT)*(1.0-b)

func _y(k:Vector2i)->float:
	return _fine[k] if _fine.has(k) else _base((k.x*2-LEFT)/CELL,(k.y*2-NORTH)/CELL)

func crater(p:Vector3,radius:float,depth:float):
	if height_at(p)<=0:return
	var r:=maxf(4.0,radius)
	var centre:=Vector2(p.x,p.z)
	for j in range(floori((p.z-1.32*r)/2),ceili((p.z+1.32*r)/2)+1):
		for i in range(floori((p.x-1.32*r)/2),ceili((p.x+1.32*r)/2)+1):
			var t:=Vector2(i*2,j*2).distance_to(centre)/r
			if t>=1.32:continue
			var k:=Vector2i(i,j)
			var base:=_base((2*i-LEFT)/CELL,(2*j-NORTH)/CELL)
			var h:float=_fine.get(k,base)
			if h<=0.10:continue
			var bowl:=1.0-smoothstep(0.36,1.0,t)
			var rim:=1.0-smoothstep(0.02,0.27,absf(t-1.0))
			_fine[k]=clampf(h+depth*(0.17*rim-bowl),0.10,base+1.6)

func repair_strip(i:int):
	var f:=_fields[i]
	var padding:=Vector2(f.half_width+3,f.half_length+3)
	for k:Vector2i in _fine.keys():
		var distance:=f.local(Vector2(k)*2).abs()-padding
		var margin:=maxf(distance.x,distance.y)
		if margin<=0:_fine.erase(k)
		elif margin<8:_fine[k]=lerpf(f.altitude,_fine[k],smoothstep(0.0,8.0,margin))
