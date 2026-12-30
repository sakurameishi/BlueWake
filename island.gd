extends Node3D
## Island coordinates are local to the map. All public queries use simulation
## coordinates, so the camera's floating origin never moves the collision grid.
const TERRAIN=preload("res://island.gdshader")
const Survey=preload("res://iwo_survey.gd")
const Theatre=preload("res://theatre.gd")
# World-space grid. Air strikes replace only intersected sectors with
# 2 m triangles. The same triangles are used by the collision queries.
const CELL:=24.0
const TILE:=32
const LEFT:=-3840.0
const NORTH:=-5376.0
const NX:=320
const NZ:=384
const PITCH:=NX+1
const SEA_FLOOR:=-24.0
const SUMMIT:=220.0
const PATCH:=2
const DETAIL:=12
const STEPS:=PATCH*DETAIL
const STRIDE:=STEPS+1
const CORNER:=Vector2(LEFT,NORTH)
const ATLAS_SIZE:=Vector2i(1920,2304)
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
# A short paved section and two crossing taxi strips at Motoyama No. 1.
# Detached road segments are traced on Map II in addition to the land AI
# movement paths. They connect the western coast, mine and eastern villages.
const IWO_SPURS:=[
	[Vector2(167,600),Vector2(171,556),Vector2(193,497),Vector2(223,449),Vector2(282,382),Vector2(347,379),Vector2(379,383),Vector2(416,409),Vector2(474,410),Vector2(484,393),Vector2(488,351),Vector2(499,270)],
	[Vector2(162,561),Vector2(254,560),Vector2(294,565),Vector2(292,529),Vector2(292,478),Vector2(286,381)],
	[Vector2(269,636),Vector2(275,610),Vector2(294,565),Vector2(321,575)],
	[Vector2(359,381),Vector2(363,400),Vector2(403,441),Vector2(417,451),Vector2(443,451),Vector2(480,437),Vector2(489,448),Vector2(462,475),Vector2(463,490),Vector2(476,516),Vector2(490,523)],
	[Vector2(365,539),Vector2(382,489),Vector2(384,457),Vector2(403,441)],
	[Vector2(476,437),Vector2(471,424),Vector2(484,393),Vector2(506,415),Vector2(540,451),Vector2(574,461),Vector2(619,490),Vector2(693,504),Vector2(728,539),Vector2(755,544)],
	[Vector2(356,678),Vector2(377,647),Vector2(367,611),Vector2(368,581),Vector2(400,546)]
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

class Patch:
	var highest_rim:=0.0
	var node:=MeshInstance3D.new()
	var vertices:=PackedVector3Array()
	var normals:=PackedVector3Array()
	var region:=PackedVector2Array()
	var scorch:=PackedVector2Array()

var outline:=PackedVector3Array()
var _grid:=PackedFloat32Array()
var _biome:=PackedVector2Array()
var _shoreline:=PackedVector2Array()
var _fields:Array[Field]=[]
var _paving:=PackedByteArray()
var _ceilings:=PackedFloat32Array()
var _noise:=FastNoiseLite.new()
var _earth:=ShaderMaterial.new()
var _stone:=StandardMaterial3D.new()
var _grass:Mesh
var _chips:Mesh
var _clump:Mesh
var _ground_cover:={}
var _okinawa:=false
var _tiles:={}
var _patches:={}
var _patch_indices:=PackedInt32Array()
var _patch_lods:={}
static var _grain:ImageTexture

func build(code:String,center:Vector3):
	position=center
	_okinawa=code=="okinawa"
	name="Okinawa" if _okinawa else "Iwo Jima"
	_noise.seed=194504 if _okinawa else 194502
	_noise.frequency=0.005
	_noise.fractal_octaves=4
	_noise.fractal_gain=0.53
	if _grain==null:
		var grain:=FastNoiseLite.new()
		grain.seed=9275
		grain.frequency=0.058
		grain.fractal_octaves=5
		var image:=grain.get_seamless_image(256,256,false,false,0.12)
		image.generate_mipmaps()
		_grain=ImageTexture.create_from_image(image)
	_earth.shader=TERRAIN
	_earth.set_shader_parameter("grain",_grain)
	_earth.set_shader_parameter("okinawa",_okinawa)
	_stone.vertex_color_use_as_albedo=true
	_stone.vertex_color_is_srgb=true
	_stone.roughness=1
	_grass=_grass_mesh()
	_chips=_chips_mesh()
	_clump=_clump_mesh()
	_shoreline=PackedVector2Array(OKINAWA_EDGE) if _okinawa else Survey.path(Survey.COAST,1.0)
	var coast:=Survey.shore(PITCH,NZ+1,CORNER,CELL,1.0,328.0,_shoreline)
	_grid.resize(coast.size())
	_biome.resize(_grid.size())
	_ceilings.resize(_grid.size())
	_ceilings.fill(SEA_FLOOR)
	for def in Theatre.fields(code):
		var f:=Field.new(def)
		var n:=str(_fields.size())
		_earth.set_shader_parameter("strip_"+n,Vector4(f.centre.x,f.centre.y,f.right.x,f.right.y))
		# A bit per occupied dispersal, grouped by side and fore/aft.
		var bays:=0
		for h:Vector2 in def.hangars:
			var bay:=0 if absf(h.y)<230 else (1 if absf(h.y)<400 else 2)
			if h.x<0:bay+=6
			if h.y<0:bay+=3
			bays|=1<<bay
		_earth.set_shader_parameter("size_"+n,Vector4(f.half_width,f.half_length,roundf(rad_to_deg(f.heading)*0.1),bays))
		_fields.append(f)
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
	for z in range(0,NZ,TILE):
		for x in range(0,NX,TILE):
			_tile(x,z)
	_coast()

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

func _near_strip(point:Vector2,margin:float)->bool:
	for f in _fields:
		var p:=f.local(point).abs()
		if p.x<margin and p.y<f.half_length+92:return true
	if not _paving.is_empty():
		var loc:=Vector2i((point-CORNER)*0.25)
		if loc.x>=0 and loc.x<ATLAS_SIZE.x and loc.y>=0 and loc.y<ATLAS_SIZE.y:
			var index:=(loc.y*ATLAS_SIZE.x+loc.x)*2
			return _paving[index+1]>20 or _paving[index]>42
	return false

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
	_paving.resize(2*ATLAS_SIZE.x*ATLAS_SIZE.y)
	var widths:=PackedFloat32Array()
	widths.resize(_grid.size())
	for line:PackedVector2Array in Theatre.lines(code):
		_draw_path(line,12.0,0)
		for i in range(1,line.size()):
			_grade_path(widths,line[i-1],line[i],116,0)
	if _okinawa:
		_draw_path(PackedVector2Array([Vector2(-2410,2150),Vector2(-1940,2050),Vector2(-1710,1885),Vector2(-1350,1970),Vector2(-910,2030),Vector2(-217,1910),Vector2(540,2030),Vector2(1110,2140)]),11.0,0)
		_draw_path(PackedVector2Array([Vector2(-780,360),Vector2(-355,110),Vector2(-169,-295),Vector2(-280,-680),Vector2(-185,-1220),Vector2(125,-1780),Vector2(-115,-2450),Vector2(-42,-2870),Vector2(-420,-3180),Vector2(-961,-3030)]),9.0,0)
	else:
		for pixels in IWO_SPURS:_draw_path(Survey.path(pixels,1.0),9.5,0)
		_draw_path(Survey.path(Survey.TAXIWAY,1.0),18.0,1)
		for id:String in Survey.AIRSTRIPS:
			if id.ends_with("_main"):continue
			var ends:=Survey.path(Survey.AIRSTRIPS[id],1.0)
			var unfinished:=id.begins_with("AF3")
			var altitude:float=99.0 if unfinished else _fields[0 if id.begins_with("AF1") else 1].altitude
			_draw_path(ends,31.0 if unfinished else 39.0,1)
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
	var atlas:=Image.create_from_data(ATLAS_SIZE.x,ATLAS_SIZE.y,false,Image.FORMAT_RG8,_paving)
	atlas.generate_mipmaps()
	_earth.set_shader_parameter("paths",ImageTexture.create_from_image(atlas))

func _draw_path(line:PackedVector2Array,width:float,channel:int):
	var radius:=0.25*width
	var brush:=Vector2.ONE*radius
	for i in range(1,line.size()):
		var a:=(line[i-1]-CORNER)*0.25-Vector2.ONE*0.5
		var b:=(line[i]-CORNER)*0.25-Vector2.ONE*0.5
		var steps:=maxi(1,ceili(a.distance_to(b)/17.0))
		var vector:=(b-a)/steps
		var inv:=1.0/maxf(vector.length_squared(),0.00001)
		for j in steps:
			var first:=(a.min(a+vector)-brush).ceil()
			var last:=(a.max(a+vector)+brush).floor()
			for z in range(maxi(0,first.y),mini(ATLAS_SIZE.y,last.y+1)):
				for x in range(maxi(0,first.x),mini(ATLAS_SIZE.x,last.x+1)):
					var p:=Vector2(x,z)-a
					var r:=(p-vector*clampf(p.dot(vector)*inv,0,1)).length()
					if r>=radius:continue
					var index:=(z*ATLAS_SIZE.x+x)*2+channel
					var strength:=1.0-r/radius if channel==0 else 1.0-smoothstep(radius-2.5,radius,r)
					_paving[index]=maxi(_paving[index],roundi(strength*255.0))
			a+=vector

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

# Diagonal from (1,0) to (0,1), identical to the two rendered triangles.
func _ground(x:float,z:float)->float:
	if x<0 or z<0 or x>=NX or z>=NZ: return SEA_FLOOR
	var i:=int(x)
	var j:=int(z)
	if not _patches.is_empty():
		var px:=i-i%PATCH
		var pz:=j-j%PATCH
		var patch:Patch=_patches.get(px+pz*PITCH)
		if patch!=null:
			var fx:=(x-px)*DETAIL
			var fz:=(z-pz)*DETAIL
			var index:=int(fx)+int(fz)*STRIDE
			var a:=fx-int(fx)
			var b:=fz-int(fz)
			if a+b<=1:
				return patch.vertices[index].y*(1.0-a-b)+patch.vertices[index+1].y*a+patch.vertices[index+STRIDE].y*b
			return patch.vertices[index+STRIDE+1].y*(a+b-1.0)+patch.vertices[index+STRIDE].y*(1.0-a)+patch.vertices[index+1].y*(1.0-b)
	return _base(x,z)

func _base(x:float,z:float)->float:
	var i:=int(x)
	var j:=int(z)
	var k:=i+j*PITCH
	var u:=x-i
	var v:=z-j
	if u+v<=1.0:
		return _grid[k]*(1.0-u-v)+_grid[k+1]*u+_grid[k+PITCH]*v
	return _grid[k+PITCH+1]*(u+v-1.0)+_grid[k+PITCH]*(1.0-u)+_grid[k+1]*(1.0-v)

func height_at(p:Vector3)->float:
	return _ground((p.x-position.x-LEFT)/CELL,(p.z-position.z-NORTH)/CELL)

func _boundary(coord:float,delta:float)->float:
	if delta>0.0: return (floorf(coord)+1.0-coord)/delta
	if delta<0.0: return (ceilf(coord)-1.0-coord)/delta
	return INF

# Walk cell edges AND diagonals. Height is linear between these events, so even
# a fast low shot can hit a ridge when both endpoints are above the ground.
func trace(a:Vector3,b:Vector3,pad:=0.0)->Array:
	if minf(a.y,b.y)>SUMMIT+pad: return []
	var x:float=(a.x-position.x-LEFT)/CELL
	var z:float=(a.z-position.z-NORTH)/CELL
	var dx:float=(b.x-a.x)/CELL
	var dz:float=(b.z-a.z)/CELL
	if maxf(x,x+dx)<0 or minf(x,x+dx)>=NX or maxf(z,z+dz)<0 or minf(z,z+dz)>=NZ: return []
	var start:=0.0
	var end:=1.0
	if dx!=0:
		start=maxf(start,((0 if dx>0 else NX)-x)/dx)
		end=minf(end,((NX if dx>0 else 0)-x)/dx)
	if dz!=0:
		start=maxf(start,((0 if dz>0 else NZ)-z)/dz)
		end=minf(end,((NZ if dz>0 else 0)-z)/dz)
	if start>end: return []
	# Skip entire 48 m sectors above the tallest vertex. Only descend into
	# the denser lattice inside sectors actually struck during this battle.
	var tx:=start+_boundary((x+dx*start)/PATCH,dx/PATCH)
	var tz:=start+_boundary((z+dz*start)/PATCH,dz/PATCH)
	var sx:=PATCH/absf(dx) if dx!=0 else INF
	var sz:=PATCH/absf(dz) if dz!=0 else INF
	while true:
		var stop:=minf(end,minf(tx,tz))
		var mid:=(start+stop)*0.5
		var px:=floori((x+dx*mid)/PATCH)*PATCH
		var pz:=floori((z+dz*mid)/PATCH)*PATCH
		var sector:=clampi(px+pz*PITCH,0,_ceilings.size()-1)
		var ceiling:=_ceilings[sector]
		if ceiling>=0 and lerpf(a.y,b.y,start if a.y<=b.y else stop)<=ceiling+pad:
			var hit:=_trace_surface(a,b,pad,x,z,dx,dz,start,stop,1.0,_patches.get(sector))
			if not hit.is_empty(): return hit
		if stop>=end: break
		if tx<=stop: tx+=sx
		if tz<=stop: tz+=sz
		start=stop
	return []

func _trace_surface(a:Vector3,b:Vector3,pad:float,x:float,z:float,dx:float,dz:float,start:float,end:float,res:float,patch:Patch=null)->Array:
	var tx:=start+_boundary((x+dx*start)*res,dx*res)
	var tz:=start+_boundary((z+dz*start)*res,dz*res)
	var td:=start+_boundary((x+z+(dx+dz)*start)*res,(dx+dz)*res)
	var sx:=1.0/absf(dx*res) if dx!=0 else INF
	var sz:=1.0/absf(dz*res) if dz!=0 else INF
	var sd:=1.0/absf((dx+dz)*res) if dx+dz!=0 else INF
	var h0:=_ground(x+dx*start,z+dz*start) if res>1 else _base(x+dx*start,z+dz*start)
	var gap0:=lerpf(a.y,b.y,start)-pad-h0
	while true:
		var stop:=minf(end,minf(tx,minf(tz,td)))
		var h1:=_ground(x+dx*stop,z+dz*stop) if res>1 else _base(x+dx*stop,z+dz*stop)
		var gap1:=lerpf(a.y,b.y,stop)-pad-h1
		# Each fine triangle lies within one original plane. Its maximum
		# departure above that plane is bounded by the highest displaced
		# vertex. Only walk 2 m cells when the ray can actually touch soil.
		if patch!=null:
			if minf(gap0,gap1)<=patch.highest_rim+0.0001:
				var strike:=_trace_surface(a,b,pad,x,z,dx,dz,start,stop,DETAIL)
				if not strike.is_empty():return strike
		elif maxf(h0,h1)>=0 and minf(gap0,gap1)<=0:
			# A wet torpedo meets the shoreline, never the submerged mesh.
			var u:= -h0/(h1-h0) if h0<0 else 0.0
			if gap0>0: u=maxf(u,gap0/(gap0-gap1))
			var height:=lerpf(h0,h1,u)
			if height>=-0.00001 and lerpf(gap0,gap1,u)<=0.00001:
				var p:=a.lerp(b,lerpf(start,stop,u))
				p.y=maxf(0,height)
				return [p]
		if stop>=end: break
		if tx<=stop: tx+=sx
		if tz<=stop: tz+=sz
		if td<=stop: td+=sd
		start=stop
		h0=h1
		gap0=gap1
	return []

func _tile(x:int,z:int):
	var verts:=PackedVector3Array()
	var normals:=PackedVector3Array()
	var region:=PackedVector2Array()
	var sectors:={}
	var n:=TILE+1
	for pz in range(z,z+TILE,PATCH):
		for px in range(x,x+TILE,PATCH):
			var idx:=PackedInt32Array()
			var highest:=SEA_FLOOR
			for j in range(pz,pz+PATCH):
				for i in range(px,px+PATCH):
					var k:=i+j*PITCH
					var peak:=maxf(maxf(_grid[k],_grid[k+1]),maxf(_grid[k+PITCH],_grid[k+PITCH+1]))
					if peak< -1.0: continue
					highest=maxf(highest,peak)
					var v:=i-x+(j-z)*n
					idx.append_array(PackedInt32Array([v,v+1,v+n,v+1,v+n+1,v+n]))
			if not idx.is_empty():
				sectors[px+pz*PITCH]=idx
				_ceilings[px+pz*PITCH]=highest+0.001
	if sectors.is_empty(): return
	for j in range(z,z+n):
		for i in range(x,x+n):
			var k:=i+j*PITCH
			verts.append(Vector3(LEFT+i*CELL,_grid[k],NORTH+j*CELL))
			var west:=_grid[k-1] if i>0 else SEA_FLOOR
			var east:=_grid[k+1] if i<NX else SEA_FLOOR
			var north:=_grid[k-PITCH] if j>0 else SEA_FLOOR
			var south:=_grid[k+PITCH] if j<NZ else SEA_FLOOR
			normals.append(Vector3(west-east,2*CELL,north-south).normalized())
			region.append(_biome[k])
	var arrays:=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=verts
	arrays[Mesh.ARRAY_NORMAL]=normals
	arrays[Mesh.ARRAY_TEX_UV]=region
	var fresh:=PackedVector2Array()
	fresh.resize(verts.size())
	arrays[Mesh.ARRAY_TEX_UV2]=fresh
	var part:=MeshInstance3D.new()
	part.material_override=_earth
	part.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
	var tile:={"node":part,"arrays":arrays,"sectors":sectors}
	_tiles[x+z*PITCH]=tile
	_reindex(tile)
	_scatter(x,z)
	_dress_ground(x,z)

func _reindex(tile:Dictionary):
	var idx:=PackedInt32Array()
	for group in tile.sectors.values(): idx.append_array(group)
	if idx.is_empty():
		tile.node.mesh=null
		return
	var mesh:=ArrayMesh.new()
	tile.arrays[Mesh.ARRAY_INDEX]=idx
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,tile.arrays)
	tile.node.mesh=mesh

