extends Node3D
## Local geometry for the pilot's forward camera. Instruments use true flight
## data. A single batch holds all fixed gauge markings, including the type.

const Frame = preload("res://airframes.gd")
const BORDER := Color("172026")
const FRAME := Color("344348")
const GLAZE := Color("869798")
const RIM := Color("47595c")
const DARK := Color("131a1d")
const WHITE := Color("ece3c6")
const GREY := Color("91a3a1")
const RED := Color("cf583c")
const YELLOW := Color("ffbf58")
const INK := Color("212e33")
const PANEL_Z := -0.628
const AXIS := Vector3.BACK
const DIAL_X := [-0.273,-0.171,-0.057,0.057,0.171,0.273]
const DIAL_R := [0.041,0.052,0.052,0.052,0.052,0.041]
# Stroke paths on a three-by-three lattice, plus a spare diagonal anchor.
const FONT := {
	"0":["02560"],"1":["817","65"],"2":["024865"],"3":["0256","84"],
	"4":["084","25"],"5":["208456"],"6":["206548"],"7":["027"],
	"8":["02560","84"],"9":["652084"],"A":["68145","84"],"B":["02560","84"],
	"C":["2065"],"D":["02560"],"E":["2065","84"],"F":["602","84"],
	"G":["206548"],"O":["02560"],"U":["0652"],"H":["06","25","84"],"I":["02","17","65"],"K":["06","285"],
	"L":["065"],"M":["60925"],"N":["6052"],"P":["60248"],
	"R":["60248","95"],"S":["208456"],"T":["02","17"],"V":["072"],
	"W":["06952"],"X":["05","26"]
}
const Optics=preload("res://optical_sight.gd")
var sight=Optics.new()
var _geo = Frame.new()
var _names:Array[Node3D]=[]
var _needles: Array[Node3D] = []
var _short_alt: Node3D
var _gyro: MeshInstance3D
static var _luminous: StandardMaterial3D

func build() -> void:
	add_child(sight)
	sight.build()
	_geo._type = "cockpit"
	add_child(_geo)
	if _luminous == null:
		_luminous = StandardMaterial3D.new()
		_luminous.vertex_color_use_as_albedo = true
		_luminous.vertex_color_is_srgb = true
		_luminous.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if not _geo._cached("canopy"):
		_canopy()
	_batch("canopy")
	if not _geo._cached("faces"):
		for i in 6:
			_dial(_center(i),DIAL_R[i],i)
		_letters(Vector3(-0.128,-0.325,-0.617),"FIRE",0.0081,YELLOW)
		_letters(Vector3(0.129,-0.325,-0.617),"SAFE",0.0081,WHITE)
		for s in [-1.0,1.0]:
			_letters(Vector3(s*0.244,-0.336,-0.617), "L" if s<0 else "R",0.0085,WHITE)
	_batch("faces",Vector3.ZERO,true)
	for label:String in ["GUN","RKT","BOMB","TORP"]:
		if not _geo._cached(label): _letters(Vector3(0,-0.105,-0.575),label,0.012,YELLOW)
		_names.append(_batch(label,Vector3.ZERO,true))
	for i in 6:
		var name_id := "movement_"+str(i)
		var r: float = DIAL_R[i]
		if not _geo._cached(name_id):
			if i == 2:
				_horizon(r)
			elif i == 3:
				_compass(r)
			else:
				_hand(r,YELLOW if i in [0,5] else WHITE)
		_needles.append(_batch(name_id,_center(i)+AXIS*0.0018,true))
	if not _geo._cached("alt_coarse"):
		_hand(0.033,YELLOW)
	_short_alt = _batch("alt_coarse",_center(4)+AXIS*0.003,true)
	update_gauges(0,0,0,0,0,0)

func update_gauges(speed:float, height_m:float, power:float, bank:float, heading:float, climb:float, local_up:=Vector3.ZERO) -> void:
	# Throttle 0..100, speed 0..800 km/h, bank, magnetic compass,
	# dual altimeter (metres) and vertical speed -20..20 m/s.
	_needles[0].rotation.z = lerpf(2.36,-2.36,clampf(power,0,1))
	_needles[1].rotation.z = lerpf(2.36,-2.36,clampf(speed*3.6/800.0,0,1))
	_needles[2].rotation.z = bank
	_needles[2].visible = local_up==Vector3.ZERO
	if local_up!=Vector3.ZERO:
		if _gyro==null: _build_gyro()
		# Looking into the dial reverses the sight line. Flatten the ball
		# after rotation so it stays between the face and fixed aircraft.
		var up:=Vector3(local_up.x,local_up.y,-local_up.z).normalized()
		_gyro.basis=Basis.from_scale(Vector3(1,1,0.034))*Basis(Quaternion(Vector3.UP,up))
	if _gyro!=null: _gyro.visible=not _needles[2].visible
	_needles[3].rotation.z = heading
	_needles[4].rotation.z = -TAU * fposmod(height_m,1000.0)/1000.0
	_short_alt.rotation.z = -TAU * fposmod(height_m,10000.0)/10000.0
	_needles[5].rotation.z = -clampf(climb/20.0,-1,1)*2.36

