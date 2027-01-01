extends RefCounted
const VERSION:=6
const Guns=preload("res://tank_guns.gd")
const Plan=preload("res://sandbox_plan.gd")
const Ground=preload("res://sandbox_ground.gd")
const Armor=preload("res://armor.gd")
const PORT:=27888
const SLOTS:=4
const WEAPONS:=["rocket","bomb","torpedo"]
const GEAR:=["engine","left","right","tail","gear","hook","fuel","guns"]
const PARTS:=["bridge","aa","guns","deck","bow","stern","engine","magazine"]
const SNAP:=20
const MAX_BYTES:=96000
const WORLD:=42
const ARMY_WORLD:=44

# ENet's unreliable transport can discard a frame on any lost fragment. Keep
# each datagram below the path MTU and never block newer worlds waiting for it.
const FRAGMENT:=43
const HEADER:=10 # marker, tick (u32), total compressed bytes (u32), chunk (u8)
const DATAGRAM:=1150
const PAYLOAD:=DATAGRAM-HEADER
const MAX_PENDING:=4
const TTL_MS:=300
var pending:={}

static func fragment(packet:PackedByteArray,tick:int)->Array[PackedByteArray]:
	var result:Array[PackedByteArray]=[]
	if packet.size()<8 or packet.size()>MAX_BYTES or tick<0 or tick>0xffffffff: return result
	for offset in range(0,packet.size(),PAYLOAD):
		var part:=PackedByteArray()
		part.resize(HEADER)
		part[0]=FRAGMENT
		part.encode_u32(1,tick)
		part.encode_u32(5,packet.size())
		part[9]=result.size()
		part.append_array(packet.slice(offset,offset+PAYLOAD))
		result.append(part)
	return result

func expire(now:int,last_tick:int):
	for key in pending.keys():
		if key<=last_tick or now>=pending[key].deadline: pending.erase(key)

func receive(part:PackedByteArray,now:int,last_tick:int,kind:String)->Dictionary:
	expire(now,last_tick)
	if part.size()<=HEADER or part.size()>DATAGRAM or part[0]!=FRAGMENT: return {}
	var tick:=part.decode_u32(1)
	var size:=part.decode_u32(5)
	var index:=part[9]
	var offset:=index*PAYLOAD
	if tick<=last_tick or size<8 or size>MAX_BYTES or offset>=size: return {}
	if part.size()!=HEADER+mini(PAYLOAD,size-offset): return {}
	if index==0 and (part[HEADER] not in [WORLD,ARMY_WORLD] or part.decode_u32(HEADER+1)>MAX_BYTES): return {}
	if not pending.has(tick):
		if pending.size()>=MAX_PENDING:
			var oldest:int=pending.keys().min()
			if tick<=oldest: return {}
			pending.erase(oldest)
		pending[tick]={"total":size,"deadline":now+TTL_MS,"chunks":{}}
	var entry:Dictionary=pending[tick]
	if entry.total!=size or entry.chunks.has(index): return {}
	entry.chunks[index]=part.slice(HEADER)
	if entry.chunks.size()*PAYLOAD<size: return {}
	pending.erase(tick)
	var packet:=PackedByteArray()
	for i in entry.chunks.size(): packet.append_array(entry.chunks[i])
	var state:=decode(packet)
	if not valid_world(state,tick,kind): return {}
	expire(now,tick)
	return state

static func integer(value,low:int,high:int)->bool:
	return (value is int or value is float) and is_finite(value) and value>=low and value<=high and value==int(value)

# Legacy 21/22-field commands do not request an aircraft change. The last
# two fields in a full command are direct flight and the desired variant.
static func valid_control(c:Array)->bool:
	if c.size() not in [21,22,23]: return false
	if not integer(c[0],0,0) or not integer(c[1],0,2147483647) or not integer(c[2],0,2147483647): return false
	if c.size()>=22 and not integer(c[21],0,1): return false
	if c.size()==23 and not integer(c[22],0,2):return false
	for i in range(3,21):
		var v=c[i]
		if typeof(v) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(v)) or absf(float(v))>2147483647: return false
	return true