# Only replace the 48 m squares touched by a blast. Their outer vertices lie
# on the original triangles, so a newly refined edge is watertight.
# All LODs retain the 2 m boundary at a shared edge. Neighbouring
# patches may switch at different times without exposing the ocean below.
func _coarse_indices(step:int)->PackedInt32Array:
	var result:=PackedInt32Array()
	for z in range(0,STEPS,step):
		for x in range(0,STEPS,step):
			var a:=z*STRIDE+x
			var b:=a+step
			var c:=b+step*STRIDE
			var d:=c-step
			if z>0 and x>0 and z+step<STEPS and x+step<STEPS:
				result.append_array(PackedInt32Array([a,b,d,b,c,d]))
				continue
			var mid:=a+(step/2)*(STRIDE+1)
			for edge in [[a,1,z==0],[b,STRIDE,x+step==STEPS],[c,-1,z+step==STEPS],[d,-STRIDE,x==0]]:
				var delta:int=edge[1] if edge[2] else edge[1]*step
				var index:int=edge[0]
				for j in (step if edge[2] else 1):
					result.append(mid)
					result.append(index)
					result.append(index+delta)
					index+=delta
	return result

func _refine(px:int,pz:int)->Patch:
	var patch:=Patch.new()
	patch.node.material_override=_earth
	patch.node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(patch.node)
	if _patch_indices.is_empty():
		_patch_lods={1.1:_coarse_indices(2),3.0:_coarse_indices(4)}
		for j in STEPS:
			for i in STEPS:
				var k:=i+j*STRIDE
				_patch_indices.append_array(PackedInt32Array([k,k+1,k+STRIDE,k+1,k+STRIDE+1,k+STRIDE]))
	for j in STRIDE:
		for i in STRIDE:
			var u:=px+float(i)/DETAIL
			var v:=pz+float(j)/DETAIL
			var k:=int(u)+int(v)*PITCH
			patch.vertices.append(Vector3(LEFT+CELL*u,_base(u,v),NORTH+CELL*v))
			var a:=_biome[k].lerp(_biome[k+1],u-int(u))
			var b:=_biome[k+PITCH].lerp(_biome[k+PITCH+1],u-int(u))
			patch.region.append(a.lerp(b,v-int(v)))
	patch.normals.resize(STRIDE*STRIDE)
	patch.scorch.resize(STRIDE*STRIDE)
	_patches[px+pz*PITCH]=patch
	return patch

