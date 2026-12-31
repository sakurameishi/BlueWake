extends RefCounted
# A pilot aid, not an alternative touchdown path. Client and solo use the
# same inputs, gear actuators, deck-relative hook sweep and runway brakes.
const GATE_HEIGHT:=40.0
const SLOPE:=0.079
const LEAD:=1502.0
const CANCEL_INTERVAL_MS:=500
const FLOOR:=preload("res://flight.gd").HEIGHT
var g
var armed:=false
var going_around:=false
var was_direct:=false
var _climb_time:=0.0
var _mouse_travel:=0.0
var _confirm_until:=-1
var _confirm_key:=0

func _init(game):
	g=game

func carrier_active()->bool:
	return (armed or g.guidance) and not g.f.runway

func clear_confirmation():
	_confirm_until=-1
	_confirm_key=0

func reset():
	clear_confirmation()
	armed=false
	going_around=false
	was_direct=false
	g.guidance=false
	_climb_time=0.0
	_mouse_travel=0.0

func touch_z()->float:
	return g.f.strip_length-205.0 if g.f.runway else 98.0

func delta()->Vector3:
	return g.f.strip_delta(g.f.p-g.landing_base().pos)

func heading_error()->float:
	return wrapf(g.f.heading-g.f.strip_heading,-PI,PI)

func bearing()->int:
	return posmod(roundi(rad_to_deg(g.f.strip_heading)),360)

func point()->Vector3:
	return g.landing_base().pos+g.f.strip_basis*Vector3(0,136,touch_z()+LEAD)

func half_width()->float:
	return clampf(delta().z*0.12,30.0,145.0)

func _available()->bool:
	var f=g.f
	return g.landing_base().usable() and f.hp.gear>=0.12 and (f.runway or f.hp.hook>0.12)

func _reason()->String:
	var f=g.f
	if f.state!="air":return "离地后可用"
	if not _available():return "检查起落架或跑道" if f.runway else "检查轮、钩或甲板"
	var q:=delta()
	var range_z:=q.z-touch_z()
	var configured:bool=f.gear>=0.96 and f.flaps>=0.95 and (f.runway or f.hook>=0.985)
	if range_z<(200.0 if configured else 450.0):return "绕回进场点"
	if range_z>LEAD+180.0:return "飞向进场点"
	if absf(q.x)>half_width():return "向左修正" if q.x>0 else "向右修正"
	if absf(heading_error())>0.46:return "对正 %03d°"%bearing()
	var high:=q.y-FLOOR-range_z*SLOPE
	if absf(high)>GATE_HEIGHT:return "高度偏高" if high>0 else "高度偏低"
	if absf(f.bank)>0.46 or absf(f.pitch)>0.28 or absf(f.roll_rate)>0.7:return "稳住姿态"
	if f.speed>86:return "减速至 310 km/h 内"
	if f.speed<maxf(43,1.10*f._one_g_speed()) or f.stall>0.15:return "空速不足"
	return ""

func status()->String:
	if going_around:return "全油门复飞"
	if g.guidance:
		if g.f.state=="rollout":return "自动刹车" if g.f.runway else "等待挂索"
		return "自动进场"
	if not armed:return "手动进场"
	var reason:=_reason()
	return "待命 · "+reason if not reason.is_empty() else "准备接管"

func toggle(now_ms:=Time.get_ticks_msec(),token:int=KEY_L):
	if g.guidance or armed:
		# The press that arms the aid never counts as a cancellation.
		# Wall time also expires the first tap while simulation is paused.
		if carrier_active() and (token!=_confirm_key or now_ms>_confirm_until):
			_confirm_key=token
			_confirm_until=now_ms+CANCEL_INTERVAL_MS
			g.f.notify("再按一次 "+g.keys.text(token)+" 取消自动着舰",CANCEL_INTERVAL_MS*0.001)
			return
		cancel()
		return
	clear_confirmation()
	if g.f.state!="air":
		g.f.notify("离地后可开启自动着陆",2)
		return
	if not _available():
		g.f.notify(_reason(),3)
		return
	armed=true
	g.navigate=true
	g.selected=g.home
	if not capture():g.f.notify("自动着陆待命  /  "+_reason(),3)