# A seat command carries intent only. The server owns model choice by faction,
# position, armor, reload, supply eligibility and the hit report.
static func valid_vehicle_control(c:Array,side:int)->bool:
	if side not in [0,1] or c.size() not in [4,12,13]:return false
	if not integer(c[0],0,0) or not integer(c[1],0,2147483647) or not integer(c[2],0,2147483647):return false
	if c.size()==4:return integer(c[3],-2,Armor.ROSTERS[side].size()) or integer(c[3],5,6)
	for i in range(3,7):
		if typeof(c[i]) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(float(c[i])):return false
	if absf(c[3])>1.0 or absf(c[4])>1.0 or absf(c[5])>PI+0.000001 or c[6]<-0.4 or c[6]>1.5:return false
	for i in range(7,11):
		if not integer(c[i],0,1):return false
	return integer(c[11],0,2) and (c.size()==12 or integer(c[12],0,3))

static func _row(row,count:int,low:int,high:int)->bool:
	if not row is Array or row.size()!=count: return false
	for value in row:
		if not integer(value,low,high): return false
	return true

static func _point(row)->bool:
	return _row(row,3,-100000000,100000000)

static func _valid_replay(r)->bool:
	if not r is Dictionary:return false
	if r.is_empty():return true
	if not r.get("id") is String or not Armor.TYPES.has(r.id) or not integer(r.get("serial"),1,2147483647):return false
	if not integer(r.get("yaw"),-31416,31416) or not integer(r.get("thickness"),0,2000) or not integer(r.get("penetration"),0,165):return false
	if not r.get("face") is String or r.face.length()>8 or not r.get("note") is String or r.note.length()>100:return false
	if not r.get("penetrated") is bool or not r.get("killed") is bool:return false
	if not r.get("hit_parts") is Array or r.hit_parts.size()>11:return false
	for part in r.hit_parts:
		if not part is String or part not in Armor.NAMES.values():return false
	if not r.get("fragments") is Array or r.fragments.size()>7:return false
	for fragment in r.fragments:
		if not _row(fragment,3,-5000,5000):return false
	for key in ["entry","exit","spall_origin"]:
		if not _row(r.get(key),3,-5000,5000):return false
	return _row(r.get("direction"),3,-100,100)

# These read-only descriptors let the decoder reject impossible cartridges,
# belt sizes and timers before the render replica sees a vehicle.
static var _station_specs:={}
static func _valid_guns(c:Dictionary)->bool:
	if not _station_specs.has(c.type):_station_specs[c.type]=Guns.new(c.type).stations
	var specs:Array=_station_specs[c.type]
	if not integer(c.get("station"),0,specs.size()):return false
	if not c.get("guns") is Array or c.guns.size()!=specs.size():return false
	for i in specs.size():
		var s:Dictionary=specs[i]
		var r=c.guns[i]
		if not r is Array or r.size()!=8:return false
		if not integer(r[0],-31416,31416) or not integer(r[1],-2100,14700):return false
		if not integer(r[2],0,s.capacity) or not integer(r[3],0,mini(s.size,int(r[2]))):return false
		if not integer(r[4],0,ceili(s.cycle*1000)) or not integer(r[5],0,ceili(s.gap*1000)):return false
		if not integer(r[6],0,3) or not integer(r[7],0,2147483647):return false
		if i==0 and r[2]!=c.store[2]:return false
	return true