func _resurface(patch:Patch,left:=0,top:=0,right:=STEPS,bottom:=STEPS):
	var e:=1.0/DETAIL
	for row in range(top,bottom+1):
		for k in range(row*STRIDE+left,row*STRIDE+right+1):
			var p:=patch.vertices[k]
			var u:float=(p.x-LEFT)/CELL
			var v:float=(p.z-NORTH)/CELL
			var col:=k%STRIDE
			var dx:=patch.vertices[k-1].y if col>0 else _ground(u-e,v)
			dx-=patch.vertices[k+1].y if col<STEPS else _ground(u+e,v)
			var dz:=patch.vertices[k-STRIDE].y if k>=STRIDE else _ground(u,v-e)
			dz-=patch.vertices[k+STRIDE].y if k<STRIDE*STEPS else _ground(u,v+e)
			patch.normals[k]=Vector3(dx,2*CELL*e,dz).normalized()
	var arrays:=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=patch.vertices
	arrays[Mesh.ARRAY_NORMAL]=patch.normals
	arrays[Mesh.ARRAY_TEX_UV]=patch.region
	arrays[Mesh.ARRAY_TEX_UV2]=patch.scorch
	arrays[Mesh.ARRAY_INDEX]=_patch_indices
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],_patch_lods)
	patch.node.mesh=mesh

