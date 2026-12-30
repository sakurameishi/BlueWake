extends Node3D
## Island coordinates are local to the map. All public queries use simulation
## coordinates, so the camera's floating origin never moves the collision grid.
const TERRAIN=preload("res://island.gdshader")
# Preserve the original tile count over nine times the area. Air strikes
# replace only intersected patches with 2 m triangles, including collision.
const MAP_SCALE:=3.0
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
const CONE:=Vector2(-1680,1755)
const STRIP_X:=320.0
const STRIP_ALT:=26.0
const STRIP_HALF:=Vector2(36,630)
const IWO_EDGE:=[
	Vector2(0,960),Vector2(163,956),Vector2(305,948),Vector2(408,862),
	Vector2(544,790),Vector2(630,714),Vector2(743,501),Vector2(904,333),
	Vector2(980,182),Vector2(979,11),Vector2(1045,-151),Vector2(966,-349),
	Vector2(941,-540),Vector2(980,-825),Vector2(834,-1030),Vector2(750,-1101),
	Vector2(678,-1258),Vector2(514,-1370),Vector2(307,-1448),Vector2(174,-1498),
	Vector2(67,-1467),Vector2(-89,-1510),Vector2(-297,-1439),Vector2(-457,-1285),
	Vector2(-611,-1240),Vector2(-819,-1131),Vector2(-934,-946),Vector2(-881,-756),
	Vector2(-943,-640),Vector2(-987,-507),Vector2(-913,-336),Vector2(-835,-109),
	Vector2(-775,24),Vector2(-769,224),Vector2(-844,430),Vector2(-947,569),
	Vector2(-954,704),Vector2(-923,798),Vector2(-828,924),Vector2(-717,1010),
	Vector2(-598,1050),Vector2(-417,1016),Vector2(-269,969),Vector2(-160,953)
]
const OKINAWA_EDGE:=[
	Vector2(0,960),Vector2(144,977),Vector2(318,941),Vector2(469,980),
	Vector2(592,944),Vector2(751,1044),Vector2(902,965),Vector2(948,863),
	Vector2(874,710),Vector2(963,551),Vector2(924,414),Vector2(844,328),
	Vector2(963,182),Vector2(1067,131),Vector2(1064,-62),Vector2(1133,-188),
	Vector2(1104,-376),Vector2(1006,-423),Vector2(999,-594),Vector2(1096,-710),
	Vector2(1112,-978),Vector2(1011,-1276),Vector2(775,-1330),Vector2(618,-1503),
	Vector2(281,-1539),Vector2(90,-1470),Vector2(-115,-1559),Vector2(-373,-1488),
	Vector2(-544,-1289),Vector2(-708,-1293),Vector2(-906,-1358),Vector2(-1048,-1219),
	Vector2(-1035,-990),Vector2(-928,-780),Vector2(-1108,-634),Vector2(-1079,-431),
	Vector2(-1131,-192),Vector2(-1080,26),Vector2(-1018,118),Vector2(-907,143),
	Vector2(-843,293),Vector2(-945,433),Vector2(-1004,610),Vector2(-915,733),
	Vector2(-907,959),Vector2(-767,1041),Vector2(-643,1024),Vector2(-575,951),
	Vector2(-441,914),Vector2(-352,965),Vector2(-212,957),Vector2(-106,971)
]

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
var _radius:=PackedFloat32Array()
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
	_make_radius(OKINAWA_EDGE if _okinawa else IWO_EDGE)
	_grid.resize(PITCH*(NZ+1))
	_biome.resize(_grid.size())
	_ceilings.resize(_grid.size())
	_ceilings.fill(SEA_FLOOR)
	for j in NZ+1:
		var z:=NORTH+j*CELL
		for i in NX+1:
			var x:=LEFT+i*CELL
			var k:=j*PITCH+i
			if _okinawa: _sample_okinawa(x/MAP_SCALE,z/MAP_SCALE,k)
			else: _sample_iwo(x/MAP_SCALE,z/MAP_SCALE,k)
			if _grid[k]>0:
				_biome[k].x*=MAP_SCALE
				if absf(x-STRIP_X)<525.0:_grade_field(x,z,k)
	for z in range(0,NZ,TILE):
		for x in range(0,NX,TILE):
			_tile(x,z)
	_coast()

