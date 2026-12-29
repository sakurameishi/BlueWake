extends RefCounted
const Link=preload("res://net_link.gd")
const Wire=preload("res://net_protocol.gd")
const Lobby=preload("res://net_lobby.gd")
const Strip=preload("res://net_airfield.gd")
const Frame=preload("res://airframes.gd")
const Flight=preload("res://flight.gd")
const NAMES:=["美军","日军"]
const LABELS:={"air":"空中","deck":"起飞","queued":"待飞","service":"换机","dead":"补机","rollout":"滑跑","wire":"挂索","parked":"停稳"}

class Contact:
	var model
	var pos:=Vector3.ZERO
	var vel:=Vector3.ZERO
	var aim:=Vector3.ZERO
	var dead:=true
	var gone:=false
	var staged:=false
	var vip:=false
	var bomber:=false
	var returning:=false
	var label:=""
	var state:="air"
	var generation:=-1
	var flight=Flight.new()
	var from_body:=Basis.IDENTITY
	var shown_body:=Basis.IDENTITY

var g
var link:=Link.new()
var lobby
var active:=false
var previous_side:=false
var team:=0
var state:={}
var roster:=false
var leaving:=false
var generation:=-1
var local:={}
var remote:={}
var ships:=[]
var fields:=[]
var traces:={}
var lag:=0.0
var tx:=0.0
var shot:=false
var drop:=false
var wanted_manual:=false
var mode_seq:=-1

func _init(game):
	g=game
	lobby=Lobby.new()
	g.ui.add_child(lobby)
	lobby.setup(g)
	lobby.connect_requested.connect(join)
	lobby.back_requested.connect(leave)

func open():
	previous_side=g.japanese
	g.mode="connect"
	g.capture()
	lobby.open()

func join(address:String,password:String,kind:String,side:int):
	link.open(address,password,kind,side)
	lobby.status(link.reason if link.peer==null else link.status,link.peer!=null)

func leave():
	link.close()
	lobby.hide_panel()
	if active:
		active=false
		remote.clear()
		ships.clear()
		fields.clear()
		traces.clear()
		state.clear()
		local={}
		g.japanese=previous_side
		g.restart(false,true)
	else:
		g.mode="hangar"
		g.capture()
	g.pilot.cursor=11

func handle(ev)->bool:
	if not active and g.mode!="connect": return false
	var key:=0
	if ev is InputEventKey and ev.pressed and not ev.echo: key=ev.keycode
	if ev is InputEventJoypadButton and ev.pressed:
		if ev.button_index==JOY_BUTTON_START: key=KEY_ESCAPE
		if ev.button_index==JOY_BUTTON_A: key=KEY_ENTER
	if not active:
		if key==KEY_ESCAPE: leave()
		return true
	if leaving:
		if key in [KEY_ENTER,KEY_KP_ENTER]: leave()
		elif key==KEY_ESCAPE: leaving=false
		return true
	if key==KEY_F2:
		g.f.notify("联机对局持续进行，请回机库调整操纵设置")
		return true
	if key==KEY_ESCAPE:
		leaving=true
		roster=false
		return true
	if key in [KEY_F1,KEY_O]:
		roster=not roster
		return true
	if g.f.state in ["dead","queued"] or state.winner>=0:
		if ev is InputEventJoypadButton and ev.pressed and ev.button_index==JOY_BUTTON_BACK: roster=not roster
		return true
	return false

func command(key:int)->bool:
	if key==KEY_O or key==KEY_F1:
		roster=not roster
		return true
	if key==KEY_ESCAPE:
		leaving=true
		return true
	if g.f.runway:
		if key in [KEY_J,KEY_2,KEY_3]:
			g.f.notify("机场空战配备机炮和火箭，降落停稳自动换机")
			return true
		if key==KEY_L:
			g.navigate=true
			g.selected=g.home
			g.f.notify("请手动对正跑道，放轮接地后按住轮刹")
			return true
		if key==KEY_N:
			g.navigate=not g.navigate
			if g.navigate: g.selected=g.home
			else: g.pick()
			return true
	return false

func poll():
	if link.peer==null: return
	link.poll()
	if not link.reason.is_empty():
		var why:=link.reason
		if active:
			leave()
			open()
		lobby.status(why,false)
		return
	if not active: lobby.status(link.status,true)
	if link.frames.is_empty(): return
	var data:Dictionary=link.frames.pop_back()
	if not active or data.round!=state.round: start(data)
	else: _receive(data)
	for event in link.events: _event(event)
	link.events.clear()