func crater(p:Vector3,radius:float,depth:float):
	if radius<=0 or depth<=0 or height_at(p)<=0: return
	var centre:=Vector2(p.x-position.x,p.z-position.z)
	var r:=maxf(4.0,radius)
	var reach:=r*1.32
	var first_x:=floori((centre.x-LEFT-reach)/(CELL*PATCH))*PATCH
	var first_z:=floori((centre.y-NORTH-reach)/(CELL*PATCH))*PATCH
	var last_x:=floori((centre.x-LEFT+reach)/(CELL*PATCH))*PATCH
	var last_z:=floori((centre.y-NORTH+reach)/(CELL*PATCH))*PATCH
	var split:={}
	var changed:=[]
	for pz in range(first_z,last_z+1,PATCH):
		for px in range(first_x,last_x+1,PATCH):
			if px<0 or pz<0 or px+PATCH>=NX or pz+PATCH>=NZ: continue
			var corner:=Vector2(LEFT+px*CELL,NORTH+pz*CELL)
			if centre.distance_to(centre.clamp(corner,corner+Vector2.ONE*CELL*PATCH))>reach: continue
			var id:=px+pz*PITCH
			var patch:Patch=_patches.get(id)
			var fresh:=patch==null
			if fresh:
				var tile_id:=px-px%TILE+(pz-pz%TILE)*PITCH
				if not _tiles.has(tile_id) or not _tiles[tile_id].sectors.has(id): continue
				patch=_refine(px,pz)
				_tiles[tile_id].sectors.erase(id)
				split[tile_id]=true
			var hit:=(centre-corner)*(DETAIL/CELL)
			var extent:=reach*(DETAIL/CELL)
			var left:=maxi(0,floori(hit.x-extent))
			var top:=maxi(0,floori(hit.y-extent))
			var right:=mini(STEPS,ceili(hit.x+extent))
			var bottom:=mini(STEPS,ceili(hit.y+extent))
			for row in range(top,bottom+1):
				for k in range(row*STRIDE+left,row*STRIDE+right+1):
					var v:=patch.vertices[k]
					var t:=Vector2(v.x,v.z).distance_to(centre)/r
					if t>=1.32 or v.y<=0.10: continue
					var bowl:=1.0-smoothstep(0.36,1.00,t)
					var rim:=1.0-smoothstep(0.02,0.27,absf(t-1.0))
					var base:=_base((v.x-LEFT)/CELL,(v.z-NORTH)/CELL)
					# At the coast a deep hole fills to the water table.
					v.y=clampf(v.y+depth*(0.17*rim-bowl),0.10,base+1.6)
					patch.vertices[k]=v
					patch.highest_rim=maxf(patch.highest_rim,v.y-base)
					_ceilings[id]=maxf(_ceilings[id],v.y+0.001)
					var mark:=patch.scorch[k]
					patch.scorch[k]=Vector2(maxf(mark.x,1.0-smoothstep(0.62,1.32,t)),maxf(mark.y,rim))
			# Refresh one additional vertex outside the impact to recalculate
			# normals on both sides of a seam. Initial refinement needs all.
			if fresh:changed.append([patch,0,0,STEPS,STEPS])
			else:changed.append([patch,maxi(0,left-1),maxi(0,top-1),mini(STEPS,right+1),mini(STEPS,bottom+1)])
	for id in split:_reindex(_tiles[id])
	for batch in changed:_resurface(batch[0],batch[1],batch[2],batch[3],batch[4])
	_thin(centre,reach+2.6)