func _center(i:int) -> Vector3:
	return Vector3(DIAL_X[i],-0.225,PANEL_Z+0.006)

func _batch(id:String,pos:=Vector3.ZERO,illum:=false) -> MeshInstance3D:
	var m: MeshInstance3D = _geo._part(id,pos)
	if illum:
		m.material_override = _luminous
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.layers=2
	return m

func _canopy() -> void:
	# Armoured glass sits between the paired swept front pillars. The near
	# roll hoop is outside the top of the pilot's normal field of view.
	for s in [-1.0,1.0]:
		var arch := [Vector3(0,0.293,-0.416),Vector3(s*0.108,0.281,-0.424),
			Vector3(s*0.215,0.244,-0.451),Vector3(s*0.302,0.181,-0.486),
			Vector3(s*0.357,0.086,-0.524),Vector3(s*0.394,-0.025,-0.581),
			Vector3(s*0.407,-0.173,-0.626)]
		for k in arch.size()-1:
			var a: Vector3 = arch[k]
			var b: Vector3 = arch[k+1]
			_geo._rod(a,b,0.017,FRAME,10)
			_geo._rod(a+AXIS*0.013,b+AXIS*0.013,0.007,BORDER,8)
			_geo._rod(a+AXIS*0.018,b+AXIS*0.018,0.0025,RIM,6)
			_geo._tube(b+AXIS*0.018,b+AXIS*0.023,0.005,0.0038,GLAZE,6)
		var sill := Vector3(s*0.42,-0.162,-0.612)
		var side := Vector3(s*0.48,-0.081,-0.191)
		_geo._rod(sill,side,0.022,FRAME,10)
		_geo._rod(sill+Vector3.UP*0.017,side+Vector3.UP*0.017,0.008,RIM,8)
		_geo._rod(arch[2],Vector3(s*0.414,0.293,-0.172),0.0135,FRAME,8)
		_geo._rod(arch[3],Vector3(s*0.436,0.147,-0.181),0.0085,BORDER,8)
		_geo._rod(Vector3(s*0.479,-0.071,-0.303),Vector3(s*0.418,0.28,-0.278),0.013,FRAME)
		_geo._quad(side,sill,sill+Vector3.DOWN*0.352,side+Vector3.DOWN*0.32,FRAME,Vector3.LEFT*s)
		_geo._quad(sill,sill+Vector3.DOWN*0.35,Vector3(s*0.336,-0.486,-0.649),
			Vector3(s*0.336,-0.149,-0.649),INK,AXIS)
		_geo._rod(arch[5]+Vector3.UP*0.012,arch[5]+Vector3.DOWN*0.047,0.021,BORDER)
		_geo._tube(arch[5]+AXIS*0.01,arch[5]+AXIS*0.028,0.014,0.012,STEEL_TINT,8)
		_geo._rod(arch[5]+AXIS*0.028,arch[5]+AXIS*0.023+Vector3.DOWN*0.064,0.006,RIM)
		_geo._rod(Vector3(0,-0.121,-0.651),Vector3(s*0.301,-0.121,-0.65),0.013,Color("473a34"),8)
		_geo._rod(Vector3(s*0.301,-0.121,-0.65),sill,0.013,Color("473a34"),8)
		_geo._quad(Vector3(s*0.297,-0.117,-0.651),sill,Vector3(s*0.426,-0.46,-0.652),
			Vector3(s*0.27,-0.462,-0.652),INK,AXIS)
		for i in 3:
			var p := Vector3(s*(0.321+0.031*i),-0.204-i*0.003,-0.633)
			_geo._tube(p,p+AXIS*0.009,0.013,0.012,GLAZE,8)
			_geo._rod(p+AXIS*0.01,p+AXIS*0.02+Vector3.UP*0.018,0.0034,WHITE,6)
			_geo._box(p+AXIS*0.022+Vector3.UP*0.016,Vector3(0.012,0.015,0.009),RED if i==1 else BORDER)
	_geo._box(Vector3(0,-0.361,-0.66),Vector3(0.642,0.464,0.047),INK)
	_geo._box(Vector3(0,-0.315,-0.639),Vector3(0.619,0.323,0.020),FRAME)
	_geo._box(Vector3(0,-0.318,-0.682),Vector3(0.686,0.386,0.027),BORDER)
	# Lower electrical panel and capped controls for the reduced-HUD view.
	_geo._box(Vector3(0,-0.363,-0.63),Vector3(0.588,0.143,0.011),BORDER)
	_geo._box(Vector3(0,-0.358,-0.623),Vector3(0.571,0.127,0.010),INK)
	for s in [-1.0,1.0]:
		_geo._box(Vector3(s*0.126,-0.323,-0.627),Vector3(0.078,0.019,0.019),DARK)
		_geo._box(Vector3(s*0.126,-0.354,-0.62),Vector3(0.062,0.03,0.019),FRAME)
		_geo._box(Vector3(s*0.126,-0.349,-0.611),Vector3(0.051,0.022,0.018),RED if s<0 else DARK)
		var p:=Vector3(s*0.203,-0.334,-0.62)
		_geo._tube(p,p+AXIS*0.019,0.021,0.019,BORDER,12)
		_geo._rod(p+AXIS*0.019,p+AXIS*0.019+Vector3(s*0.008,0.015,0),0.0017,WHITE,4)
		for j in 6:
			var q := Vector3(s*(0.028+0.048*j),-0.302,-0.618)
			_geo._tube(q,q+AXIS*0.004,0.0029,0.0024,GLAZE,6)
	for j in 3:
		var p:=Vector3((j-1)*0.042,-0.336,-0.616)
		_geo._tube(p,p+AXIS*0.012,0.017,0.014,BORDER,12)
		_geo._tube(p+AXIS*0.012,p+AXIS*0.016,0.0107,0.0084,Color("5eb899") if j==1 else Color("845733"),12)
	for j in 6:
		var p:=_center(j)-AXIS*0.014
		var r: float = DIAL_R[j]
		_geo._tube(p,p+AXIS*0.009,r*1.055,r,BORDER,32)
		_geo._tube(p+AXIS*0.009,p+AXIS*0.012,r*0.961,r*0.931,GLAZE,32)

