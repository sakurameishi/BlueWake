extends Node3D
## World-space transient effects. Four instanced sprite batches are shared by
## all explosions, trails, hits and sea impacts, including concurrent salvos.

enum { SMOKE, GLOW, WAKE, RING }
# One bounded pool for simultaneous batteries, long torpedo runs and fires.
const CAP := 720
const WHITE := Color("e7f7ef")
const FIRE := Color("ff8425")
const HOT := Color("fff3b8")
const ASH := Color("434449")
static var _maps: Array = []
static var _shots: Dictionary = {}
static var _trails: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _particles: Array = []
var economy:=false
var _high:=false
var _simple:Material
var _billows:ShaderMaterial
var _flash:OmniLight3D
var _eye:=Vector3.ZERO
var _flash_life:=0.0
var _batches: Array[MultiMesh] = []
var _wakes: Array[MeshInstance3D] = []
var _aa_batches:Array[MultiMesh]=[]
var _aa_tracks:Array[TracerPath]=[]
const AA_CAP:=256

# A pair of delayed streaks shares the actual round's cleared trajectory.
# Keep only its resolved head position, including the last clipped segment.
class TracerPath:
	var head:MeshInstance3D
	var muzzle:Vector3
	var axis:Vector3
	var frame:Basis
	var speed:float
	var light:bool
	var side:int
	var distance:=0.0
	var overrun:=0.0

class Puff:
	var station:Variant=null
	var kind: int
	var position: Vector3
	var velocity: Vector3
	var gravity: float
	var age: float = 0
	var duration: float
	var size: Vector2
	var growth: float
	var color: Color
	var rotation: float
	var spin: float

func _ready() -> void:
	_ensure()

func _ensure() -> void:
	if not _batches.is_empty():
		return
	if _maps.is_empty():
		_bake_textures()
	for i in 4:
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE
		quad.material = _material(_maps[i],i==GLOW)
		quad.material.render_priority = 2 if i==GLOW else 0
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.mesh = quad
		batch.instance_count = CAP
		batch.visible_instance_count = 0
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		_batches.append(batch)
	_simple=_batches[SMOKE].mesh.material

func quality(high:bool):
	_ensure()
	_high=high
	if high and _billows==null:
		_billows=ShaderMaterial.new()
		_billows.shader=preload("res://billows.gdshader")
		_billows.set_shader_parameter("puff",_maps[SMOKE])
		_billows.set_shader_parameter("curl",_maps[4])
		# One unshadowed light for the nearest blast, regardless of how
		# many rounds are passing through the particle pool.
		_flash=OmniLight3D.new()
		_flash.light_color=Color("ff9c48")
		_flash.omni_attenuation=0.65
		_flash.shadow_enabled=false
		_flash.hide()
		add_child(_flash)
	_batches[SMOKE].mesh.material=_billows if high else _simple
	if not high and _flash!=null:
		_flash_life=0.0
		_flash.hide()

func _illuminate(pos:Vector3,size:float):
	if not _high or economy or size<1.0:return
	var distance:=_eye.distance_squared_to(pos)
	if distance>360000.0:return
	if _flash_life>0.095 and distance>_eye.distance_squared_to(_flash.position):return
	_flash.position=pos+Vector3.UP*minf(2.7,size*0.27)
	_flash.omni_range=clampf(size*3.4,5.0,36.0)
	_flash_life=0.21
	_flash.light_energy=4.0
	_flash.show()