# Engineers re-grade only the runway and a feathered shoulder. Leave all
# impact scars on the neighbouring apron and other objectives intact.
func repair_strip(index:int):
	for f in _fields:
		if f.index!=index:continue
		var restore:=Vector2(f.half_width+3,f.half_length+3)
		for patch:Patch in _patches.values():
			var c:=patch.vertices[STEPS*(STRIDE+1)/2]
			var delta:=f.local(Vector2(c.x,c.z)).abs()-restore
			if maxf(delta.x,delta.y)>CELL*PATCH+8:continue
			var changed:=false
			for i in patch.vertices.size():
				var v:=patch.vertices[i]
				var outside:=f.local(Vector2(v.x,v.z)).abs()-restore
				var factor:=smoothstep(0.0,8.0,maxf(outside.x,outside.y))
				if factor>=1.0:continue
				v.y=lerpf(f.altitude,v.y,factor)
				patch.vertices[i]=v
				patch.scorch[i]*=factor
				changed=true
			if changed:_resurface(patch)
		return

# Small plants and scree have no collision. Keep a compact list per 768 m
# block, so a crater can remove nearby instances without rebuilding a mesh.
func _grass_mesh()->Mesh:
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat:=_stone.duplicate() as StandardMaterial3D
	mat.cull_mode=BaseMaterial3D.CULL_DISABLED
	st.set_material(mat)
	var dry:=Color("92804b") if _okinawa else Color("a39364")
	var leaf:=Color("606837") if _okinawa else Color("807a4c")
	for i in 16:
		var a:=i*2.39996
		var out:=Vector3(sin(a),0,cos(a))
		var side:=Vector3(-out.z,0,out.x)*(0.094+(i%3)*0.041)
		var rise:=0.43+0.14*(i%5)
		var root:=out*(0.19+0.08*(i%4))-Vector3.UP*0.19
		var top:=root+Vector3.UP*rise+out*(0.51-0.31*rise)
		var tint:=dry if i%5==1 else leaf
		st.set_normal((Vector3.UP+out*0.55).normalized())
		st.set_color(tint.darkened(0.52))
		st.add_vertex(root-side)
		st.add_vertex(root+side)
		st.set_color(tint.lightened(0.11))
		st.add_vertex(top)
	return st.commit()