func start(data:Dictionary):
	state=data
	lobby.hide_panel()
	active=true
	team=(link.slot-1)>>2
	g.japanese=team==1
	generation=-1
	roster=false
	leaving=false
	remote.clear()
	ships.clear()
	fields.clear()
	traces.clear()
	g.restart(false,false,"strike")
	_receive(data)
	g.sync_model()
	g.look(0.0)

func prepare():
	g.home.pos=Wire.vec(state.ships[team].p)
	g.home.vel=Wire.vec(state.ships[team].v)
	g.f.runway=link.kind=="air"

func build_scene():
	g.combat=true
	g.ops.contact=true
	for i in state.ships.size():
		var row=state.ships[i]
		var land:bool=row.k=="airfield"
		var s=g.home if i==team else g.add_ship("carrier" if land else row.k,int(row.team)==team,Wire.vec(row.p),0)
		ships.append(s)
		s.vel=Wire.vec(row.v)
		s.model.position=s.pos
		if land:
			s.model.hide()
			s.label=NAMES[i]+"机场"
			var base=Strip.new()
			g.world.add_child(base)
			base.position=s.pos
			base.build(i==1)
			fields.append(base)
	g.flagship=ships[1-team]
	for row in state.planes:
		var id:=int(row.id)
		if id==link.slot: continue
		var c:=Contact.new()
		c.model=Frame.new()
		c.flight.japanese=id>4
		c.flight.runway=g.f.runway
		g.world.add_child(c.model)
		c.model.build("player",id>4)
		remote[id]=c
		if (id-1)>>2==team: g.allies.append(c)
		else: g.planes.append(c)
	g.selected=g.flagship

# The key event can precede poll(), or occur between two 30 Hz sends.
# Until that input is acknowledged, a newer world can still carry the old
# mode. Another key press supersedes the first even if both are in flight.
func _watch_mode():
	var f=g.f
	if f.state!="air" or wanted_manual==f.manual_flight: return
	wanted_manual=f.manual_flight
	mode_seq=link.last_input+1

func _read_flight(f,r,hold_pose:=false,predicting:=false):
	f.vel=Wire.vec(r.v)
	f.speed=r.spd*0.01
	f.ground_v=r.z*0.01
	f.gear=r.g*0.01
	f.flaps=r.l*0.01
	f.hook=r.o*0.01
	f.rpm=r.r*0.01
	f.cable=int(r.c)
	f.fuel=r.fuel*0.0001
	f.recoveries=int(r.land)
	f.ammo={"gun":int(r.a[0]),"rocket":int(r.a[1]),"bomb":int(r.a[2]),"torpedo":int(r.a[3])}
	Wire.fill(f.hp,Wire.GEAR,r.hp)
	f.state=r.s
	if not hold_pose:
		if f.manual_flight!=r.manual:
			f.stick=Vector2.ZERO
			f.pedal_hold=false
			f.pedal_bank=0
		var blend:=1.0
		if r.manual:
			var track:=Wire.track_basis(r.q)
			if predicting and f.manual_flight:
				# Let the local 60 Hz integration carry small corrections.
				# Larger errors converge faster, without blending Euler angles
				# across a vertical or inverted attitude.
				var arc:float=f.track.get_rotation_quaternion().angle_to(track.get_rotation_quaternion())
				blend=lerpf(0.22,1.0,smoothstep(0.1,0.9,arc))
				track=f.track.slerp(track,blend).orthonormalized()
			f.track=track
		else:
			f.heading=r.h*0.0001
			f.pitch=r.t*0.0001
			f.bank=r.b*0.0001
			if f.manual_flight:
				f.target_h=f.heading
				f.target_p=f.pitch
		f.manual_flight=r.manual
		f.roll_rate=lerpf(f.roll_rate,r.rates[0]*0.0001,blend)
		f.pitch_rate=lerpf(f.pitch_rate,r.rates[1]*0.0001,blend)
		f.yaw_rate=lerpf(f.yaw_rate,r.rates[2]*0.0001,blend)
		f.slip=lerpf(f.slip,r.rates[3]*0.0001,blend)
		f.roll_cmd=lerpf(f.roll_cmd,r.cmd[0]*0.001,blend)
		f.pitch_cmd=lerpf(f.pitch_cmd,r.cmd[1]*0.001,blend)
		f.rudder_angle=lerpf(f.rudder_angle,r.yaw*0.001,blend)
		f.load_g=lerpf(f.load_g,r.ng*0.001,blend)
		f.stall=lerpf(f.stall,r.stall*0.001,blend)
	f.attitude()

