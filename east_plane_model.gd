extends RefCounted
# Original procedural airframes. Planforms and recognition details follow:
# https://www.si.edu/object/ilyushin-il-2-shturmovik%3Anasm_A19950142000 (two-seat Il-2)
# https://www.si.edu/object/nasm_A19600318000 (Fw 190 F-8/R1)
# https://www.museumofflight.org/exhibits-and-events/aircraft/yakovlev-yak-9u
# https://muzeumlotnictwa.pl/en/eksponaty/messerschmitt-bf-109g-6-2/
# Flight's gear contact points and pilot eye are common gameplay datums.
const INK:=Color("1b2428")
const ALLOY:=Color("687579")
const CHALK:=Color("f4e7ce")
const RED:=Color("c82d20")
var german:bool
var attack:bool
var nose:float
var radius:float
var hinge:Vector3
var top:float
var end:float
var rings:Array
var camo:Color

func _init(de:bool,design:int):
	german=de
	attack=design==1

func configure(a):
	# Station tuples match airframes.gd. The first four wing stations carry
	# the two-panel flap and the outboard aileron on independent hinge lines.
	if attack and not german:
		nose=-4.83
		radius=1.613
		end=6.29
		top=2.06
		a._skin=Color("687049")
		camo=Color("464438")
		a._wing=[Vector4(0,-2.28,1.36,-0.386),Vector4(0.76,-2.28,1.32,-0.386),
			Vector4(2.04,-2.26,1.30,-0.368),Vector4(4.04,-1.65,1.42,-0.193),
			Vector4(6.67,-0.78,1.57,0.089),Vector4(7.01,-0.605,1.51,0.12),
			Vector4(7.19,-0.322,1.343,0.143),Vector4(7.30,0.148,1.026,0.156),
			Vector4(7.30,0.52,0.615,0.157)]
	elif attack:
		nose=-3.53
		radius=1.562
		end=5.015
		top=1.809
		a._skin=Color("656f61")
		camo=Color("3d4844")
		a._wing=[Vector4(0,-2.12,0.87,-0.386),Vector4(0.77,-2.038,0.817,-0.39),
			Vector4(1.85,-1.89,0.749,-0.357),Vector4(2.89,-1.75,0.675,-0.216),
			Vector4(4.91,-1.451,0.467,0.046),Vector4(5.13,-1.36,0.419,0.075),
			Vector4(5.23,-1.201,0.247,0.087),Vector4(5.25,-0.99,-0.09,0.089)]
	elif german:
		nose=-3.511
		radius=1.493
		end=5.034
		top=1.873
		a._skin=Color("677682")
		camo=Color("414a4d")
		a._wing=[Vector4(0,-1.956,0.951,-0.423),Vector4(0.678,-1.879,0.83,-0.403),
			Vector4(1.815,-1.806,0.674,-0.34),Vector4(2.818,-1.748,0.464,-0.213),
			Vector4(4.428,-1.614,0.17,0.013),Vector4(4.728,-1.515,0.084,0.058),
			Vector4(4.905,-1.263,-0.152,0.082),Vector4(4.96,-0.927,-0.508,0.092)]
	else:
		nose=-3.257
		radius=1.502
		end=4.833
		top=1.801
		a._skin=Color("677c87")
		camo=Color("404e56")
		a._wing=[Vector4(0,-1.974,0.958,-0.371),Vector4(0.69,-1.879,0.845,-0.377),
			Vector4(1.67,-1.744,0.742,-0.35),Vector4(2.616,-1.54,0.651,-0.24),
			Vector4(4.32,-1.23,0.458,-0.062),Vector4(4.62,-1.121,0.37,-0.039),
			Vector4(4.81,-0.85,0.119,-0.013),Vector4(4.87,-0.53,-0.27,-0.006)]
	a._bottom=Color("b5c2c1") if german else Color("a1bfc9")
	a._seam=a._skin.darkened(0.281)
	hinge=Vector3(0,0.479,end-0.781)
	var w:float=(2.07 if german else 2.83) if attack else (1.52 if german else 1.86)
	var height:=0.534 if german and not attack else 0.217
	var chord:=2.119 if attack and not german else 1.573
	var lead:=end-chord-0.38
	a._tail=[Vector4(0,lead,end-0.329,height),Vector4(0.374,lead+0.071,end-0.34,height),
		Vector4(w*0.847,lead+0.421,end-0.426,height+0.059),Vector4(w*0.96,lead+0.603,end-0.522,height+0.066),
		Vector4(w,lead+0.768,end-0.823,height+0.07)]
	var broad:=attack and not german
	var width:=0.723 if broad else (0.596 if attack else 0.516)
	var depth:=0.854 if broad else 0.717
	rings=[Vector4(nose+0.112,0,0.596 if attack and german else 0.309,0.596 if attack and german else 0.321),
		Vector4(nose+0.273,0,0.732 if attack and german else 0.396,0.72 if attack and german else 0.454),
		Vector4(nose+0.705,-0.012,0.736 if attack and german else width*0.876,depth*0.901),
		Vector4(nose+1.213,-0.018,0.717 if attack and german else width*0.943,depth),
		Vector4(-1.614,-0.028,width*0.962,depth*1.022),Vector4(-0.741,-0.01,width,depth*1.032),
		Vector4(0.114,0.010,width,depth),Vector4(1.15,0.043,width*0.913,depth*0.945),
		Vector4(2.042,0.086,width*0.772,depth*0.809),Vector4(end*0.648,0.126,width*0.541,depth*0.642),
		Vector4(end*0.819,0.162,width*0.342,depth*0.463),Vector4(end*0.937,0.196,0.125,0.177),
		Vector4(end-0.019,0.23,0.029,0.05)]