func _material(texture: Texture2D, additive: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.albedo_texture = texture
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	if additive:
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return mat

func _bake_textures() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 348
	noise.frequency = 0.069
	noise.fractal_octaves = 4
	noise.fractal_gain = 0.56
	var images: Array[Image] = []
	for i in 5:
		images.append(Image.create(128,128,false,Image.FORMAT_RGBA8))
	for y in 128:
		for x in 128:
			var p := (Vector2(x,y) - Vector2(63.5,63.5))/63.5
			var r := p.length()
			var low := noise.get_noise_2d(x,y)
			var high := noise.get_noise_2d(x*2.7,y*2.7)
			var grain := 0.68 + 0.37*low + 0.25*high
			var edge := smoothstep(0.96,0.29,r+low*0.27)
			var shade := 0.86+low*0.26-p.y*0.18
			var smoke := Color(shade,shade,shade,edge*minf(1,grain+0.18))
			var glow := Color(1,1,1,pow(maxf(0,1-r),2.21)*1.26)
			var foam_ := Color(0.9,0.97,1.0,smoothstep(0.93,0.31,r+low*0.19)*grain)
			var ring := Color(0.78,0.92,0.99,smoothstep(0.16,0.012,absf(r-0.76+high*0.053))*grain)
			images[SMOKE].set_pixel(x,y,smoke)
			images[GLOW].set_pixel(x,y,glow)
			images[WAKE].set_pixel(x,y,foam_)
			images[RING].set_pixel(x,y,ring)
			# Tile the foam by crossfading samples near the scrolling seams.
			var sx := smoothstep(88,127,x)
			var sy := smoothstep(88,127,y)
			var a := lerpf(low,noise.get_noise_2d(x-127,y),sx)
			var b := lerpf(noise.get_noise_2d(x,y-127),noise.get_noise_2d(x-127,y-127),sx)
			var cell := lerpf(a,b,sy)
			images[4].set_pixel(x,y,Color(0.94,1,1,clampf(0.31+absf(cell)*0.76+high*0.47,0.06,0.98)))
	for img in images:
		img.generate_mipmaps()
		_maps.append(ImageTexture.create_from_image(img))

func _emit(kind: int, pos: Vector3, v: Vector3, size: Vector2, life: float, color: Color, growth: float, gravity := 0.0, angle := 0.0, spin := 0.0) -> void:
	if _particles.size() >= CAP:
		_particles.pop_front()
	var p := Puff.new()
	p.kind = kind
	p.position = pos
	p.velocity = v
	p.size = size
	p.duration = life
	p.color = color
	p.growth = growth
	p.gravity = gravity
	p.rotation = angle
	p.spin = spin
	_particles.append(p)

func _scatter() -> Vector3:
	return Vector3(_rng.randf_range(-1,1), _rng.randf_range(-0.51,1), _rng.randf_range(-1,1))

# Hold a reference only for the short luminous phase. Both local guns
# and network replicas update these simulation coordinates as they move.
func station_flash(s:Dictionary):
	var scale:=0.44 if s.caliber>=12.0 else 0.29
	_emit(GLOW,s.muzzle,Vector3.ZERO,Vector2.ONE*scale*3.6,0.067,FIRE,0.35)
	_particles.back().station=s
	_emit(GLOW,s.muzzle,Vector3.ZERO,Vector2(6.2,1.1)*scale,0.046,HOT,0.16,0.0,_rng.randf_range(-0.28,0.28))
	_particles.back().station=s

func flash(pos: Vector3, size: float) -> void:
	_illuminate(pos,size)
	_emit(GLOW,pos,Vector3.ZERO,Vector2.ONE*size*4.29,0.16,FIRE,0.69)
	_emit(GLOW,pos,Vector3.ZERO,Vector2.ONE*size*2.42,0.119,HOT,0.2)
	_emit(GLOW,pos,Vector3.ZERO,Vector2(8.82,0.72)*size,0.09,HOT,0.24,0.0,_rng.randf_range(-0.32,0.32))

func _battery_scale(kind: String) -> float:
	return 1.0 if kind=="battleship" else (0.69 if kind=="cruiser" else 0.46)

func broadside(source: Vector3, direction: Vector3, kind: String) -> void:
	var scale_ := _battery_scale(kind)
	_illuminate(source,7.2*scale_)
	var axis := direction.normalized()
	var lateral := axis.cross(Vector3.UP).normalized()
	# The hot jet grows down the bore line. Gas rolls out to both sides,
	# then the cooler smoke rises and blows clear of the departing ship.
	for i in 3:
		var point := source+axis*(1.2+4.2*i)*scale_
		var v := axis*(32.0+12.0*i)*scale_
		_emit(GLOW,point,v,Vector2.ONE*(29.0-2.0*i)*scale_,0.24-i*0.026,FIRE,0.87)
		_emit(GLOW,point,v,Vector2.ONE*(17.0-2.0*i)*scale_,0.13,HOT,0.33)
	for side: float in [-1.0,1.0]:
		for j in 3:
			var offset := axis*(3.0+4.4*j)+lateral*side*(2.1+j)
			var p := source+(offset+_scatter()*1.5)*scale_
			var wind := Vector3(1.9,2.7,0.7)+scale_*(axis*3.0+lateral*side*2.5+_scatter()*1.4)
			var soot := Color("655e56c9") if j==0 else Color("aba497a3")
			_emit(SMOKE,p,wind,Vector2.ONE*(9.7+2.5*j)*scale_,_rng.randf_range(3.1,4.6),soot,1.64,0,_rng.randf()*TAU,side*0.47)
	# The blast briefly scours a widening patch of sea below the muzzle.
	var wash := source+axis*18*scale_
	wash.y = 0.49
	_emit(RING,wash,Vector3(axis.x,0,axis.z)*6,Vector2.ONE*13*scale_,1.25,Color("d7eef8ae"),2.9)

func shell_splash(point: Vector3, kind: String) -> void:
	var size := _battery_scale(kind)
	var surf := Vector3(point.x,0.46,point.z)
	var spray := Color("e1f5ffcf")
	_emit(WAKE,surf,Vector3.ZERO,Vector2.ONE*11*size,4.8,WHITE,1.52)
	_emit(RING,surf,Vector3.ZERO,Vector2.ONE*8*size,5.4,WHITE,5.37)
	# A heavy shell throws a tall centre column above a wider spray skirt.
	# Keep the base down at sea level while the crown breaks up and falls.
	for i in 6:
		var radial := Vector3.FORWARD.rotated(Vector3.UP,TAU*i/6.0)
		var rise := _rng.randf_range(21.0,25.5)*sqrt(size)
		var vel := (Vector3.UP*rise+radial*_rng.randf_range(0.5,2.1)*size)
		_emit(SMOKE,surf+radial*0.55,vel,Vector2(5.3,16.0)*size,rise*0.196,spray,0.41,9.81,_rng.randf_range(-0.21,0.21))
		var fan := (Vector3.UP*_rng.randf_range(9.6,14.2)+radial*_rng.randf_range(2.5,6.4))*sqrt(size)
		_emit(SMOKE,surf,fan,Vector2(5.8,11.3)*size,fan.y*0.19,WHITE,0.36,9.81,_rng.randf_range(-0.42,0.42))

func fish_launch(point: Vector3, direction: Vector3) -> void:
	var course := Vector3(direction.x,0,direction.z).normalized()
	var surf := Vector3(point.x,0.45,point.z)
	for i in 5:
		var v := course*_rng.randf_range(3.1,9.5)+Vector3.UP*_rng.randf_range(3.5,6.9)+_scatter()*1.4
		_emit(SMOKE,surf,v,Vector2(1.9,3.9),1.22,WHITE,0.52,9.81,_rng.randf_range(-0.62,0.62))
	_emit(RING,surf,course*2.6,Vector2.ONE*4.5,1.96,WHITE,1.89)
	_emit(WAKE,surf,course*1.5,Vector2.ONE*5.0,2.8,WHITE,0.82)

func fish_wake(point: Vector3, velocity: Vector3) -> void:
	# Overlapping slivers of propeller wash lie flat in world space.
	var p := Vector3(point.x,0.45,point.z)
	var angle := atan2(-velocity.x,-velocity.z)
	var length := maxf(5.8,velocity.length()*0.21)
	_emit(WAKE,p,Vector3.ZERO,Vector2(1.75,length),1.95,WHITE,0.95,0,angle)

func smoke(pos: Vector3, size: float, burning: bool, light: bool=false) -> void:
	var tone := ASH.darkened(_rng.randf_range(0.0,0.36)) if burning else Color("6b7378")
	if light:
		tone = Color("d8e0df")
	tone.a = 0.44 if light else 0.89
	var wind := Vector3(1.36,1.09+size*0.63,0.59)+_scatter()*0.47
	var ttl := _rng.randf_range(3.1,5.8) if not light else 1.31
	_emit(SMOKE,pos,wind,Vector2.ONE*size*1.89,ttl,tone,2.31,0.0,_rng.randf()*TAU,_rng.randf_range(-0.57,0.57))
	if burning:
		for i in 2:
			var v := wind+_scatter()*size*0.5
			var p := pos+_scatter()*size*0.32
			_emit(GLOW,p,v,Vector2(1.72,3.76)*size,_rng.randf_range(0.34,0.89),FIRE,-0.42,0.0,_rng.randf_range(-0.39,0.39))
			_emit(GLOW,p,v,Vector2(1.42,1.93)*size,0.42,HOT,-0.6)

# A fast wreck travels several metres between the old stationary fire puffs.
# Fill the path with soot, but keep the very short hot core moving with it.
func falling_trail(pos:Vector3, velocity:Vector3, dt:float, close:bool) -> void:
	var travel:=velocity*dt
	var count:=clampi(ceili(travel.length()/(1.95 if close else 4.0)),1,4)
	for i in count:
		var p:=pos-travel*float(i)/count
		var wind:=Vector3(1.5,2.1,0.6)+_scatter()*1.5
		var soot:=ASH.darkened(_rng.randf_range(0.1,0.5))
		soot.a=0.73
		var size:=_rng.randf_range(3.0,4.1) if close else 5.8
		_emit(SMOKE,p,wind,Vector2.ONE*size,_rng.randf_range(1.35,1.92),soot,1.8,0.0,_rng.randf()*TAU,_rng.randf_range(-1.5,1.5))
	if close:
		var drift:=velocity*0.48
		var source:=pos-drift*dt+_scatter()*0.19
		_emit(GLOW,source,drift,Vector2.ONE*_rng.randf_range(2.4,3.6),0.102,Color("ff6618"),-0.33)
		_emit(GLOW,source,drift,Vector2.ONE*1.55,0.065,HOT,-0.53)

# The wreckage system supplies the fireball, fragments and sparks. A single
# brief flash and a rolling smoke cloud leave the interior of the blast visible.
func deck_blast(pos:Vector3, velocity:Vector3, scale_:float) -> void:
	var centre:=pos+Vector3.UP*3.2*scale_
	_illuminate(centre,6.0*scale_)
	_emit(GLOW,centre,velocity,Vector2(23,8)*scale_,0.19,HOT,0.62)
	_emit(GLOW,centre,velocity,Vector2.ONE*11.0*scale_,0.30,FIRE,0.47)
	for i in 12:
		var dir:=_scatter()
		var wind:=velocity*0.82+dir*5.1+Vector3.UP*4.3
		var p:=centre+Vector3(dir.x,absf(dir.y),dir.z)*3.5*scale_
		_emit(SMOKE,p,wind,Vector2.ONE*_rng.randf_range(4.7,7.4)*scale_,_rng.randf_range(2.2,3.7),ASH,1.47,0.0,_rng.randf()*TAU,_rng.randf_range(-0.91,0.91))

func deck_smoke(pos:Vector3, velocity:Vector3, size:float) -> void:
	var wind:=velocity*0.57+Vector3(1.65,3.85,0.48)+_scatter()*1.45
	var soot:=ASH.darkened(_rng.randf_range(0.08,0.51))
	_emit(SMOKE,pos+Vector3.UP*size*0.62,wind,Vector2.ONE*size,4.8,soot,1.95,0.0,_rng.randf()*TAU,_rng.randf_range(-0.78,0.78))

# Fan the spray downrange. Each column grows from the surface, then breaks
# up and falls back into the foam instead of climbing as one opaque pillar.
func water_impact(pos:Vector3, course:Vector3, size:float) -> void:
	var froth:=Color(0.84,0.97,1.0,0.82)
	# A denser inboard curtain connects the falling water to its footprint.
	for i in 12:
		var side:=Vector3.FORWARD.rotated(Vector3.UP,TAU*i/12.0)
		var rise:=_rng.randf_range(10.5,15.6)
		var v:=(side*_rng.randf_range(0.9,4.7)+course*2.85+Vector3.UP*rise)*sqrt(size)
		var dims:=Vector2(_rng.randf_range(3.4,5.6),_rng.randf_range(8.6,12.2))*size
		_emit(SMOKE,pos+side,v,dims,2.56,froth,0.23,9.81,_rng.randf_range(-0.31,0.31))
	for i in 18:
		var radial:=Vector3.FORWARD.rotated(Vector3.UP,TAU*i/18.0)
		var speed:=_rng.randf_range(3.4,10.0)
		var up:=_rng.randf_range(16.2,20.5)-speed*0.65
		var v:=(radial*speed+course*3.8+Vector3.UP*up)*sqrt(size)
		var dims:=Vector2(_rng.randf_range(2.7,5.1),_rng.randf_range(4.2,8.3))*size
		_emit(SMOKE,pos+radial*0.65,v,dims,up*0.159,froth,0.58,9.81,_rng.randf_range(-0.52,0.52))
		var wash:=radial*_rng.randf_range(3.0,6.4)+course*2.4
		_emit(WAKE,pos+radial*_rng.randf_range(0.3,2.1),wash,Vector2.ONE*5.2*size,3.2,froth,1.0,0.0,_rng.randf()*TAU)
	_emit(RING,pos,course*2.2,Vector2(8.8,11.4)*size,3.8,froth,4.3)
	_emit(WAKE,pos,course*2.7,Vector2.ONE*9.0*size,3.9,froth,1.6)

# The underwater charge throws water outboard. The much smaller flash
# stays at the surface instead of filling the whole hull with additive light.
func torpedo_plume(pos:Vector3, outward:Vector3) -> void:
	var origin:=Vector3(pos.x,0.44,pos.z)
	_emit(GLOW,origin+Vector3.UP*1.3,Vector3.UP,Vector2(16,7),0.18,HOT,0.36)
	# A lower curtain stays in contact with the churn while the fine
	# droplets rise past the rail and fall away.
	for i in 12:
		var dir:=outward.rotated(Vector3.UP,_rng.randf_range(-1.34,1.34))
		var v:=dir*_rng.randf_range(1.8,6.7)+Vector3.UP*_rng.randf_range(10.5,14.8)
		_emit(SMOKE,origin+dir,v,Vector2(5.2,13.7),2.75,WHITE,0.26,9.81,_rng.randf_range(-0.54,0.54))
	for i in 26:
		var dir:=outward.rotated(Vector3.UP,_rng.randf_range(-1.42,1.42))
		var speed:=_rng.randf_range(2.8,15.0)
		var up:=_rng.randf_range(19.0,25.5)-speed*0.56
		var velocity:=dir*speed+Vector3.UP*up
		var dims:=Vector2(_rng.randf_range(3.0,6.5),_rng.randf_range(6.5,15.5))
		var water:=Color("e1f6ff").darkened(_rng.randf_range(0.0,0.21))
		_emit(SMOKE,origin+dir*_rng.randf_range(0.3,2.2),velocity,dims,up*0.175,water,0.57,9.81,_rng.randf_range(-0.39,0.39))
		_emit(WAKE,origin,dir*speed*0.56,Vector2.ONE*6.5,3.9,WHITE,1.28)
	_emit(RING,origin,outward*2.3,Vector2.ONE*12,5.1,WHITE,4.6)

func foundering(ship, drift:float) -> void:
	# Sample both rails in hull space. Cresting water follows the part
	# crossing the surface and leaves foam to disperse independently.
	var hull:Transform3D=ship.model.transform
	var scale_:float=clampf(ship.beam/22.0,0.8,1.45)
	var band:float=ship.height*0.53+1.35
	for i in 11:
		var z:float=(i-5)*0.091+drift*0.006+_rng.randf_range(-0.018,0.018)
		var width:float=ship.beam*(0.48 if ship.kind=="carrier" else 0.48-0.21*pow(absf(z)*2.0,3))
		for side in [-1.0,1.0]:
			var rail:=hull*Vector3(side*width,ship.height,z*ship.length)
			if absf(rail.y)>band: continue
			var p:=Vector3(rail.x,0.45,rail.z)
			var dir:Vector3=ship.course.x*side
			var power:float=1.0-absf(rail.y)/band
			var size:=scale_*(3.6+4.9*power)
			var angle:=atan2(ship.course.z.x,ship.course.z.z)+_rng.randf_range(-0.39,0.39)
			_emit(WAKE,p,dir*1.4,Vector2(0.84,2.45)*size,3.25,Color(0.77,0.91,1,0.46),1.12,0,-angle)
			if power>0.36 and _rng.randf()<0.53:
				var v:=dir*1.6+Vector3.UP*_rng.randf_range(2.5,6.5)
				_emit(SMOKE,p,v,Vector2(2.6,3.4)*scale_,1.18,Color(0.88,0.94,1,0.66),0.76,9.81,_rng.randf_range(-0.39,0.39))
	# A spreading turbulence patch outlives the final visible steel.
	if ship.sink_clock>=7.0 and ship.sink_clock<=23.0:
		var offset:float=ship.length*_rng.randf_range(-0.40,0.40)
		var p:=hull*Vector3(_rng.randf_range(-5,5),0,offset)
		p.y=0.43
		var c:=Color(0.65,0.86,0.92,0.44)
		_emit(WAKE,p,_scatter()*Vector3(1,0,1),Vector2.ONE*13*scale_,8.4,c,1.95,0,_rng.randf()*TAU)
		if _rng.randf()<0.25:
			_emit(RING,p,Vector3.ZERO,Vector2.ONE*9*scale_,7.0,c,4.2)

func explode(pos: Vector3, size: float, flak: bool=false, on_land: bool=false) -> void:
	flash(pos,size*0.95)
	var power := 0.53 if flak else 1.0
	for i in range(8 if flak else 13):
		var dir := _scatter()
		var p := pos+dir*size*0.47
		var vel := dir*size*0.69 + Vector3.UP*size*0.39
		var col := Color("2b2a29") if flak else ASH
		_emit(SMOKE,p,vel*0.62,Vector2.ONE*size*_rng.randf_range(0.8,1.7),_rng.randf_range(2.41,4.1),col,1.58,0.0,_rng.randf()*TAU,_rng.randf_range(-0.72,0.72))
		_emit(GLOW,p,vel,Vector2.ONE*size*2.8*power,_rng.randf_range(0.46,1.17)*power,FIRE,0.33)
		_emit(GLOW,p,vel,Vector2.ONE*size*1.84*power,0.41*power,HOT,0.21)
		var spark := dir*(size*_rng.randf_range(1.56,3.81))
		_emit(GLOW,p,spark,Vector2(0.18,0.87)*size,0.93,HOT,-0.51,9.81,_rng.randf()*TAU,1.31)
	if pos.y < size*0.47 and not flak and not on_land:
		splash(pos,size*0.77)

# Grit and soil have a low, expanding skirt and ballistic spokes. Keep the
# hot core short so a pilot can see the breach on the next pass.
func earth_hit(point:Vector3, scale_m:float, volcanic:bool, hot:=true) -> void:
	var ash:=Color("60574f") if volcanic else Color("ad8656")
	if hot:
		if scale_m>2.0: explode(point+Vector3.UP*0.55,scale_m*0.73,false,true)
		else: flash(point,scale_m*0.86)
	var n:=3 if scale_m<1.6 else (9 if scale_m<6.0 else 16)
	var strength:=sqrt(scale_m)
	for i in n:
		var theta:float=TAU*(i+_rng.randf_range(-0.26,0.26))/n
		var axis:=Vector3(cos(theta),0,sin(theta))
		var v:=axis*_rng.randf_range(1.7,3.8)*strength
		var col:=ash.lightened(_rng.randf_range(0.0,0.23))
		var dim:=scale_m*_rng.randf_range(0.39,0.88)
		_emit(SMOKE,point+axis*scale_m*0.21+Vector3.UP*dim*0.21,v+Vector3.UP*strength*0.5,
			Vector2(dim*1.6,dim),strength*_rng.randf_range(0.66,1.32),col,1.8,0.0,theta,0.36)
		if scale_m<1.6: continue
		var eject:=v*0.86+Vector3.UP*strength*_rng.randf_range(3.9,7.4)
		_emit(SMOKE,point+eject*0.12,eject,Vector2(dim*0.39,dim*1.1),strength*0.58,
			ash.darkened(0.16),1.2,9.81,theta*0.095,0.41)

func splash(pos: Vector3, size: float) -> void:
	var surf := Vector3(pos.x,0.47,pos.z)
	var time := sqrt(size)*0.73
	_emit(RING,surf,Vector3.ZERO,Vector2.ONE*size*1.95,time*1.86,WHITE,4.26)
	_emit(WAKE,surf,Vector3.ZERO,Vector2.ONE*size*2.75,time*1.56,WHITE,1.48)
	for i in range(4 if size < 1.0 else 9):
		var dir := _scatter()
		var up := _rng.randf_range(0.76,1.43)
		var v := Vector3(dir.x,0,dir.z)*sqrt(size)*1.83 + Vector3.UP*sqrt(size)*6.89*up
		var dims := Vector2(0.92,2.37*up)*size
		_emit(SMOKE,surf,v,dims,time*1.39,WHITE,0.59,9.81,_rng.randf_range(-0.33,0.33))

func foam(pos: Vector3, size: float) -> void:
	var p := Vector3(pos.x,0.43,pos.z)
	_emit(WAKE,p,Vector3.ZERO,Vector2.ONE*size*2.91,3.79,WHITE,1.88,0.0,_rng.randf()*TAU)

func step(d: float, ships: Array, eye: Vector3) -> void:
	_ensure()
	_eye=eye
	if _flash_life>0.0:
		_flash_life=0.0 if economy else maxf(0.0,_flash_life-d)
		_flash.light_energy=4.0*pow(_flash_life/0.21,2.0)
		_flash.visible=_flash_life>0.0
	if not _aa_batches.is_empty(): _draw_aa(d,eye)
	_update_wakes(ships,d)
	var counts := [0,0,0,0]
	# Blend older soot before fresh spray so the entry plume isn't buried.
	var alive:=0
	for p: Puff in _particles:
		p.age += d
		if p.age >= p.duration:
			continue
		_particles[alive]=p
		alive+=1
		if p.station!=null:p.position=p.station.muzzle+p.station.dir*0.075
		else:p.position += p.velocity*d
		p.velocity.y -= p.gravity*d
		p.rotation += p.spin*d
		# Preserve near spray and muzzle flashes. Skip matrix uploads for
		# tiny far-off puffs; age and random streams are unaffected.
		if economy:
			var reach:=maxf(1450.0,p.size.x*610.0)
			if p.position.distance_squared_to(eye)>reach*reach:continue
		var u := p.age/p.duration
		var color := p.color
		color.a *= 1.0 - smoothstep(0.09,1.0,u)
		var dims := p.size * (1.0+p.growth*u)
		var frame := Basis(Vector3.RIGHT,-PI*0.5)
		if p.kind < WAKE:
			var dir := (p.position-eye).normalized()
			if dir.length_squared() < 0.01:
				continue
			frame = Basis.looking_at(dir,Vector3.UP if absf(dir.y)<0.99 else Vector3.RIGHT)
		frame *= Basis(Vector3.BACK,p.rotation)
		frame.x *= dims.x
		frame.y *= dims.y
		var batch := _batches[p.kind]
		var idx: int = counts[p.kind]
		batch.set_instance_transform(idx,Transform3D(frame,p.position))
		batch.set_instance_color(idx,color)
		counts[p.kind] += 1
	_particles.resize(alive)
	for i in 4:
		_batches[i].visible_instance_count = counts[i]

# Bow waves, hull froth and screw wash are separate feathered strips. The
# texture slides aft at the vessel's speed without regenerating any vertices.
func _ribbon(surface: SurfaceTool, points: Array, side: float, first: int) -> int:
	for i in points.size():
		var point: Vector4 = points[i] # lateral center, z, half-width, opacity
		for j in 5:
			var v := j/4.0
			var a := 1.0 - absf(2*v-1.0)
			var x := point.x+point.z*(2*v-1.0)
			surface.set_color(Color(0.79+0.2*a,0.94,0.92,point.w*sqrt(a)))
			surface.set_uv(Vector2(v*2.0,point.y/38.0))
			surface.add_vertex(Vector3(x*side,0,point.y))
		if i>0:
			for j in 4:
				var k := first-5+j
				for index in [k,k+1,k+5,k+5,k+1,k+6]:
					surface.add_index(index)
		first += 5
	return first

func _wake_mesh(length: float, beam: float) -> ArrayMesh:
	var combined := ArrayMesh.new()
	var st := SurfaceTool.new()
	# Pack all ribbons on a single surface.
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var next := 0
	for side: float in [-1,1]:
		next = _ribbon(st,[
			Vector4(0,-length*0.514,beam*0.04,0.0),
			Vector4(beam*0.08,-length*0.48,beam*0.18,1.0),
			Vector4(beam*0.34,-length*0.406,beam*0.23,0.92),
			Vector4(beam*0.59,-length*0.281,beam*0.29,0.73),
			Vector4(beam*0.79,-length*0.13,beam*0.33,0.41),
			Vector4(beam*1.06,length*0.07,beam*0.52,0.29),
			Vector4(beam*1.95,length*0.46,beam*0.8,0.0)
		],side,next)
		next = _ribbon(st,[
			Vector4(beam*0.42,-length*0.31,beam*0.12,0.0),
			Vector4(beam*0.51,0,beam*0.14,0.42),
			Vector4(beam*0.48,length*0.29,beam*0.16,0.54),
			Vector4(beam*0.37,length*0.47,beam*0.23,0.89),
			Vector4(beam*0.5,length*0.63,beam*0.39,0.71),
			Vector4(beam*1.02,length*0.92,beam*0.53,0.42),
			Vector4(beam*1.48,length*1.25,beam*0.69,0.26),
			Vector4(beam*2.31,length*1.82,beam*0.91,0.0)
		],side,next)
	_ribbon(st,[
		Vector4(0,length*0.43,beam*0.26,0.0),
		Vector4(0,length*0.50,beam*0.49,1.0),
		Vector4(0,length*0.69,beam*0.67,0.94),
		Vector4(0,length*1.09,beam*0.98,0.55),
		Vector4(0,length*1.49,beam*1.08,0.34),
		Vector4(0,length*2.27,beam*1.29,0.0)
	],1.0,next)
	st.commit(combined)
	return combined

func _update_wakes(ships: Array, d: float) -> void:
	for i in maxi(_wakes.size(),ships.size()):
		if i >= ships.size():
			_wakes[i].visible = false
			continue
		var ship = ships[i]
		if _wakes.size() <= i:
			var fresh := MeshInstance3D.new()
			fresh.material_override = _material(_maps[4])
			fresh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(fresh)
			_wakes.append(fresh)
		var wake := _wakes[i]
		var speed: float = ship.vel.length()
		wake.visible = not ship.gone and speed>0.32 and not ship.sinking
		if not wake.visible:
			continue
		if not _trails.has(ship.kind):
			_trails[ship.kind] = _wake_mesh(ship.length,ship.beam)
		if wake.mesh != _trails[ship.kind]:
			wake.mesh = _trails[ship.kind]
		wake.transform = Transform3D(ship.course, Vector3(ship.pos.x,0.45,ship.pos.z))
		var mat: StandardMaterial3D = wake.material_override
		mat.uv1_offset.y = fposmod(mat.uv1_offset.y-speed/38.0*d,1.0)
		mat.albedo_color.a = clampf(speed/5.1,0.0,1.0)

# These two batches are created lazily for the island campaigns only.
# Following the rendered head rather than integrating a second trajectory
# prevents a tail from extending beyond an obstruction or behind its gun.
func follow_aa(head:MeshInstance3D,origin:Vector3,velocity:Vector3,team:int,light:bool):
	if velocity.is_zero_approx() or _aa_tracks.size()>=AA_CAP:return
	if _aa_batches.is_empty():
		for kind in ["escort","aa"]:
			if not _shots.has(kind):_shots[kind]=_shot_mesh(kind)
			var batch:=MultiMesh.new()
			batch.transform_format=MultiMesh.TRANSFORM_3D
			batch.mesh=_shots[kind]
			batch.instance_count=AA_CAP*2
			batch.visible_instance_count=0
			var node:=MultiMeshInstance3D.new()
			node.multimesh=batch
			node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(node)
			_aa_batches.append(batch)
	var path:=TracerPath.new()
	path.head=head
	path.muzzle=origin
	path.speed=velocity.length()
	path.axis=velocity/path.speed
	path.frame=Basis.looking_at(path.axis,Vector3.RIGHT if absf(path.axis.y)>0.999 else Vector3.UP)
	path.side=team-1
	path.light=light
	_aa_tracks.append(path)

func _draw_aa(d:float,eye:Vector3):
	var counts:=[0,0]
	var alive:=0
	for path in _aa_tracks:
		if is_instance_valid(path.head):
			path.distance=path.muzzle.distance_to(path.head.position)
			if path.head.is_queued_for_deletion():path.head=null
		else:
			path.overrun+=path.speed*d
		# Two regular AA shots are 0.10 s apart. Space the followers
		# within that interval, leaving daylight between the streaks.
		var spacing:=path.speed*(0.028 if path.light else 0.033)
		if path.overrun>=2.0*spacing:continue
		_aa_tracks[alive]=path
		alive+=1
		var batch:MultiMesh=_aa_batches[path.side]
		for i in [1,2]:
			var lag:float=spacing*i-path.overrun
			var travel:float=path.distance-lag
			if lag<=0 or travel<=0.01:continue
			var pos:Vector3=path.muzzle+path.axis*travel
			var distance:=eye.distance_to(pos)
			var width:=clampf(distance/735.0,0.058,0.52) if path.light else clampf(distance/460.0,0.28,1.8)
			var length:=0.34 if path.light else (0.78 if i==1 else 0.71)
			var frame:Basis=path.frame
			frame.x*=width
			frame.y*=width
			frame.z*=minf(length,travel/12.7)
			batch.set_instance_transform(counts[path.side],Transform3D(frame,pos))
			counts[path.side]+=1
	_aa_tracks.resize(alive)
	for side in 2:_aa_batches[side].visible_instance_count=counts[side]

# A shot owns one cheap transform. Identical ammunition shares the same mesh.
func tracer(k: String) -> Node3D:
	if not _shots.has(k):
		_shots[k] = _shot_mesh(k)
	var node := MeshInstance3D.new()
	node.mesh = _shots[k]
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node

func _band(st: SurfaceTool, from: Vector2, to: Vector2, c1: Color, c2: Color, sides: int) -> void:
	for j in sides:
		var a := TAU*j/sides
		var b := TAU*(j+1)/sides
		var f := Vector3(cos(a),sin(a),0.0)
		var g := Vector3(cos(b),sin(b),0.0)
		for i in [0,2,1,1,2,3]:
			var radial := f if (i%2)==0 else g
			var ring := from if i<2 else to
			st.set_color(c1 if i<2 else c2)
			st.set_normal((radial*(to.x-from.x)+Vector3.BACK*(from.y-to.y)).normalized())
			st.add_vertex(radial*ring.y+Vector3.BACK*ring.x)

func _shot_mesh(k: String) -> ArrayMesh:
	var st := SurfaceTool.new()
	var mesh := ArrayMesh.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var long_round := k in ["torpedo","rocket"]
	if k in ["bomb","torpedo","rocket","raid"]:
		var l := 4.96 if k=="torpedo" else 2.17
		var r := 0.235 if k=="torpedo" else (0.103 if k=="rocket" else 0.204)
		var paint := Color("58605b") if long_round else Color("4b523c")
		var steel := Color("383e40")
		var stripe := Color("e6ae41")
		_band(st,Vector2(-l*0.5,0.0),Vector2(-l*0.42,r*0.93),steel,paint,8)
		_band(st,Vector2(-l*0.42,r*0.93),Vector2(-l*0.37,r),stripe,stripe,8)
		_band(st,Vector2(-l*0.37,r),Vector2(l*0.25,r),paint,paint,8)
		_band(st,Vector2(l*0.25,r),Vector2(l*0.5,r*0.45),paint,steel,8)
		_band(st,Vector2(l*0.5,r*0.45),Vector2(l*0.5,0),steel,steel,8)
		for i in 4:
			var lateral := Vector3(cos(i*PI*0.5),sin(i*PI*0.5),0)
			st.set_color(steel)
			st.set_normal(lateral.cross(Vector3.BACK))
			st.add_vertex(Vector3.BACK*l*0.26)
			st.add_vertex(Vector3.BACK*l*0.5+lateral*r*2.24)
			st.add_vertex(Vector3.BACK*l*0.5)
		var casing := StandardMaterial3D.new()
		casing.cull_mode = BaseMaterial3D.CULL_DISABLED
		casing.vertex_color_use_as_albedo = true
		casing.vertex_color_is_srgb = true
		st.set_material(casing)
		st.commit(mesh)
		if k != "rocket":
			return mesh
		st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ally := k in ["gun","escort","rocket"]
	var head := HOT if ally else Color("ffdba0")
	var tail := Color("ffad48") if ally else Color("ff532d")
	var len_ := 8.4 if k=="gun" else 12.7
	var r := 0.126 if k=="gun" else 0.29
	var offset := 0.0
	if k=="rocket":
		offset = 1.07
		r = 0.234
		len_ = 4.86
	if k=="shell":
		# Dense incandescent head and a narrower orange streak behind it.
		head = Color("fff9d1")
		tail = Color("ff963b")
		r = 0.71
		len_ = 16.5
		_band(st,Vector2(-1.1,0.0),Vector2(0.3,0.85),HOT,HOT,6)
		_band(st,Vector2(0.3,0.85),Vector2(3.5,0.0),HOT,tail,6)
	var faded := tail
	faded.a = 0
	_band(st,Vector2(offset-0.21,0.0),Vector2(offset,r),head,head,5)
	_band(st,Vector2(offset,r),Vector2(offset+len_*0.39,r*0.78),head,tail,5)
	_band(st,Vector2(offset+len_*0.39,r*0.78),Vector2(offset+len_,r*0.13),tail,faded,5)
	var luminous := _material(null,true)
	luminous.render_priority = 3
	st.set_material(luminous)
	st.commit(mesh)
	return mesh