# Cut the runway into the valley. Beyond the paved overrun, continue
# blending the two departure corridors into the natural ground.
func _grade_field(x:float,z:float,k:int):
	var side:=absf(x-STRIP_X)
	var along:=absf(z)
	var apron:float=(1.0-smoothstep(234,452,side))*(1.0-smoothstep(705,1060,along))
	var clear:float=1.0-smoothstep(119,245,side)
	var ceiling:=STRIP_ALT+maxf(0,along-690)*0.051
	var grade:=lerpf(_grid[k],minf(_grid[k],ceiling),clear)
	_grid[k]=lerpf(grade,STRIP_ALT,apron)
	_biome[k].y*=1.0-apron

# Interpolate the hand drawn coastline once, then look it up by bearing.
func _make_radius(points:Array):
	_radius.resize(1025)
	var segment:=0
	for i in 1024:
		var a:=TAU*i/1024.0
		var next:=points.size()
		while segment+1<points.size():
			var b:Vector2=points[segment+1]
			if fposmod(atan2(b.x,b.y),TAU)>a:
				next=segment+1
				break
			segment+=1
		var p:Vector2=points[segment]
		var q:Vector2=points[next%points.size()]
		var dir:=Vector2(sin(a),cos(a))
		_radius[i]=p.cross(q-p)/dir.cross(q-p)
	_radius[1024]=_radius[0]

func _edge(x:float,z:float)->float:
	var t:=fposmod(atan2(x,z),TAU)*(1024.0/TAU)
	var i:=mini(1023,int(t))
	return lerpf(_radius[i],_radius[i+1],t-i)-sqrt(x*x+z*z)

func _sample_iwo(x:float,z:float,k:int):
	var d:=_edge(x,z)
	if d< -100:
		_grid[k]=SEA_FLOOR
		return
	var flank:=smoothstep(255,560,absf(x))
	var ash:=_noise.get_noise_2d(x,z)
	var rock:=_noise.get_noise_2d(x*3.5+86,z*3.5)
	var beach:float=(1.0-flank)*smoothstep(460,830,z)
	d+=(ash*52+rock*19)*(1.0-0.86*beach)
	_biome[k]=Vector2(d,0)
	if d<=0:
		_grid[k]=maxf(SEA_FLOOR,d*0.13)
		return
	# Successive low ash benches give way to broken high country.
	# Keep the eastern foot of Suribachi passable for armour.
	var ramp:=z+ash*21+rock*6
	var h:=5.6+smoothstep(-835,-760,-ramp)*3.1+smoothstep(-694,-659,-ramp)*4.6
	h+=smoothstep(-530,-492,-ramp)*4.1+smoothstep(-420,-190,-ramp)*8.6
	var high:=smoothstep(359,1070,-z+ash*73)
	h+=high*(51+ash*33+rock*12)+flank*(17+ash*20+rock*13)
	h+=flank*(18+15*ash)*smoothstep(-130,570,-z)
	h+=ash*2.7+rock*1.1
	var apron:=smoothstep(0,150+flank*97,d)
	h=maxf(0.35,h)*apron+minf(d*0.041,2.1)*(1.0-apron)
	# Eroded asymmetric cone, steep fluted walls and a recessed summit caldera.
	var dx:=x-CONE.x/MAP_SCALE
	var dz:=z-CONE.y/MAP_SCALE
	var radius:=sqrt(dx*dx*0.92+dz*dz*1.12)
	var vent:float=1.0-smoothstep(270,423,radius)
	if vent>0:
		var theta:=atan2(dz,dx)
		var ribs:=_noise.get_noise_2d(sin(theta)*410+radius*0.39,cos(theta)*410)
		var r:=radius+11*rock+6.0*sin(theta*3.0)+5.0*cos(theta*5.0)
		var crown:=smoothstep(24,87,r)
		var relief:float=1.0-smoothstep(61,362,r+23*ribs)
		var cone:=11+relief*(83+crown*(61+8*sin(theta*2)+11*ribs+8*rock))
		cone+=relief*(1.0-relief)*4*(14*rock+12*ribs)
		h=lerpf(h,maxf(h,cone*1.19*smoothstep(0,66,d)),vent*smoothstep(228,349,-x))
	var cover:=smoothstep(-0.49,0.52,ash+rock*0.34+0.12*high)
	cover*=smoothstep(62,202,d)*(1.0-vent*0.85)
	_grid[k]=h
	_biome[k]=Vector2(d,cover)