func _chips_mesh()->Mesh:
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(_stone)
	var tint:=Color("796d5d") if _okinawa else Color("4a4843")
	for i in 3:
		var offset:=Vector3(i*0.51-0.5,-0.096,sin(i*3.7)*0.47)
		var size:=0.165+0.087*i
		var peak:=offset+Vector3(size*0.26,size*1.13,0)
		for j in 5:
			var a:=j*TAU/5.0
			var b:=(j+1)*TAU/5.0
			_facet(st,offset+Vector3(sin(a),0,cos(a))*size,peak,offset+Vector3(sin(b),0,cos(b))*size,tint.darkened(0.13*i))
	return st.commit()

func _dress_ground(x:int,z:int):
	var ox:=LEFT+x*CELL
	var oz:=NORTH+z*CELL
	if absf(ox+384)>3370 or oz+384>3550: return
	var rng:=RandomNumberGenerator.new()
	rng.seed=x*7291+z*1277+1031
	var grass:Array[Transform3D]=[]
	var stones:Array[Transform3D]=[]
	var field_tile:=_okinawa and oz>=-3840 and oz<=1536
	for _i in (1540 if field_tile else 690):
		var u:=ox+CELL*TILE*rng.randf()
		var v:=oz+CELL*TILE*rng.randf()
		var edge:=false
		if _near_strip(Vector2(u,v),226):continue
		if absf(u)>3370 or v>3640 or v< -4940: continue
		if field_tile:
			# Only clump tall grasses on the valley floor. The high karst
			# retains scrub and rock outcrops, independent of farm plots.
			var height:=_base((u-LEFT)/CELL,(v-NORTH)/CELL)
			edge=height>6 and height<39 and _noise.get_noise_2d(u,v)>0.42
		if not edge and rng.randf()>(0.12 if field_tile else 0.29): continue
		var rock:=rng.randf()<(0.09 if edge else (0.32 if _okinawa else 0.58))
		var count:=rng.randi_range(2,5) if edge else rng.randi_range(1,3)
		for i in count:
			var p:=Vector3(u+clampf(rng.randfn()*0.79,-3,3),0,v+clampf(rng.randfn()*0.77,-3,3))
			var a:=(p.x-LEFT)/CELL
			var b:=(p.z-NORTH)/CELL
			p.y=_base(a,b)
			if p.y<(0.28 if rock else 2.8) or (not rock and v>2529): continue
			var tilt:=Vector3(_base(a-0.125,b)-_base(a+0.125,b),6,_base(a,b-0.125)-_base(a,b+0.125)).normalized()
			if tilt.y<0.948: continue
			var scale_:=rng.randf_range(0.42,1.31) if edge or rock else rng.randf_range(0.36,0.96)
			var rot:=Basis(Quaternion(Vector3.UP,tilt))*Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*scale_)
			if rock: stones.append(Transform3D(rot,p))
			else: grass.append(Transform3D(rot,p))
	var key:=x+z*PITCH
	_plant(key,_grass,grass)
	_plant(key,_chips,stones)

func _plant(key:int,mesh:Mesh,poses:Array[Transform3D],tints:=PackedColorArray()):
	if poses.is_empty(): return
	var batch:=MultiMesh.new()
	batch.transform_format=MultiMesh.TRANSFORM_3D
	batch.mesh=mesh
	batch.use_colors=not tints.is_empty()
	batch.instance_count=poses.size()
	batch.visible_instance_count=poses.size()
	for i in poses.size():
		batch.set_instance_transform(i,poses[i])
		if batch.use_colors:batch.set_instance_color(i,tints[i])
	var node:=MultiMeshInstance3D.new()
	node.multimesh=batch
	node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_range_end=2110 if mesh==_clump else 486
	node.visibility_range_end_margin=36
	add_child(node)
	if not _ground_cover.has(key): _ground_cover[key]=[]
	_ground_cover[key].append([batch,poses])