func capture()->bool:
	if not armed or not _reason().is_empty():return false
	var f=g.f
	was_direct=g.drive.active
	if not f.set_manual(false):return false
	g.drive.reset(false)
	g.pointer.reset()
	g.pilot.close_aim()
	f.manual_turn=false
	f.pedal_hold=false
	f.stick=Vector2.ZERO
	f.gear_cmd=1
	f.flap_cmd=1
	f.hook_cmd=0 if f.runway else 1
	armed=false
	g.guidance=true
	g.ops.assisted=true
	g.navigate=true
	g.selected=g.home
	var key:String=g.hints.key("ils")
	var hint:="" if key.is_empty() else ("  /  "+key+" 取消 · 加油复飞" if f.runway else "  /  连按两次 "+key+" 取消")
	f.notify("自动着陆接管"+hint,3)
	return true

func cancel(message:="已交还手动操纵"):
	if not armed and not g.guidance:return
	var f=g.f
	if g.guidance:
		g.drive.reset(was_direct)
		g.pointer.reset()
		if f.state=="air":
			f.target_h=f.heading
			f.target_p=f.pitch
			if was_direct:f.set_manual(true)
	reset()
	if not message.is_empty():f.notify(message,2.0)

func mouse_takeover(motion:Vector2):
	if not g.guidance or was_direct or carrier_active():return
	_mouse_travel+=motion.length()
	if _mouse_travel>9.0:cancel()

func wave_off():
	if going_around or not g.guidance:return
	clear_confirmation()
	going_around=true
	g.f.power=1.0
	g.f.target_h=g.f.strip_heading
	g.f.target_p=0.17
	g.f.notify("复飞  /  全油门爬升",3)

func _climb(d:float):
	var f=g.f
	_climb_time+=d
	f.power=1
	f.target_h=f.strip_heading
	f.target_p=0.17
	if f.state=="air" and ((_climb_time>3.0 and delta().y>65 and f.vel.y>0) or _climb_time>11.0):
		cancel("复飞完成  /  已交还操纵" if delta().y>65 else "高度不足  /  请手动接管")

func update(d:float):
	var f=g.f
	_mouse_travel=maxf(0,_mouse_travel-27*d)
	if f.state not in ["air","rollout"]:
		reset()
		return
	if armed:
		if f.state!="air" or not _available():
			cancel("已取消降落待命")
			return
		capture()
	if not g.guidance:return
	if f.manual_flight:
		cancel("姿态未稳定  /  请手动接管")
		return
	if going_around:
		_climb(d)
		return
	var base=g.landing_base()
	var q:=delta()
	if f.state=="rollout":
		f.power=0
		if not f.runway and q.z<52:wave_off()
		return
	f.manual_turn=false
	var distance:=maxf(q.z-touch_z(),5.0)
	var relative_speed:=maxf(1,f.strip_basis.z.dot(base.vel-f.vel))
	var time:=maxf(1.0,distance/relative_speed)
	f.target_h=f.strip_heading+clampf(-q.x*1.75/maxf(120,distance),-0.24,0.24)
	var height:=q.y-FLOOR
	var error:=height-SLOPE*distance
	var climb_limit:=2.5*smoothstep(0.0,5.0,f.speed-f.stall_speed())
	var sink:=clampf(height/time+error*0.12,-climb_limit,6.7)
	f.target_p=-asin(sink/maxf(42,f.speed))+clampf((1-f.hp.tail)*0.043/(2.15*maxf(f.hp.tail,0.1)),0,0.075)
	var feed:float=0.24+(f.ammo.torpedo-1)*0.022+(f.ammo.bomb-2)*0.008+(f.ammo.rocket-8)*0.0012
	var speed_ref:float=f.approach_speed()
	feed+=(2-f.hp.left-f.hp.right)*0.23+(speed_ref-51.0)*0.006
	feed/=maxf(0.35,0.23+0.77*f.hp.engine)
	f.power=clampf(feed+(speed_ref-f.speed)*0.085,0,1)
	var unstable:bool=absf(q.x)>9 or absf(f.bank)>0.22 or absf(heading_error())>0.17 or f.speed>62 or f.speed<44 or absf(error)>10
	var locked:bool=f.gear>=0.96 and f.flaps>=0.95 and (f.runway or f.hook>=0.985)
	if not _available() or (distance<172 and (not locked or unstable)) or (distance<65 and f.vel.y< -5.6):
		wave_off()

func wheel_brake()->bool:
	return g.guidance and g.f.runway and not going_around and g.f.state=="rollout"

func after_step():
	if g.f.state not in ["air","rollout"] or (armed and g.f.state!="air"):reset()
	elif g.guidance and g.f.state=="rollout" and g.f.runway:
		g.f.power=0