static func _valid_seat(a:Dictionary,side:int)->bool:
	if not a.get("role") is String or not a.get("car") is Dictionary:return false
	if a.role=="select":return a.s=="queued" and a.car.is_empty()
	if a.role=="air":return a.car.is_empty()
	if a.role!="vehicle" or a.s not in ["queued","dead"]:return false
	var c:Dictionary=a.car
	if not c.get("type") is String or c.type not in Armor.ROSTERS[side]:return false
	if not c.get("dead") is bool or c.dead!=(a.s=="dead") or not c.get("fix") is bool or not c.get("ready") is bool:return false
	if not _point(c.get("p")) or not _row(c.get("parts"),6,0,1000):return false
	if not integer(c.get("crew"),0,(1<<int(Armor.TYPES[c.type].crew))-1):return false
	if not integer(c.get("speed"),-2000,2000) or not integer(c.get("b"),-1800,14700):return false
	for angle in ["h","t","bearing"]:
		if not integer(c.get(angle),-31416,31416):return false
	if not integer(c.get("fire"),0,12000) or not integer(c.get("repair"),0,1000) or not integer(c.get("supply"),0,7000):return false
	if not integer(c.get("reload"),0,30000) or not integer(c.get("cycle"),1,30000):return false
	if not integer(c.get("shots"),0,2147483647) or not integer(c.get("hit"),0,2147483647):return false
	if not _row(c.get("store"),3,0,3200) or not integer(c.get("shell"),0,2):return false
	var ammo:=Armor.loadout(c.type)
	if ammo.has("ap")== (int(c.shell)==2):return false
	if c.store[0]>ammo.get("ap",0) or c.store[1]>ammo.get("he",0) or c.store[2]>ammo.get("mg",0):return false
	# Optional protocol 6 extensions. Legacy servers omit these values.
	# An empty belt with reserve rounds is valid while fitting fresh boxes.
	if c.has("belt"):
		if c.type!="m16" or not integer(c.belt,0,mini(Armor.QUAD_CAPACITY,int(c.store[2]))):return false
		if int(c.belt)%4!=0:return false
	if c.has("depot") and not _point(c.depot):return false
	if c.has("posts") and not integer(c.posts,0,65535):return false
	if c.has("unsafe") and not integer(c.unsafe,0,65535):return false
	if c.has("in_service") and not integer(c.in_service,0,4):return false
	return _valid_guns(c) and _valid_replay(c.get("report"))

static func _rotation(row)->bool:
	if not _row(row,4,-10000,10000): return false
	var norm_squared:=0.0
	for v in row: norm_squared+=v*v
	# Quantizing four unit-quaternion components adds at most one unit
	# of vector error at this scale. Reject invalid bases before slerping.
	return absf(norm_squared-100000000.0)<=20002.0

static func track_basis(row:Array)->Basis:
	return Basis(Quaternion(row[0],row[1],row[2],row[3]).normalized())

const PLANE_STATES:=["air","deck","queued","dead","rollout","wire","parked","service"]
const HULLS:=["carrier","carrier","battleship","cruiser","destroyer","battleship","cruiser","destroyer"]
const PROJECTILES:=["gun","rocket","bomb","torpedo","aa","shell"]
const EFFECTS:=["gun","hit","boom","release","flak","splash","heavy"]

