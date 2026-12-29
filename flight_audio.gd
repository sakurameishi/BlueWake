extends RefCounted
# Environmental loops and control sounds share the master limiter / mute state.
# Actions are read from actual actuator positions, including automatic movement.
const Foley=preload("res://radio_fx.gd")
const LOOPS=["ocean","hull","fire","deck"]
const SYSTEMS=["gear","flaps","hook"]
const TRAVEL=[0.48,0.65,0.9]
var beds:={}
var actuators:=[]
var gains:={}
var last:={}
var dry_cd:=0.0
var radio_cd:=0.0
var stall_cd:=0.0
var service_cd:=0.0
var command_pending:=false

func reset():
	last.clear()
	gains.clear()
	dry_cd=0.0
	radio_cd=0.0
	stall_cd=0.0
	service_cd=0.0
	command_pending=false

func _init_bank(mix):
	mix._bank.merge(Foley.new().samples())
	for key in LOOPS+["touch","hydraulic"]:
		var sample:=AudioStreamWAV.load_from_buffer(FileAccess.get_file_as_bytes("res://sfx_"+key+".wav"))
		mix._bank[key]=sample
		if key in LOOPS:
			sample.loop_mode=AudioStreamWAV.LOOP_FORWARD
			sample.loop_end=sample.data.size()/2
			var bed=mix._channel(mix._mix_bus)
			bed.stream=sample
			beds[key]=bed
	for i in SYSTEMS.size():
		var actuator=mix._channel(mix._mix_bus)
		actuator.stream=mix._bank.hydraulic
		actuators.append(actuator)

func _loop(key:String, target:float, pitch:float, d:float):
	var diff:=d*(1.9 if key=="deck" else 0.62)
	var level:=move_toward(float(gains.get(key,0)),target,diff)
	gains[key]=level
	var player:AudioStreamPlayer=beds[key]
	if level<0.0002:
		if player.playing: player.stop()
		return
	player.pitch_scale=pitch
	player.volume_db=linear_to_db(level)
	if not player.playing: player.play()

func _space(g,d:float):
	var f=g.f
	var shelter:float=0.43 if g.view==1 and not g.rear else 1.0
	var cover:float=(1.0-0.7*g.sound._duck)*shelter
	var wash:=0.0
	var machinery:=0.0
	var fire:=0.0
	for s in g.ships:
		if s.gone: continue
		# Distance to the nearest point along a long hull, not its centre.
		var local:Vector3=s.local(f.p)
		local.z-=clampf(local.z,-s.length*0.49,s.length*0.49)
		var dist:=local.length()
		if dist>570: continue
		var speed:=smoothstep(1,12,s.vel.length())
		wash=maxf(wash,speed*(1.0-smoothstep(20,360,dist)))
		machinery=maxf(machinery,speed*s.parts.engine*(1.0-smoothstep(19,215,dist)))
		fire=maxf(fire,minf(1,s.fire*2.7)*(1.0-smoothstep(14,330,dist)))
	var sea:=1.0-smoothstep(4,180,f.p.y)
	_loop("ocean",cover*(0.092*sea+0.094*wash),0.84+wash*0.19,d)
	# Keep the ship's machinery behind the player's idle on the flight deck.
	var hull_level:=0.17 if f.state=="service" or f.hp.engine<=0 or f.fuel<=0 else 0.085
	_loop("hull",cover*machinery*hull_level,0.78+machinery*0.23,d)
	_loop("fire",cover*fire*0.41,1.0,d)
	var roll:=0.0
	if f.state in ["deck","rollout","wire"]: roll=smoothstep(0.5,35,f.ground_v)
	_loop("deck",roll*0.34*(1.0-g.sound._duck*0.5),0.57+0.83*roll,d)

func _mechanisms(mix,f):
	for i in SYSTEMS.size():
		var key:String=SYSTEMS[i]
		var position:float=f.get(key)
		var previous:float=last.get(key,position)
		var moving:bool=last.get(key+"_active",false)
		var player:AudioStreamPlayer=actuators[i]
		var changed:bool=not is_equal_approx(position,previous)
		if f.state=="service" or f.state=="dead":
			if moving: player.stop()
			moving=false
		elif changed:
			var extending:=position>previous
			if not moving or last.get(key+"_out")!=extending:
				player.pitch_scale=TRAVEL[i]*player.stream.get_length()*(1.0 if extending else 1.035)
				player.volume_db=-9.5-i*1.5
				player.play()
			moving=true
			last[key+"_out"]=extending
		elif moving:
			player.stop()
			if position==0 or position==1: mix.play("latch",0.48-0.09*i)
			moving=false
		last[key+"_active"]=moving
		last[key]=position

func step(g,d:float):
	var mix=g.sound
	if mix.muted or g.mode not in ["flying","crash"]: return
	if beds.is_empty(): _init_bank(mix)
	var f=g.f
	_space(g,d)
	_mechanisms(mix,f)
	dry_cd=maxf(0,dry_cd-d)
	stall_cd=maxf(0,stall_cd-d)
	radio_cd=maxf(0,radio_cd-d)
	service_cd=maxf(0,service_cd-d)
	if command_pending:
		command_pending=false
		mix.play("ack",0.64)
	if last.get("weapon",g.war.weapon)!=g.war.weapon: mix.play("select",0.58)
	if last.get("brakes",f.brakes)!=f.brakes and f.state=="deck": mix.play("brake",0.54)
	if f.state=="air" and f.speed<f.stall_speed()*1.09 and stall_cd<=0.0:
		var buffeting:=1.0-smoothstep(0,5,f.speed-f.stall_speed())
		mix.play("stall",0.37+0.57*buffeting)
		stall_cd=0.47
	if f.state=="service" and service_cd<=0.0:
		mix.play("service",0.51)
		service_cd=2.2
	last.brakes=f.brakes
	last.weapon=g.war.weapon

func radio(mix):
	if radio_cd>0 or mix.muted: return
	mix.play("radio",0.38)
	radio_cd=1.1

func dry(mix):
	if dry_cd<=0 and not mix.muted:
		mix.play("dry",0.53)
		dry_cd=0.52