func paint(a,z:float,uv:Vector2)->Color:
	if uv.y<(-0.22 if german else -0.5):return a._bottom
	if german and uv.y<0.19:return a._bottom.lerp(camo,0.31 if z<1 else 0.16)
	if sin(z*2.038+uv.x*1.45+uv.y*0.47)>0.126:return camo
	return a._skin

func panel(a,j:int,k:int,s:float,tail:bool)->Color:
	if tail:return camo if j in [1,3] else a._skin
	if j==2 and k in [0,1] or j==3 and k in [3,4]:return camo
	if j==1 and k>=2 or j>=5 and s>0:return camo
	return a._skin

func scar(a,angle:float)->Vector3:
	return a._ring(rings[3],0,Vector2.from_angle(angle))

func sidepoint(a,s:float,p:Vector2,rise:float)->Vector3:
	var q:Vector4=a._station(rings,p.x)
	var y:=clampf((p.y-q.y)/q.w,-0.981,0.981)
	return Vector3(s*(q.z*sqrt(1.0-y*y)+rise),p.y,p.x)

func spinner(a):
	a._loft([Vector4(-0.49,0,0.032,0.032),Vector4(-0.438,0,0.143,0.143),
		Vector4(-0.294,0,0.252,0.252),Vector4(-0.12,0,0.306,0.306),
		Vector4(0.114,0,0.317,0.317)],0,INK if german else RED,22)
	a._band(Vector4(-0.083,0,0.316,0.316),0.056,CHALK)
	a._tube(Vector3(0,0,-0.493),Vector3(0,0,-0.472),0.042,0.055,INK,12)

func port(a,s:float,j:int)->Vector3:
	if attack:
		if german and j%2==1:return Vector3(s*0.227,0.697,nose+0.845)
		var q:Vector4=a._station(a._wing,1.141 if german else (2.963 if j%2==0 else 2.426))
		return Vector3(s*q.x,q.w,q.y-(0.372 if j%2==0 else 0.13))
	if j%2==0:return Vector3(0,0,nose-0.493)
	return Vector3(s*0.218,0.615,nose+0.818)