# The renderer indexes seats, weapons, gear and cables directly. Reject the
# entire frame before publishing any part of it, including sounds and events.
static func valid_world(state:Dictionary,tick:int,kind:String)->bool:
	if not integer(state.get("tick"),tick,tick) or not integer(state.get("round"),1,2147483647): return false
	if not integer(state.get("time"),0,2147483647) or not integer(state.get("reset"),0,60): return false
	if not integer(state.get("winner"),-1,2) or not _row(state.get("score"),2,0,2147483647): return false
	var custom:=kind=="sandbox"
	var p:={}
	var ai:=[]
	var hulls:=[]
	if custom:
		p=Plan.unpack(state.get("plan"))
		if p.is_empty():return false
		if p.map!="sea":
			if state.has("contacts"):
				if not integer(state.contacts,0,262143):return false
				for sector in 9:
					if ((int(state.contacts)>>(sector*2))&3)==3:return false
			if not state.get("ground") is Array or state.ground.is_empty() or not Ground.valid(state.ground):return false
			var count:=0
			for t in p.teams:count+=t.rifle+t.tank+t.aa
			if state.ground[1].size()!=count:return false
			if state.has("dust"):
				if not state.dust is Array or state.dust.size()>16:return false
				for spot in state.dust:
					if not _point(spot):return false
			if state.has("poses"):
				if not state.poses is String or state.poses.length()!=count:return false
				if state.poses.replace("0","").replace("1","").replace("2","")!="":return false
		elif state.get("ground")!=[]:return false
		if not _row(state.get("progress"),3,0,2147483647):return false
		ai=Plan.air_units(p)
		hulls=Plan.hulls(p)
	if not state.get("planes") is Array or state.planes.size()!=SLOTS*2+ai.size(): return false
	for i in state.planes.size():
		var a=state.planes[i]
		if not a is Dictionary or not integer(a.get("id"),i+1,i+1) or not a.get("s") is String or a.s not in PLANE_STATES: return false
		if not a.get("bot") is bool or not a.get("hot") is bool or not a.get("br") is bool: return false
		if custom and p.map!="sea" and i<8 and not a.bot:
			if not _valid_seat(a,i>>2):return false
		elif a.has("role") or a.has("car"):return false
		if not a.get("manual") is bool: return false
		if a.manual:
			if a.s!="air" or not _rotation(a.get("q")): return false
		elif a.has("q"): return false
		if not _row(a.get("rates"),4,-100000,100000) or not _row(a.get("cmd"),2,-1000,1000): return false
		if not integer(a.get("ng"),-10000,10000) or not integer(a.get("stall"),0,1000) or not integer(a.get("spd"),0,100000): return false
		if not _point(a.get("p")) or not _point(a.get("v")): return false
		if not integer(a.get("variant"),0,2):return false
		if not _row(a.get("a"),4,0,720) or not _row(a.get("hp"),GEAR.size(),0,1000): return false
		if a.a[1]>8 or a.a[2]>4 or a.a[3]>1:return false
		if kind=="air" and (a.a[2]>0 or a.a[3]>0):return false
		if not integer(a.get("c"),-1,4) or not integer(a.get("load"),0,2): return false
		for field in ["k","d","gen","land"]:
			if not integer(a.get(field),0,2147483647): return false
		if not integer(a.get("n"),-1,2147483647): return false
		for field in ["h","t","b","yaw","r","g","l","o","z","fuel","heat","w","power"]:
			if not integer(a.get(field),-1000000,1000000): return false
		if custom:
			var side_:int=(i>>2) if i<8 else ai[i-8][0]
			if not integer(a.get("team"),side_,side_) or not integer(a.get("base"),-2,hulls.size()-1):return false
			if a.base<0 and (i<8 or p.map=="sea"):return false
			if a.base>=0 and (hulls[int(a.base)][0]!=side_ or hulls[int(a.base)][1]!="carrier"):return false
			if i>=8 and not a.bot:return false
	var fleet:=kind=="fleet"
	if not state.get("ships") is Array or state.ships.size()!=(hulls.size() if custom else (HULLS.size() if fleet else 2)): return false
	for i in state.ships.size():
		var s=state.ships[i]
		var side:int=hulls[i][0] if custom else (i if i<2 else int(i>=5))
		if not s is Dictionary or not integer(s.get("team"),side,side) or not s.get("k") is String: return false
		if s.k!=(hulls[i][1] if custom else (HULLS[i] if fleet else "airfield")): return false
		if not _point(s.get("p")) or not _point(s.get("v")) or not _point(s.get("target")): return false
		if not s.get("sink") is bool or not _row(s.get("parts"),PARTS.size(),0,1000): return false
		if not integer(s.get("hp"),0,1000) or not integer(s.get("fire"),0,1000) or not integer(s.get("flood"),0,5000): return false
	if not state.get("shots") is Array or state.shots.size()>90: return false
	for s in state.shots:
		if not s is Array or s.size()!=5 or not s[2] is String or s[2] not in PROJECTILES: return false
		if not integer(s[0],1,2147483647) or not integer(s[1],0,1) or not _point(s[3]) or not _point(s[4]): return false
	if not state.get("events") is Array or state.events.size()>128: return false
	for e in state.events:
		if not e is Array or e.size()!=3 or not e[0] is String or e[0] not in EFFECTS or not _point(e[1]) or not integer(e[2],0,state.planes.size()): return false
	return true

static func proof(password:String,nonce:String,kind:String)->String:
	var message:=("BlueWake/%d/%s/%s"%[VERSION,nonce,kind]).to_utf8_buffer()
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256,password.to_utf8_buffer(),message).hex_encode()

static func small(msg:Array)->PackedByteArray:
	return JSON.stringify(msg).to_utf8_buffer()

static func read(packet:PackedByteArray)->Array:
	if packet.is_empty() or packet.size()>512 or packet[0]!=91: return []
	var obj=JSON.parse_string(packet.get_string_from_utf8())
	return obj if obj is Array else []