const STEEL_TINT := Color("718185")

func _line(a:Vector3, b:Vector3, w:float, color:Color) -> void:
	var t := (b-a).cross(AXIS).normalized()*(w*0.5)
	_geo._quad(a+t,b+t,b-t,a-t,color,AXIS)

func _slice(c:Vector3,r:float,color:Color,a:=0.0,b:=TAU,n:=36) -> void:
	for j in n:
		var u := lerpf(a,b,float(j)/n)
		var v := lerpf(a,b,float(j+1)/n)
		_geo._face(c,c+Vector3(cos(u),sin(u),0)*r,c+Vector3(cos(v),sin(v),0)*r,color,AXIS)

func _dir(rad:float)->Vector3:
	return Vector3(sin(rad),cos(rad),0)

func _dial(c:Vector3,r:float,index:int) -> void:
	_slice(c-AXIS*0.0007,r*0.954,DARK)
	for k in 4:
		var p:=c+_dir(PI/4+k*PI/2)*r*0.982
		_slice(p,0.0023,GREY,0,TAU,8)
		_line(p+AXIS*0.00025-Vector3(0.0013,0.001,0),p+AXIS*0.00025+Vector3(0.0013,0.001,0),0.001,DARK)
	if index==2:
		for s in [-1.0,1.0]:
			var p:=c+AXIS*0.005
			_line(p+Vector3.RIGHT*s*r*0.196,p+Vector3.RIGHT*s*r*0.637,0.0034,YELLOW)
			_line(p+Vector3.RIGHT*s*r*0.196,p+Vector3.DOWN*0.005,0.0034,YELLOW)
		for i in range(-4,5):
			var dir:=_dir(i*0.2618)
			_line(c+dir*r*0.788,c+dir*r*0.9,0.0016,WHITE)
		return
	if index==3:
		var p:=c+AXIS*0.005
		_geo._face(p+Vector3(-0.004,0.047,0),p+Vector3(0.004,0.047,0),p+Vector3(0,0.038,0),YELLOW,AXIS)
		_line(p+Vector3(-0.018,0,0),p+Vector3(0.018,0,0),0.003,YELLOW)
		_line(p+Vector3(0,0.017,0),p-Vector3(0,0.017,0),0.003,YELLOW)
		return
	var tick_count:int = [25,40,0,0,50,20][index]
	for j in (tick_count if index==4 else tick_count+1):
		var a:=TAU*j/tick_count if index==4 else lerpf(-2.36,2.36,float(j)/tick_count)
		var u := _dir(a)
		var is_major := j%5==0
		var tint:=RED if (index==1 and j>34) or (index==0 and j>22) else WHITE
		_line(c+u*r*(0.741 if is_major else 0.827),c+u*r*0.909,0.002 if is_major else 0.001,tint)
		if is_major:
			var value := int(j/5)
			if index==0:value*=2
			if index==5:value=absi(20-int(j)*2)
			_letters(c+u*r*0.596, str(value),0.0078,tint)
	var label:String=["PWR","KMH","","","M","VSI"][index]
	_letters(c+Vector3.DOWN*r*0.377,label,0.006,GREY)