func _receive(data:Dictionary):
	state=data
	lag=0
	g.seconds=data.time*0.001
	for i in ships.size():
		var s=ships[i]
		var r=data.ships[i]
		s.pos=Wire.vec(r.p)
		s.vel=Wire.vec(r.v)
		s.sinking=r.sink
		s.target=Wire.vec(r.target)
		s.fire=r.fire*0.001
		s.flood=r.flood*0.001
		Wire.fill(s.parts,Wire.PARTS,r.parts)
	for r in data.planes:
		var id:=int(r.id)
		if id==link.slot:
			_player(r)
			continue
		var c=remote[id]
		c.label=NAMES[(id-1)>>2]+" %02d"%((id-1)%4+1)+(" · AI" if r.bot else "")
		c.aim=Wire.vec(r.p)
		var snap:bool=c.dead or c.generation!=int(r.gen) or c.state!=r.s or c.pos.distance_to(c.aim)>40
		c.state=r.s
		_read_flight(c.flight,r)
		c.vel=c.flight.vel
		if snap:
			c.pos=c.aim
			c.shown_body=c.flight.body
		c.from_body=c.shown_body
		c.generation=int(r.gen)
		c.dead=r.s in ["dead","queued","service"]
		c.model.visible=not c.dead
	if g.selected in g.planes and g.selected.dead or (g.f.runway and g.selected==g.flagship): g.pick()
	_shots(data.shots)

func _player(r):
	local=r
	var f=g.f
	var fresh:=generation!=int(r.gen)
	if not fresh: _watch_mode()
	if fresh:
		generation=int(r.gen)
		g.maneuver.reset()
		g.pointer.reset()
		f.respot(g.home)
		f.message_time=0
		f.power=r.power*0.001
		f.brakes=r.br
		g.loadout=int(r.load)
		g.apply_loadout()
		g.view=0
		g.rear=false
		g.zoom=false
		g.navigate=false
		g.guidance=false
		g.guns_safe=true
		shot=false
		drop=false
		tx=0
		if g.f.runway: g.pick()
		else: g.selected=g.flagship
		if r.land>0 and r.s=="deck": f.notify("新机就位  /  满油满弹，按 B 松开轮刹",3)
	var target:=Wire.vec(r.p)
	var snap:bool=fresh or f.state!=r.s or f.p.distance_to(target)>14 or r.s!="air"
	if not fresh:
		for i in Wire.GEAR.size():
			if f.hp[Wire.GEAR[i]]>r.hp[i]*0.001+0.002:
				f.flash=1
				g.sound.play("hit",0.7)
				break
	var hold:bool=not fresh and r.s=="air" and f.state=="air" and int(r.n)<mode_seq
	if not hold:
		if not fresh and r.s=="air" and mode_seq>=0 and int(r.n)>=mode_seq and r.manual!=wanted_manual:
			f.notify("仍在手飞  /  请先恢复空速并改平机翼和机头" if r.manual else "手飞未接通  /  请在离地后重试",2.2)
		wanted_manual=r.manual
		mode_seq=-1
	_read_flight(f,r,hold,not snap)
	f.p=target if snap else f.p.lerp(target,0.42)
	if r.s in ["dead","queued"]:
		g.view=0
		g.rear=false
		g.guidance=false
		if r.s=="queued": f.p=g.home.pos+Vector3(0,55,195)
		f.p.y=maxf(3.0,f.p.y)
		f.rpm=0
		f.pitch=0
	if r.s=="service": f.timer=r.w*0.001
	if r.s!="air" or f.manual_flight: g.guidance=false
	g.war.heat=r.heat*0.01
	g.war.overheated=r.hot