static func world(msg:Dictionary,ground=null)->PackedByteArray:
	# The v6 army packet carries its own complete lossless positional block.
	# No history, acknowledgements or previous packet are needed on late join.
	var roster:=PackedByteArray()
	var count:=0
	if ground!=null and msg.get("ground") is Array and msg.ground.size()==9:
		roster=ground.packed_units(msg.ground[1])
		if not roster.is_empty():
			count=msg.ground[1].size()
			msg=msg.duplicate()
			msg.ground=msg.ground.duplicate()
			msg.ground[1]=[]
	var raw:=JSON.stringify(msg).to_utf8_buffer()
	if raw.size()+count*8>MAX_BYTES:return PackedByteArray()
	var packet:=PackedByteArray()
	packet.resize(9 if count else 5)
	packet[0]=ARMY_WORLD if count else WORLD
	packet.encode_u32(1,raw.size()+count*8)
	if count:
		packet.encode_u16(5,count)
		packet.encode_u16(7,roster.size())
		packet.append_array(roster)
	packet.append_array(raw.compress(FileAccess.COMPRESSION_DEFLATE))
	return packet

static func decode(packet:PackedByteArray)->Dictionary:
	if packet.size()<8 or packet.size()>MAX_BYTES or packet[0] not in [WORLD,ARMY_WORLD]: return {}
	var size:=packet.decode_u32(1)
	if size<10 or size>MAX_BYTES: return {}
	var offset:=5
	var count:=0
	if packet[0]==ARMY_WORLD:
		if packet.size()<16:return {}
		count=packet.decode_u16(5)
		offset=9+packet.decode_u16(7)
		size-=count*8
		if count<1 or count>Plan.MAX_GROUND or size<10 or offset<12 or offset+3>packet.size():return {}
	var raw:=packet.slice(offset).decompress(size,FileAccess.COMPRESSION_DEFLATE)
	if raw.size()!=size: return {}
	var data=JSON.parse_string(raw.get_string_from_utf8())
	if count:
		if not data is Dictionary or not data.get("ground") is Array or data.ground.size()!=9 or data.ground[1]!=[]:return {}
		var block:=packet.slice(9,offset).decompress(count*8,FileAccess.COMPRESSION_DEFLATE)
		if block.size()!=count*8:return {}
		data.ground[1]=Array(block.to_int64_array())
	if data is Dictionary and data.get("planes") is Array and data.get("ships") is Array and data.get("shots") is Array and data.get("events") is Array: return data
	return {}

static func send(net:ENetMultiplayerPeer,id:int,data:PackedByteArray,reliable:=false):
	if net.get_connection_status()!=MultiplayerPeer.CONNECTION_CONNECTED: return
	net.set_target_peer(id)
	net.transfer_mode=MultiplayerPeer.TRANSFER_MODE_RELIABLE if reliable else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
	net.put_packet(data)

static func xyz(v:Vector3)->Array:
	return [roundi(v.x*100),roundi(v.y*100),roundi(v.z*100)]

static func vec(a:Array)->Vector3:
	return Vector3(a[0],a[1],a[2])*0.01

static func meters(parts:Dictionary,keys:Array)->Array:
	var row:=[]
	for key in keys: row.append(roundi(parts.get(key,1.0)*1000))
	return row

static func fill(parts:Dictionary,keys:Array,values:Array):
	for i in mini(keys.size(),values.size()): parts[keys[i]]=values[i]*0.001