func _hand(r:float, color:Color) -> void:
	_geo._face(Vector3(-0.0024,-r*0.22,0),Vector3(0.0024,-r*0.22,0),Vector3(0,r*0.868,0),color,AXIS)
	_slice(AXIS*0.0002,0.004,STEEL_TINT,0,TAU,12)
	_slice(AXIS*0.0004,0.0021,WHITE,0,TAU,8)

func _horizon(r:float) -> void:
	_slice(Vector3.ZERO,r*0.773,Color("44849c"),0,PI,24)
	_slice(Vector3.ZERO,r*0.773,Color("926040"),PI,TAU,24)
	for i in range(-2,3):
		var p:=Vector3(0,i*0.011,0.0004)
		var width:=r*0.77 if i==0 else (0.011 if absi(i)==2 else 0.006)
		_line(p+Vector3.LEFT*width,p+Vector3.RIGHT*width,0.0015,WHITE)

# The manual-flight instrument uses a spherical horizon. The old flat
# bank card is retained for the assisted controls and their original trim.
func _build_gyro() -> void:
	if not _geo._cached("gyro"):
		var latitudes:=[-1.0,-0.96,-0.86,-0.70,-0.5,-0.26,-0.02,0.02,0.26,0.5,0.70,0.86,0.96,1.0]
		var radius:float=DIAL_R[2]*0.773
		for i in latitudes.size()-1:
			var lo:float=latitudes[i]
			var hi:float=latitudes[i+1]
			var paint:=WHITE if lo<0 and hi>0 else Color("44849c" if lo>0 else "926040")
			for j in 36:
				var a:=Vector3.RIGHT.rotated(Vector3.UP,j*TAU/36)
				var b:=Vector3.RIGHT.rotated(Vector3.UP,(j+1)*TAU/36)
				var u:=Vector3.UP*lo*radius
				var v:=Vector3.UP*hi*radius
				var r:=sqrt(1.0-lo*lo)*radius
				var s:=sqrt(1.0-hi*hi)*radius
				_geo._quad(u+a*r,u+b*r,v+b*s,v+a*s,paint,u+v+(a+b)*(r+s)*0.5)
	_gyro=_batch("gyro",_needles[2].position,true)

func _compass(r:float) -> void:
	for k in 36:
		var u:=_dir(TAU*k/36)
		_line(u*r*(0.704 if k%3==0 else 0.79),u*r*0.88,0.0014,GREY)
		if k%9==0:
			_letters(u*r*0.54,["N","E","S","W"][int(k/9)],0.01,YELLOW if k==0 else WHITE)

func _letters(c:Vector3, label:String, h:float, color:Color) -> void:
	var points:=[Vector2(0,2),Vector2(1,2),Vector2(2,2),Vector2(2,1.5),Vector2(2,1),Vector2(2,0),Vector2(0,0),Vector2(1,0),Vector2(0,1),Vector2(1,1)]
	for i in label.length():
		var rows: Array=FONT.get(label.substr(i,1),[])
		for row in rows:
			for j in row.length()-1:
				var a:Vector2=points[int(row[j])]-Vector2.ONE
				var b:Vector2=points[int(row[j+1])]-Vector2.ONE
				var k:Vector3=c+Vector3.RIGHT*h*(i-(label.length()-1)*0.5)*0.981
				_line(k+Vector3(a.x*0.305,a.y*0.5,0)*h,k+Vector3(b.x*0.305,b.y*0.5,0)*h,h*0.169,color)

func update_sight(g):
	sight.update_view(g)
	for i in _names.size(): _names[i].visible=i==sight.mode