func _shots(rows:Array):
	var seen:={}
	for row in rows:
		var id:=int(row[0])
		seen[id]=true
		var side:=int(row[1])
		var k:String="enemy" if row[2]=="gun" and side!=team else row[2]
		var at:=Wire.vec(row[3])
		var v:=Wire.vec(row[4])
		if not traces.has(id):
			traces[id]={"k":k,"team":0 if side==team else 2,"model":g.fx.tracer(k)}
			if k=="aa":
				if g.f.runway: fields[side].point_battery(at-fields[side].position,v)
				g.sound.at("aa",at,0.64)
		var s=traces[id]
		s.v=v
		s.pos=at
		if v.length_squared()>0.01:
			s.model.basis=Basis.looking_at(v,Vector3.UP if absf(v.normalized().y)<0.999 else Vector3.RIGHT)
	for id in traces.keys():
		if seen.has(id): continue
		traces[id].model.queue_free()
		traces.erase(id)
	g.war.shots=traces.values()

func _event(e:Array):
	var p:=Wire.vec(e[1])
	var id:=int(e[2])
	match e[0]:
		"gun":
			if id==link.slot:
				g.war.muzzle(g.aircraft,true)
				g.sound.play("gun",0.61)
			elif id in remote: g.war.muzzle(remote[id].model)
		"hit":
			g.fx.flash(p,0.9)
			if id==link.slot:
				g.war.last_hit="命中"
				g.war.hit_time=0.56
		"release": g.sound.at("rocket" if id==link.slot and g.war.weapon=="rocket" else "release",p)
		"flak":
			g.fx.explode(p,3.8,true)
			g.sound.at("flak",p)
		"heavy":
			g.fx.flash(p,6)
			g.sound.at("heavy",p)
		"splash":
			g.fx.splash(p,5)
			g.sound.at("splash",p)
		"boom":
			g.fx.explode(p,8.0)
			g.sound.at("boom",p)

# Predict only the controlled airframe. Weapons, damage and all transitions
# between generations are confirmed by the server, including deck service.
func tick(d:float,throttle:float,x:float,yaw:float,dive:float,boost:bool,brake:bool,fire:bool,release:bool):
	var f=g.f
	g.t+=d
	g.frames+=1
	lag+=d
	_watch_mode()
	if f.manual_flight: g.guidance=false
	if g.guidance: g.assist(d)
	if leaving or (not g.headless and not g.get_window().has_focus()):
		throttle=0
		x=0
		yaw=0
		dive=0
		boost=false
		brake=false
		g.guns_safe=true
	if g.guns_safe:
		g.guns_safe=fire or release
	else:
		shot=shot or fire
		drop=drop or release
	tx-=d
	if tx<=0:
		link.send([0,0,generation,f.target_h,f.target_p,f.power,x,yaw,dive,int(boost),int(brake),
			f.gear_cmd,f.flap_cmd,f.hook_cmd,int(f.brakes),Wire.WEAPONS.find(g.war.weapon),
			int(shot),int(drop),g.loadout,throttle,int(g.guidance),int(wanted_manual)])
		shot=false
		drop=false
		tx=1.0/30.0
	var dt:=d if lag<0.24 and state.winner<0 else 0.0
	for s in ships:
		s.pos+=s.vel*dt
		if f.runway: continue
		var pos:Vector3=s.pos
		if s.sinking:
			s.sink_clock+=d
			pos.y-=s.sink_clock*1.15
			s.list=minf(1.0,s.sink_clock*0.058)
			s.trim=-s.list*0.38
		else: s.list=minf(0.17,s.flood*0.1) if s.kind!="carrier" else 0.0
		s.model.transform=Transform3D(s.course*Basis(Vector3.BACK,s.list)*Basis(Vector3.RIGHT,s.trim),pos)
		s.fire_clock-=d
		if (s.sinking or s.fire>0.04) and s.fire_clock<=0:
			s.fire_clock=0.24
			if s.sinking: g.fx.foundering(s,0)
			else: g.fx.smoke(s.pos+Vector3.UP*(s.height+2),2.3,true)
		if g.frames%4==0: s.model.pose(g.t,s.parts,s.local(s.target))
	for c in remote.values():
		if c.dead: continue
		c.aim+=c.vel*dt
		c.pos=(c.pos+c.vel*dt).lerp(c.aim,minf(1.0,13*d))
		var a=c.flight
		a.p=c.pos
		c.shown_body=c.from_body.slerp(a.body,minf(1.0,lag*Wire.SNAP))
		c.model.transform=Transform3D(c.shown_body,c.pos)
		if g.frames%3!=0 and f.p.distance_squared_to(c.pos)>320*320: continue
		c.model.pose(g.t,a.rpm,a.gear,a.hook,a.flaps,a.roll_cmd,a.pitch_cmd,a.ammo,a.hp)
		c.model.set_rudder(a.rudder_angle)
		if a.gear>0:
			if a.state!="air": a._ride(dt,a.ground_v)
			c.model.set_undercarriage(a)
	for s in g.war.shots:
		s.pos+=s.v*dt
		s.model.position=s.pos
		if s.k=="torpedo" and s.pos.y<1 and g.frames%5==0: g.fx.foam(s.pos,1.3)
	for i in range(g.war._flashes.size()-1,-1,-1):
		var flash=g.war._flashes[i]
		flash.advance(d)
		if not flash.visible: g.war._flashes.remove_at(i)
	g.war.hit_time-=d
	if dt>0 and local.s in ["air","deck","rollout","wire"]:
		var old:String=f.state
		f.step(dt,g.home,throttle,x,yaw,dive,boost,brake,g.guidance)
		if f.state in ["dead","parked"]: f.state=old
	g.sync_model()
	g.fx.step(d,g.ships,g.cam.position)