func body(a):
	a._loft(rings,0,a._skin,24,true)
	# The German fighter-bomber has a full annular cowling and fan. The
	# other three shapes have individual V-12 exhausts and liquid coolers.
	var radial:=german and attack
	var c:Color=a._skin
	if radial:
		a._tube(Vector3(0,0,nose+0.101),Vector3(0,0,nose+0.13),0.587,0.582,INK,24)
		for j in 12:
			var arm:=Vector3.UP.rotated(Vector3.BACK,TAU*j/12)
			var fan:=Vector3(0,0,nose+0.092)
			var edge:=arm.rotated(Vector3.BACK,0.157)
			a._quad(fan+arm*0.287,fan+arm*0.584,fan+edge*0.584,fan+edge*0.287,ALLOY,Vector3.FORWARD)
		a._band(rings[1],0.051,ALLOY)
		for i in [2,3]:a._band(rings[i],0.026,INK)
		for j in 8:
			var p:=Vector3(-0.368+0.106*j,-0.645,nose+1.351)
			a._tube(p,p+Vector3(0,-0.108,0.214),0.054,0.041,INK,7)
	else:
		a._tube(Vector3(0,0,nose+0.104),Vector3(0,0,nose+0.124),0.305,0.31,INK,24)
		if german:
			var scoop:=Vector3(-0.555,0.121,-2.188)
			a._tube(scoop,scoop+Vector3(0.213,-0.039,0.448),0.127,0.163,c,12)
			a._rod(scoop,scoop+Vector3.FORWARD*0.022,0.096,INK,12)
			a._loft([Vector4(-3.12,-0.446,0.18,0.104),Vector4(-2.931,-0.525,0.221,0.166),
				Vector4(-2.55,-0.547,0.256,0.177),Vector4(-2.113,-0.536,0.164,0.105)],0,a._bottom,12)
		elif attack:
			# Il-2 armoured nose: prominent dorsal duct and ventral cooler.
			a._loft([Vector4(-3.923,0.544,0.194,0.115),Vector4(-3.832,0.644,0.257,0.192),
				Vector4(-3.435,0.722,0.268,0.224),Vector4(-1.688,0.749,0.237,0.148)],0,camo,14)
			a._box(Vector3(0,0.655,-3.918),Vector3(0.344,0.139,0.052),INK)
			a._loft([Vector4(-1.472,-0.703,0.321,0.158),Vector4(-1.301,-0.787,0.461,0.267),
				Vector4(0.111,-0.723,0.423,0.262),Vector4(0.575,-0.683,0.349,0.151)],0,ALLOY,12)
		else:
			a._loft([Vector4(-0.089,-0.629,0.322,0.179),Vector4(0.473,-0.702,0.384,0.259),
				Vector4(1.091,-0.661,0.363,0.253),Vector4(1.527,-0.515,0.27,0.137)],0,a._bottom,12)
			a._box(Vector3(0,-0.765,-0.093),Vector3(0.469,0.112,0.049),INK)
	var canopy:Array
	if attack and not german:
		canopy=[Vector4(-1.471,0.693,0.408,0.194),Vector4(-0.963,0.724,0.478,0.679),
			Vector4(-0.693,0.734,0.486,0.698),Vector4(-0.131,0.721,0.492,0.702),
			Vector4(0.169,0.735,0.484,0.659),Vector4(0.381,0.706,0.489,0.618),
			Vector4(0.618,0.688,0.461,0.453),Vector4(1.245,0.648,0.414,0.241)]
		# Armoured bulkhead separates the rear gunner's open position.
		a._box(Vector3(0,1.063,0.204),Vector3(0.766,0.438,0.111),c)
		a._tube(Vector3(0,0.637,1.125),Vector3(0,0.919,1.122),0.496,0.408,camo,18)
		a._tube(Vector3(0,0.916,1.122),Vector3(0,0.947,1.122),0.391,0.388,INK,18)
		a._tube(Vector3(0,0.876,1.024),Vector3(0,1.178,1.092),0.168,0.119,Color("61523d"),11)
		a._tube(Vector3(0,1.158,1.092),Vector3(0,1.343,1.124),0.115,0.092,INK,11)
		var gun:=Vector3(0.183,1.114,1.51)
		a._rod(gun-Vector3(0,0.285,0.068),gun,0.041,ALLOY)
		a._box(gun,Vector3(0.129,0.127,0.363),INK)
		a._tube(gun,gun+Vector3(0.188,0.298,1.104),0.046,0.026,INK,9)
	elif german and not attack:
		canopy=[Vector4(-1.278,0.568,0.299,0.163),Vector4(-0.891,0.565,0.397,0.708),
			Vector4(-0.702,0.56,0.402,0.729),Vector4(0.012,0.58,0.399,0.706),
			Vector4(0.282,0.577,0.396,0.644),Vector4(0.677,0.572,0.357,0.487)]
		a._loft([Vector4(0.563,0.615,0.361,0.482),Vector4(1.073,0.569,0.31,0.376),
			Vector4(1.926,0.474,0.216,0.25),Vector4(2.815,0.381,0.154,0.164)],0,camo,14)
	else:
		canopy=[Vector4(-1.269,0.549,0.312,0.139),Vector4(-0.906,0.559,0.416,0.673),
			Vector4(-0.597,0.561,0.436,0.746),Vector4(0.073,0.561,0.451,0.722),
			Vector4(0.614,0.57,0.409,0.538),Vector4(1.127,0.587,0.292,0.264),
			Vector4(1.533,0.593,0.196,0.108)]
		if german:
			a._loft([Vector4(0.446,0.64,0.402,0.496),Vector4(0.955,0.588,0.337,0.412),
				Vector4(1.882,0.526,0.239,0.185),Vector4(2.263,0.46,0.133,0.17)],0,c,12)
	a._canopy(canopy,0,true)
	var mast:=Vector3(0,1.632,0.371 if attack and not german else 0.678)
	a._tube(mast-Vector3(0,0.887,0.113),mast,0.041,0.019,camo,6)
	a._rod(mast,Vector3(0,top-0.085,hinge.z-0.078),0.009,INK,4)
	for k in [4,5,7,9,10]:a._band(rings[k],0.016,a._seam)
	for s:float in [-1.0,1.0]:
		for i in (5 if radial else 6):
			var z:float=nose+(1.096 if radial else 0.962)+i*(0.093 if radial else 0.162)
			var q:Vector4=a._station(rings,z)
			var exhaust:=Vector3(s*q.z,0.072 if radial else 0.136,z)
			a._tube(exhaust-Vector3.RIGHT*s*0.161,exhaust+Vector3(s*0.061,-0.028,0.14),0.087,0.059,Color("54413b"),9)
			a._rod(exhaust+Vector3(s*0.061,-0.028,0.14),exhaust+Vector3(s*0.07,-0.033,0.151),0.046,INK,9)
		if german and not attack:
			# G-6 breech fairings and the paired radiators under the wings.
			a._loft([Vector4(-1.983,0.412,0.071,0.077),Vector4(-1.781,0.453,0.167,0.175),
				Vector4(-1.547,0.431,0.154,0.161),Vector4(-1.338,0.402,0.065,0.064)],s*0.411,camo,12)
			a._box(Vector3(s*1.672,-0.521,0.076),Vector3(0.838,0.179,0.91),a._bottom)
			a._box(Vector3(s*1.672,-0.539,-0.391),Vector3(0.724,0.117,0.046),INK)
			# The raised fairings sit over the stowed outboard wheels.
			var bay:Vector3=a._on(a._wing,s,2.741,-1.219,0.006)
			a._loft([Vector4(bay.z-0.372,bay.y-0.087,0.09,0.074),
				Vector4(bay.z-0.25,bay.y-0.016,0.204,0.102),
				Vector4(bay.z+0.127,bay.y-0.014,0.221,0.121),
				Vector4(bay.z+0.456,bay.y-0.04,0.093,0.061)],bay.x,camo,10)
		if attack and not german:
			# Fairings extend forward of the wing and envelop the retracted wheels.
			a._loft([Vector4(-2.482,-0.358,0.173,0.138),Vector4(-2.209,-0.432,0.333,0.281),
				Vector4(-1.264,-0.542,0.348,0.288),Vector4(-0.365,-0.537,0.328,0.337),
				Vector4(0.412,-0.442,0.26,0.157)],1.724*s,a._bottom,14)
		a._rod(Vector3(0.438*s,0.594,-1.101),Vector3(s*0.437,0.638,0.698),0.036,camo)
		a._rod(sidepoint(a,s,Vector2(1.194,0.323),0.005),sidepoint(a,s,Vector2(2.288,0.294),0.006),0.012,a._seam)
		a._rod(Vector3(s*0.082,-0.106,3.88),Vector3(s*0.082,0.169,3.85),0.062,camo)
	# The wing centre section supports fixed gun mounts and the cockpit.
	a._tube(Vector3(0,0.104,end-0.644),Vector3(0,0.248,end-0.04),0.182,0.013,a._skin,12)
	a._player_fin(false)