static func aircraft(a:Dictionary)->Dictionary:
	var f=a.f
	var row:={"id":a.id,"bot":a.bot,"k":a.kills,"d":a.deaths,"s":f.state,
		"p":xyz(f.p),"v":xyz(f.vel),"h":roundi(f.heading*10000),"t":roundi(f.pitch*10000),
		"b":roundi(f.bank*10000),"r":roundi(f.rpm*100),"g":roundi(f.gear*100),
		"l":roundi(f.flaps*100),"o":roundi(f.hook*100),"c":f.cable,"z":roundi(f.ground_v*100),
		"a":[f.ammo.gun,f.ammo.rocket,f.ammo.bomb,f.ammo.torpedo],"hp":meters(f.hp,GEAR),
		"fuel":roundi(f.fuel*10000),"heat":roundi(a.get("heat",0.0)*100),
		"hot":a.get("overheated",false),"w":roundi((f.timer if f.state=="service" else a.wait)*1000),
		"n":a.seq,"gen":a.generation,"br":f.brakes,"yaw":roundi(f.rudder_angle*1000),
		"load":a.loadout,"variant":f.variant,"power":roundi(f.power*1000),"land":f.recoveries,
		"manual":f.state=="air" and f.manual_flight,
		"rates":[roundi(f.roll_rate*10000),roundi(f.pitch_rate*10000),roundi(f.yaw_rate*10000),roundi(f.slip*10000)],
		"cmd":[roundi(f.roll_cmd*1000),roundi(f.pitch_cmd*1000)],
		"ng":roundi(f.load_g*1000),"stall":roundi(f.stall*1000),"spd":roundi(f.speed*100)}
	if row.manual:
		var q:Quaternion=f.track.get_rotation_quaternion().normalized()
		row.q=[roundi(q.x*10000),roundi(q.y*10000),roundi(q.z*10000),roundi(q.w*10000)]
	if a.has("base"):
		row.base=a.base
		row.team=a.team
	return row

# Field reports are deliberately per side. The normal world snapshot is
# common to both teams. Never put both teams' request masks in one packet.
static func contact_mask(ground,team:int)->int:
	var mask:=0
	for u in ground.units:
		if u.team!=team or u.kind==2 or u.aboard or u.hp<=0:continue
		var c=u.encounter
		if not c.alert(ground.elapsed):continue
		var post:=0
		var best:=INF
		for i in ground.zones.size():
			var d:float=u.pos.distance_squared_to(ground.zones[i])
			if d<best:
				best=d
				post=i
		var shift:=post*2
		var value:=2 if c.urgent(ground.elapsed) else 1
		if value>((mask>>shift)&3):mask=(mask&~(3<<shift))|(value<<shift)
	return mask

static func frame_data(room,team:=-1)->Dictionary:
	var planes:=[]
	var ships:=[]
	var shots:=[]
	var events:=[]
	for a in room.players.values():
		var row:=aircraft(a)
		if room.kind=="sandbox" and room.ground!=null and not a.bot:
			row.role=a.role
			row.car=room.ground.driver_state(a.id) if a.role=="vehicle" else {}
		planes.append(row)
	for s in room.combat.ships:
		ships.append({"k":s.kind,"team":s.team,"p":xyz(s.pos),"v":xyz(s.vel),"sink":s.sinking,
			"hp":roundi(s.hp*1000),"parts":meters(s.parts,PARTS),"target":xyz(s.target),
			"fire":roundi(s.fire*1000),"flood":roundi(s.flood*1000)})
	for s in room.combat.shots:
		shots.append([s.id,s.team,s.k,xyz(s.pos),xyz(s.v)])
	for e in room.combat.events:
		events.append([e[0],xyz(e[1]),e[2]])
	room.combat.events.clear()
	var data:={"tick":room.tick,"time":roundi(room.elapsed*1000),"score":room.score,"winner":room.winner,
		"round":room.round_id,"planes":planes,"ships":ships,"shots":shots,"events":events,"reset":ceili(room.restart_in)}
	if room.kind=="sandbox":
		data.plan=Plan.pack(room.plan)
		data.progress=room.progress
		data.ground=room.ground.snapshot() if room.ground!=null else []
		# Optional, snapshot-local. Keep the v6 roster and its precision
		# intact for legacy readers, including when positions do not change.
		if room.ground!=null and not data.ground.is_empty():
			data.poses=room.ground.stances
			if not room.ground.dust.is_empty():
				data.dust=[]
				for spot in room.ground.dust:data.dust.append(xyz(spot))
				room.ground.dust.clear()
		if room.ground!=null and team in [0,1]:data.contacts=contact_mask(room.ground,team)
	return data

static func snapshot(room)->PackedByteArray:
	return world(frame_data(room),room.ground if room.kind=="sandbox" else null)