func _sample_okinawa(x:float,z:float,k:int):
	var d:=_edge(x,z)
	if d< -100:
		_grid[k]=SEA_FLOOR
		return
	var flank:=smoothstep(230,630,absf(x))
	var ridge:=_noise.get_noise_2d(x,z)
	var stone:=_noise.get_noise_2d(x*3.1,z*3.1+145)
	var landing:=smoothstep(690,855,z)*(1.0-flank)
	d+=(ridge*43+stone*21)*(1.0-0.84*landing)
	_biome[k]=Vector2(d,0)
	if d<=0:
		_grid[k]=maxf(SEA_FLOOR,d*0.16)
		return
	# The road from the beach winds between cultivated limestone benches.
	# An elongated, steep-edged ridge overlooks the whole central valley.
	var bend:=z+sin(x*0.009)*23+ridge*(21+flank*97)
	var inland:=smoothstep(144,483,-bend)
	var wall:=smoothstep(317,447,-bend)
	var h:=7.4+6.6*smoothstep(-819,-721,-bend)+11.0*smoothstep(-481,-311,-bend)
	h+=7.0*smoothstep(-259,-190,-bend)+6.0*smoothstep(65,140,-bend)
	h+=inland*14+wall*36+smoothstep(645,798,-bend)*19
	h+=flank*(19+ridge*39+stone*15+11.0*sin(x*0.011+z*0.004))
	h+=ridge*5+stone*1.6+smoothstep(598,973,-bend)*(ridge*36+stone*11)
	var village:float=1.0-smoothstep(90,178,Vector2(x+90,z-600).length())
	var fields:float=1.0-smoothstep(110,223,Vector2(x-120,z-50).length())
	var fortress:float=1.0-smoothstep(81,147,Vector2(x+30,z+510).length())
	h=lerpf(lerpf(lerpf(h,14,village),32,fields),88,fortress)
	var ramp:=smoothstep(0,178+flank*72,d)
	var cover:=smoothstep(-0.74,0.3,ridge+stone*0.3)
	cover*=smoothstep(32,120,d)*(1.0-0.75*maxf(village,fields))
	_grid[k]=maxf(1.0,h)*ramp+minf(d*0.057,2.4)*(1.0-ramp)
	_biome[k]=Vector2(d,cover)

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
func repair_strip():
	var restore:=STRIP_HALF+Vector2(3,3)
	for patch:Patch in _patches.values():
		var origin:Vector3=patch.vertices[0]
		if absf(origin.x-STRIP_X)>restore.x+CELL*PATCH+8 or absf(origin.z)>restore.y+CELL*PATCH+8:continue
		var changed:=false
		for i in patch.vertices.size():
			var v:=patch.vertices[i]
			var outside:=Vector2(absf(v.x-STRIP_X),absf(v.z))-restore
			var factor:=smoothstep(0.0,8.0,maxf(outside.x,outside.y))
			if factor>=1.0:continue
			v.y=lerpf(STRIP_ALT,v.y,factor)
			patch.vertices[i]=v
			patch.scorch[i]*=factor
			changed=true
		if changed:_resurface(patch)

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
	if absf(ox+384)>2440 or absf(oz+384)>3380: return
	var rng:=RandomNumberGenerator.new()
	rng.seed=x*7291+z*1277+1031
	var grass:Array[Transform3D]=[]
	var stones:Array[Transform3D]=[]
	var field_tile:=_okinawa and oz>=-1536 and oz<=1536
	for _i in (1540 if field_tile else 690):
		var u:=ox+CELL*TILE*rng.randf()
		var v:=oz+CELL*TILE*rng.randf()
		var edge:=false
		if absf(u-STRIP_X)<226 and absf(v)<680:continue
		if absf(u)>2510 or v>2950 or v< -3450: continue
		if _okinawa:
			# Soil ridges and field margins share the shader's crop grid.
			if v> -804 and v<1980:
				var gx:=fposmod(u+0.24*v+4.7*sin(v*0.014),86.0)
				var gz:=fposmod(v-0.19*u+5.2*sin(u*0.018),63.0)
				var lane:=minf(minf(gx,86-gx),minf(gz,63-gz))
				if lane<0.92: continue
				edge=lane<3.41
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
		if absf(location.x-STRIP_X)<235 and absf(location.y)<719:continue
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
	float n=texture(grain,world_xz/170.0).r;
	float grit=texture(grain,world_xz/41.0+vec2(TIME*0.004,0.0)).r;
	float shoal=1.0-smoothstep(12.0,52.0+n*19.0,UV.x);
	float phase=UV.x+TIME*1.32+n*9.5+grit*3.1;
	float surge=0.5+0.5*cos(phase*0.49);
	float wave=smoothstep(0.70,1.0,surge*0.68+grit*0.59);
	float froth=clamp(wave+(1.0-smoothstep(0.0,7.0,UV.x))*grit,0.0,1.0);
	vec3 aqua=mix(vec3(0.11,0.51,0.52),vec3(0.24,0.64,0.61),n);
	ALBEDO=mix(aqua,vec3(0.89,0.93,0.88),froth);
	ALPHA=(0.26+0.61*froth)*shoal*smoothstep(-3.0,0.5,UV.x);
}
"""

func _coast():
	const COUNT=512
	var surf:=SurfaceTool.new()
	surf.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shader:=Shader.new()
	shader.code=BREAKERS
	var breaker:=ShaderMaterial.new()
	breaker.shader=shader
	breaker.set_shader_parameter("grain",_grain)
	surf.set_material(breaker)
	for i in COUNT+1:
		var a:=TAU*i/COUNT
		var ray:=Vector3(sin(a),0,cos(a))
		var lo:=0.0
		var hi:=1800.0*MAP_SCALE
		for j in 17:
			var r:=(lo+hi)*0.5
			if height_at(position+ray*r)>0: lo=r
			else: hi=r
		var base:=ray*lo
		outline.append(base+position)
		for shift in [-4.0,72.0]:
			surf.set_uv(Vector2(shift,0))
			surf.set_normal(Vector3.UP)
			surf.add_vertex(base+ray*shift+Vector3.UP*0.17)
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
	for site in sites:
		var bounds:AABB=site.bounds
		var midpoint:=bounds.get_center()-position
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
		if i==4:continue
		for side:float in [-1.0,1.0]:
			for loc in [Vector2(56,152),Vector2(145,-76),Vector2(216,-185),Vector2(11,211),Vector2(279,-148)]:
				var p:Vector3=zones[i]+Vector3(side*(loc.x+random.randf_range(-3,3)),0,loc.y+random.randf_range(-15,15))
				if absf(p.x-position.x-STRIP_X)<100:continue
				crater(p,random.randf_range(5.0,11.0),random.randf_range(1.0,2.1))