func _thin(centre:Vector2,r:float):
	var stride:=CELL*TILE
	var border:=r+3.0
	for z in range(floori((centre.y-NORTH-border)/stride),floori((centre.y-NORTH+border)/stride)+1):
		for x in range(floori((centre.x-LEFT-border)/stride),floori((centre.x-LEFT+border)/stride)+1):
			for group in _ground_cover.get((x+z*PITCH)*TILE,[]):
				var batch:MultiMesh=group[0]
				var poses:Array[Transform3D]=group[1]
				var old:=poses.size()
				for i in range(old-1,-1,-1):
					var p:=poses[i].origin
					if centre.distance_squared_to(Vector2(p.x,p.z))>r*r: continue
					poses[i]=poses.back()
					batch.set_instance_transform(i,poses[i])
					if batch.use_colors:batch.set_instance_color(i,batch.get_instance_color(poses.size()-1))
					poses.pop_back()
				if old!=poses.size(): batch.visible_instance_count=poses.size()

# Localised blast removal is shared with grass. A shell never has to
# regenerate every boulder and shrub in its 768 m tile.
func _clump_mesh()->Mesh:
	var clumps:=SurfaceTool.new()
	clumps.begin(Mesh.PRIMITIVE_TRIANGLES)
	clumps.set_material(_stone)
	var bottom:=PackedVector3Array()
	var top:=PackedVector3Array()
	var peak:=Vector3(0.23,1.0,0)
	for j in 6:
		var a:=j*TAU/6.0
		var dir:=Vector3(cos(a),0,sin(a)*0.82)
		bottom.append(dir-Vector3.UP*0.44)
		top.append(dir*(0.67+sin(a*4)*0.13)+Vector3.UP*(0.53+0.24*cos(a*3)))
	for j in 6:
		var n:=(j+1)%6
		_facet(clumps,bottom[j],bottom[n],top[n],Color.WHITE.darkened(0.28))
		_facet(clumps,bottom[j],top[n],top[j],Color.WHITE.darkened(0.18))
		_facet(clumps,top[j],top[n],peak,Color.WHITE)
	return clumps.commit()

func _scatter(x:int,z:int):
	var rng:=RandomNumberGenerator.new()
	rng.seed=8954+x*19+z*1047
	var poses:Array[Transform3D]=[]
	var tints:=PackedColorArray()
	for _group in (94 if _okinawa else 60):
		var u:=x+rng.randf()*TILE
		var v:=z+rng.randf()*TILE
		var location:=Vector2(LEFT+u*CELL,NORTH+v*CELL)
		if _near_strip(location,235):continue
		var k:=floori(v)*PITCH+floori(u)
		if _grid[k]<0.5: continue
		var scrub:bool=rng.randf()<_biome[k].y*1.35
		var base:=Color("75723e") if scrub else Color("514e47")
		if scrub and rng.randf()<0.45: base=Color("4b5437")
		if not scrub and rng.randf()<0.37: base=Color("706153")
		var scale_:=rng.randf_range(1.5,4.1) if scrub else rng.randf_range(1.2,4.3)
		if scrub and _okinawa:
			base=Color("496538") if rng.randf()<0.53 else Color("738443")
			scale_*=1.87
		var number:=rng.randi_range(3,6) if scrub else rng.randi_range(1,3)
		for i in number:
			var q:=location+Vector2(rng.randfn(),rng.randfn())*scale_*1.42
			var gx:=(q.x-LEFT)/CELL
			var gz:=(q.y-NORTH)/CELL
			if gx<x or gz<z or gx>=x+TILE or gz>=z+TILE:continue
			var h:=_base(gx,gz)
			if h<=0: continue
			var radius:=scale_*rng.randf_range(0.56,1.3)
			var height:=radius*rng.randf_range(0.59,1.24)
			var rot:=Basis(Vector3.UP,rng.randf()*TAU)*Basis.from_scale(Vector3(radius,height,radius))
			poses.append(Transform3D(rot,Vector3(q.x,h,q.y)))
			tints.append(base.darkened(rng.randf_range(0,0.22)))
	_plant(x+z*PITCH,_clump,poses,tints)

func _facet(st:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,tint:Color):
	st.set_color(tint)
	st.set_normal((c-a).cross(b-a).normalized())
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)

const BREAKERS="""
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
uniform sampler2D grain : filter_linear_mipmap,repeat_enable;
varying vec2 world_xz;
void vertex(){world_xz=VERTEX.xz;}
void fragment(){
	vec2 drift=vec2(TIME*0.005,-TIME*0.007);
	float n=texture(grain,world_xz/398.0+drift*0.3).r;
	float chop=texture(grain,world_xz/127.0+drift).r;
	float flecks=texture(grain,world_xz.yx/34.0-drift*1.5).r;
	float foam=texture(grain,world_xz/11.0+drift*2.2).r;
	float edge=UV.x+23.0*(chop-0.5)+11.0*(flecks-0.5);
	float shoal=1.0-smoothstep(3.0,29.0+29.0*n,edge);
	float surge=0.5+0.5*cos(0.24*edge+TIME*1.5+15.0*n+12.0*chop);
	float froth=smoothstep(0.46,0.70,0.32*chop+0.31*flecks+0.22*foam+0.15*surge);
	float nearshore=1.0-smoothstep(-1.0,15.0,edge);
	vec3 aqua=mix(vec3(0.092,0.365,0.413),vec3(0.193,0.534,0.491),n);
	ALBEDO=mix(aqua,vec3(0.857,0.906,0.867),clamp(froth+nearshore*0.22,0.0,1.0));
	ALPHA=(0.31+0.58*froth+0.08*nearshore)*shoal*smoothstep(-3.0,0.4,UV.x);
}
"""