func draw_status(ui):
	var air:bool=g.f.runway
	var seconds:=maxi(0,600-int(state.time*0.001)) if air else int(state.time*0.001)
	ui.plaque(32,28,338,111)
	ui.box(32,28,4,111,ui.BLUE)
	ui.txt(52,56,("机场空战" if air else "航母决战")+"   /   "+NAMES[team]+" %02d"%((link.slot-1)%4+1),17,ui.GOLD,ui.bold)
	ui.txt(351,56,"%02d:%02d"%[int(seconds/60.0),seconds%60],17,ui.IVORY,ui.digits,2)
	var detail:String="先得 20 分    %02d  ·  %02d"%[state.score[team],state.score[1-team]]
	if not air: detail="航母   我方 %d%%    敌方 %d%%"%[ceili(state.ships[team].hp/10.0),ceili(state.ships[1-team].hp/10.0)]
	ui.txt(52,91,detail,19,ui.IVORY,ui.bold)
	ui.txt(52,120,"击落 %d   损失 %d     O 战绩    Esc 退出"%[local.k,local.d],15,ui.DIM)

func draw_overlay(ui):
	var ended:bool=state.winner>=0
	var title:=""
	var prompt:=""
	if ended:
		title="平局" if state.winner==2 else ("我方胜利" if state.winner==team else "我方战败")
		prompt="%d 秒后重新开局"%state.reset
	elif local.s=="dead":
		title="座机损失"
		prompt="%d 秒后补机"%ceili(local.w/1000.0)
	elif local.s=="queued":
		title="等待放飞"
		prompt="起降区正在使用，腾空后自动出发"
	elif lag>0.7:
		title="等待服务器"
		prompt="正在恢复战场同步"
	if roster or ended:
		ui.plaque(268,202,904,381,Color("071d2af5"))
		ui.txt(307,248,"飞行队战绩   /   第 %d 局"%state.round,24,ui.GOLD,ui.bold)
		ui.txt(1130,246,"O  收起     /     Esc  退出",16,ui.DIM,ui.regular,2)
		for j in 2:
			var side:=team if j==0 else 1-team
			var x:=306+j*446
			var tint:Color=ui.BLUE if side==team else ui.ALERT
			ui.txt(x,298,NAMES[side]+"   ·   击落 %d"%state.score[side],18,tint,ui.bold)
			ui.txt(x+365,298,"击落  /  损失",15,ui.DIM,ui.regular,2)
			for i in 4:
				var a=state.planes[side*4+i]
				var y:=344+i*53
				var mine:bool=int(a.id)==link.slot
				if mine: ui.box(x-10,y-29,391,43,Color("264154"))
				ui.txt(x,y,"%02d   "%(i+1)+("本机" if mine else ("AI" if a.bot else "玩家")),17,ui.GOLD if mine else ui.IVORY,ui.bold)
				ui.txt(x+158,y,LABELS.get(a.s,""),16,ui.DIM)
				ui.txt(x+359,y,"%02d   /   %02d"%[a.k,a.d],18,ui.IVORY,ui.digits,2)
	if leaving:
		title="退出本局？"
		prompt="Enter / A 确认退出    ·    Esc / Start 继续飞行"
	if not title.is_empty():
		var y:=608 if roster or ended else 295
		ui.plaque(444,y,552,126,Color("071d2af2"))
		ui.txt(720,y+50,title,28,ui.GOLD,ui.bold,1)
		ui.txt(720,y+93,prompt,18,ui.IVORY,ui.regular,1)