func fin(a,moving:bool):
	var q:Vector3=hinge+a.RUDDER_AXIS*(top-hinge.y)
	if moving:
		a._fin_piece([Vector2(hinge.z+0.021,hinge.y),Vector2(q.z+0.021,top),Vector2(end-0.189,top-0.083),
			Vector2(end,top-0.369),Vector2(end-0.01,0.626),Vector2(end-0.109,hinge.y)],Vector2(end-0.381,1.12),true)
		for s:float in [-1.0,1.0]:
			a._fin_paint(s,Vector2(end-0.103,0.784),Vector2(end-0.113,1.123),0.046,a._seam,true)
	else:
		a._fin_piece([Vector2(end-2.299,0.507),Vector2(end-1.614,0.862),Vector2(end-1.037,top-0.151),
			Vector2(q.z-0.039,top),Vector2(hinge.z-0.039,0.454),Vector2(end-1.22,0.28)],Vector2(end-1.109,0.976),false)
		a._tube(hinge,q,0.104,0.061,INK,14)
		a._fin_piece([Vector2(end-0.914,0.464),Vector2(end-0.099,0.464),
			Vector2(end-0.052,0.235),Vector2(end-0.462,0.133),Vector2(end-0.912,0.184)],
			Vector2(end-0.529,0.289),false)
		for s:float in [-1.0,1.0]:
			if not german:
				_star(a,s,Vector2(end-1.077,1.197),0.238,"fin")
			else:
				for z in [0.0,0.081]:
					a._fin_paint(s,Vector2(hinge.z-0.248+z,1.329),Vector2(hinge.z-0.212+z,1.604),0.037,CHALK,false)