func _coast():
	var surf:=SurfaceTool.new()
	surf.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shader:=Shader.new()
	shader.code=BREAKERS
	var breaker:=ShaderMaterial.new()
	breaker.shader=shader
	breaker.set_shader_parameter("grain",_grain)
	surf.set_material(breaker)
	# Follow every segment, including the re-entrant shoreline around the
	# neck of Suribachi. Project the foam back to the actual zero crossing.
	var path:=PackedVector2Array()
	var a:=_shoreline[-1]
	for b:Vector2 in _shoreline:
		var count:=maxi(1,ceili(a.distance_to(b)/34.0))
		for s in count:path.append(a.lerp(b,float(s)/count))
		a=b
	for i in path.size()+1:
		var u:=i%path.size()
		var tangent:=(path[(u+1)%path.size()]-path[u-1]).normalized()
		var ray:=Vector2(tangent.y,-tangent.x)
		var lo:= -48.0
		var hi:=48.0
		for j in 14:
			var mid:=(lo+hi)*0.5
			var uv:=(path[u]+ray*mid-CORNER)/CELL
			if _base(uv.x,uv.y)>0:lo=mid
			else:hi=mid
		var beach:=path[u]+ray*(lo+hi)*0.5
		var base:=Vector3(beach.x,0,beach.y)
		outline.append(base+position)
		for shift in [-4.0,72.0]:
			surf.set_uv(Vector2(shift,0))
			surf.set_normal(Vector3.UP)
			surf.add_vertex(base+Vector3(ray.x,0,ray.y)*shift+Vector3.UP*0.17)
		if i>0:
			var k:=i*2
			for v in [k-2,k-1,k,k,k-1,k+1]: surf.add_index(v)
	var margin:=MeshInstance3D.new()
	margin.name="Breakers"
	margin.mesh=surf.commit()
	margin.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(margin)

# One metre-space mask, shared by every tile and refined crater. Grounding
# wears down the vegetation under structures. These marks remain visible
# after the walls collapse, just as the access roads do.
func dress_battlefield(zones:Array,sites:Array):
	var wear:=Image.create(1920,2304,false,Image.FORMAT_L8)
	wear.fill(Color.BLACK)
	var sheet:=Rect2i(0,0,1920,2304)
	var footprints:Array[Rect2]=[]
	for site in sites:
		var bounds:AABB=site.bounds
		var midpoint:=bounds.get_center()-position
		var corner:=bounds.position
		footprints.append(Rect2(corner.x,corner.z,bounds.size.x,bounds.size.z))
		var centre:=Vector2i(roundi((midpoint.x-LEFT)*0.25),roundi((midpoint.z-NORTH)*0.25))
		var dx:=maxi(1,ceili(bounds.size.x*0.125))
		var dz:=maxi(1,ceili(bounds.size.z*0.125))
		var edge:=Rect2i(centre-Vector2i(dx,dz),Vector2i(dx,dz)*2)
		wear.fill_rect(edge.grow(2).intersection(sheet),Color(0.17,0.17,0.17))
		wear.fill_rect(edge.grow(1).intersection(sheet),Color(0.41,0.41,0.41))
		wear.fill_rect(edge.intersection(sheet),Color(0.94,0.94,0.94))
	wear.generate_mipmaps()
	_earth.set_shader_parameter("earthworks",ImageTexture.create_from_image(wear))
	# Old naval impacts at the flanks are real holes. Do not disturb the
	# landing corridors, tactical assembly points, or the runway grade.
	var random:=RandomNumberGenerator.new()
	random.seed=245962
	for i in zones.size():
		if i==_fields[0].index or i==_fields[1].index:continue
		for side:float in [-1.0,1.0]:
			for loc in [Vector2(56,152),Vector2(145,-76),Vector2(216,-185),Vector2(11,211),Vector2(279,-148)]:
				var p:Vector3=zones[i]+Vector3(side*(loc.x+random.randf_range(-3,3)),0,loc.y+random.randf_range(-15,15))
				if _near_strip(Vector2(p.x-position.x,p.z-position.z),100):continue
				var radius:=random.randf_range(5.0,11.0)
				var depth:=random.randf_range(1.0,2.1)
				# These impacts predate construction. Never remove ground under
				# a standing wall without also running live structural damage.
				var blast:=Rect2(Vector2(p.x,p.z),Vector2.ZERO).grow(1.32*radius+2)
				var blocked:=false
				for footprint:Rect2 in footprints:
					if blast.intersects(footprint):
						blocked=true
						break
				if not blocked:crater(p,radius,depth)
	_paving.clear()