func _project(a,s:float,p:Vector2,layer:float,where:String)->Vector3:
	if where=="fin":return a._fin_skin(p,s,false,layer)
	return a._projection(s,p,where=="body",-layer if where=="below" else layer)

func _star(a,s:float,c:Vector2,r:float,where:String):
	var hint:=Vector3.DOWN if where=="below" else Vector3.RIGHT*s
	# Ten radial bands subdivide the star so the paint wraps a curved skin.
	for i in 10:
		var angle:float=PI*i/5
		var p:=Vector2(sin(angle),cos(angle))*r*(1.0 if i%2==0 else 0.423)
		var q:=Vector2(sin(angle+PI/5),cos(angle+PI/5))*r*(0.423 if i%2==0 else 1.0)
		if where=="below":
			p.y*=-1
			q.y*=-1
		var inner:=_project(a,s,c,0.017,where)
		var prior:=inner
		for band:float in [0.397,0.687,0.87,1.0]:
			var t:=_project(a,s,c+p*band,0.017,where)
			var u:=_project(a,s,c+q*band,0.017,where)
			if inner==prior:a._face(inner,t,u,RED,hint)
			else:a._quad(inner,t,u,prior,CHALK if band>0.9 else RED,hint)
			inner=t
			prior=u

func _cross(a,s:float,c:Vector2,r:float,where:String):
	var hint:=Vector3.RIGHT*s if where=="body" else (Vector3.UP if where=="wing" else Vector3.DOWN)
	# Balkenkreuz with inset black core. A single tessellated painted layer.
	var stops:=[-1.0,-0.579,-0.29,-0.154,0.154,0.29,0.579,1.0]
	for i in 7:
		for j in 7:
			if (i<2 or i>4) and (j<2 or j>4):continue
			var p:=_project(a,s,c+Vector2(stops[i],stops[j])*r,0.014,where)
			var q:=_project(a,s,c+Vector2(stops[i+1],stops[j])*r,0.014,where)
			var t:=_project(a,s,c+Vector2(stops[i+1],stops[j+1])*r,0.014,where)
			var u:=_project(a,s,c+Vector2(stops[i],stops[j+1])*r,0.014,where)
			a._quad(p,q,t,u,INK if i==3 or j==3 else CHALK,hint)

func markings(a,s:float):
	for j in 2:
		var tip:=port(a,s,j)
		if tip.x==0:continue
		var breech:=tip+Vector3.BACK*0.579
		a._tube(tip,breech,0.042,0.065,INK,10)
		a._tube(tip+Vector3.BACK*0.026,tip+Vector3.BACK*0.127,0.054,0.051,ALLOY,10)
		if (not attack or german) and j==1:
			a._tube(breech-Vector3.BACK*0.237,breech+Vector3(0,-0.183,0.226),0.107,0.129,camo,12)
	if german:
		var centre:=Vector2(3.697 if attack else 3.601,-0.692 if attack else -0.858)
		_cross(a,s,centre,0.497,"wing")
		_cross(a,s,centre,0.497,"below")
		_cross(a,s,Vector2(2.19,0.073),0.376,"body")
		a._box(Vector3(s*0.751,-0.203,-0.992),Vector3(0.229,0.117,0.233),camo)
	else:
		_star(a,s,Vector2(5.449,-0.107) if attack else Vector2(3.491,-0.671),0.659 if attack else 0.506,"below")
		_star(a,s,Vector2(2.433 if attack else 2.023,0.107),0.474 if attack else 0.394,"body")
	var wing_tip:Vector4=a._wing[-2]
	a._rod(Vector3((wing_tip.x-0.051)*s,wing_tip.w,wing_tip.y),Vector3((wing_tip.x-0.051)*s,wing_tip.w,wing_tip.y+0.133),
		0.051,RED if s<0 else Color("21844c"),8)
	# Short white two-stroke tactical number on both sides of the fuselage.
	for i in 2:
		var z:=1.235+i*0.168
		var p:=Vector2(z,0.299)
		var q:=Vector2(z-0.049,-0.146)
		var dx:=Vector2(0.056,0)
		for j in 6:
			var u:=p.lerp(q,j/6.0)
			var v:=p.lerp(q,(j+1)/6.0)
			a._quad(sidepoint(a,s,u,0.012),sidepoint(a,s,v,0.012),sidepoint(a,s,v+dx,0.012),
				sidepoint(a,s,u+dx,0.012),CHALK,Vector3.RIGHT*s)
	if not attack:return
	for slot in [1,3]:
		var mount:=preload("res://flight.gd").bomb_port(slot)
		mount.x*=s
		var base:Vector3=a._on(a._wing,s,mount.x,mount.z,-0.002)
		var shoe:=mount+Vector3.UP*0.173
		a._box((base+shoe)*0.5,Vector3(0.119,base.y-shoe.y+0.089,0.583),ALLOY)
		for off:float in [-0.154,0.154]:
			a._box(shoe+Vector3.BACK*off,Vector3(0.173,0.079,0.093),INK)
	if german:return
	for count in [2,4]:
		var p:Vector3=a.rocket_port(count)
		p.x=absf(p.x)*s
		var rail:=p+Vector3(0,0.116,0.881)
		a._box(rail,Vector3(0.109,0.074,1.441),ALLOY)
		for off:float in [-0.331,0.368]:
			var foot:=rail+Vector3.BACK*off
			a._rod(foot,a._on(a._wing,s,absf(p.x),foot.z,-0.019),0.046,INK)
