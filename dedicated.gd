extends SceneTree
# Standalone authority. No game scenes, cameras, audio streams or user records.
const Room=preload("res://net_match.gd")
const Custom=preload("res://sandbox_match.gd")
const Plan=preload("res://sandbox_plan.gd")
const Wire=preload("res://net_protocol.gd")
var net:=ENetMultiplayerPeer.new()
var password:=OS.get_environment("BLUEWAKE_PASSWORD")
var rooms:={}
var rules
const Rules=preload("res://battle_rules.gd")
var users:={}
var elapsed:=0.0
var frame:=0
var rng:=Crypto.new()

func _initialize():
	var config_path:=OS.get_environment("BLUEWAKE_CONFIG")
	if config_path.is_empty():
		# In a source checkout the root ini is the player's own preset.
		# A packaged dedicated server has only its server-specific file.
		var folder:=ProjectSettings.globalize_path("res://")
		config_path=folder.path_join("server/battle.ini")
		if not FileAccess.file_exists(config_path):config_path=folder.path_join("battle.ini")
	rules=Rules.new(config_path)
	if DisplayServer.get_name()!="headless":
		quit(2)
		return
	var port:=int(OS.get_environment("BLUEWAKE_PORT")) if OS.has_environment("BLUEWAKE_PORT") else Wire.PORT
	if port<1 or port>65535 or password.length()<6 or password.length()>80:
		printerr("Set BLUEWAKE_PASSWORD (6-80 characters) and a valid BLUEWAKE_PORT.")
		quit(2)
		return
	Engine.max_fps=100
	Engine.physics_ticks_per_second=60
	net.peer_connected.connect(accept_peer)
	net.peer_disconnected.connect(forget)
	if OS.get_environment("BLUEWAKE_BIND")=="127.0.0.1": net.set_bind_ip("127.0.0.1")
	var err:=net.create_server(port,32)
	if err!=OK:
		printerr("UDP bind failed: ",error_string(err))
		quit(3)
		return
	print("BLUE WAKE READY udp=",port," fleet=4v4 air=4v4 protocol=",Wire.VERSION," build=0.22.0-test.1 sandbox=4v4")

func accept_peer(id:int):
	var nonce:=rng.generate_random_bytes(24).hex_encode()
	users[id]={"nonce":nonce,"kind":"","slot":0,"seen":elapsed,"rate":0,"closed":false,"loading":false}
	Wire.send(net,id,Wire.small(["hello",Wire.VERSION,nonce]),true)

func forget(id:int):
	if not users.has(id): return
	var kind:String=users[id].kind
	users.erase(id)
	if not rooms.has(kind): return
	var room=rooms[kind]
	room.leave(id)
	print("LEAVE ",kind," peer=",id)
	for p in room.players.values():
		if not p.bot: return
	rooms.erase(kind)

func reject(id:int,text:String):
	users[id].closed=true
	users[id].seen=elapsed
	Wire.send(net,id,Wire.small(["error",text]),true)

func packet(id:int,bytes:PackedByteArray):
	if not users.has(id) or users[id].closed: return
	var u:Dictionary=users[id]
	u.rate+=1
	if u.rate>100 or bytes.size()>512: return
	var msg:=Wire.read(bytes)
	if msg.is_empty(): return
	if u.slot>0:
		if Wire.integer(msg[0],0,0):
			if rooms[u.kind].control(u.slot,msg):
				u.seen=elapsed
				u.loading=false
		elif msg[0] is String and msg[0]=="bye":
			forget(id)
			net.disconnect_peer(id,true)
		return
	if msg.size() not in [4,5] or not msg[0] is String or msg[0]!="join" or not msg[1] is String or msg[1] not in ["fleet","air","sandbox"] or not Wire.integer(msg[2],0,1) or not msg[3] is String:
		reject(id,"客户端版本不匹配")
		return
	var kind:String=msg[1]
	var scope:=kind
	var config:={}
	if kind=="sandbox":
		if msg.size()!=5 or not msg[4] is Array:
			reject(id,"沙盒请求无效")
			return
		if not msg[4].is_empty():
			config=Plan.unpack(msg[4])
			if config.is_empty():
				reject(id,"请检查房主的沙盒方案")
				return
		scope+="/"+str(int(msg[2]))+"/"+JSON.stringify(Plan.pack(config) if not config.is_empty() else [])
	elif msg.size()!=4:
		reject(id,"请求格式不符")
		return
	var expected:=Wire.proof(password,u.nonce,scope)
	if not rng.constant_time_compare(expected.to_utf8_buffer(),msg[3].to_utf8_buffer()):
		reject(id,"房间口令不正确")
		return
	if kind=="sandbox":
		if config.is_empty() and not rooms.has(kind):
			reject(id,"尚未开设沙盒，请先让房主创建")
			return
		if not config.is_empty():
			if rooms.has(kind):
				reject(id,"沙盒已开设，请从编辑器选择加入")
				return
			rooms[kind]=Custom.new(rules.apply(config))
	elif not rooms.has(kind): rooms[kind]=Room.new(kind)
	var slot:int=rooms[kind].join(id,int(msg[2]))
	if slot==0:
		reject(id,"所选阵营已满，请切换阵营" if kind=="sandbox" else "该模式已满员，最多 8 名玩家")
		return
	u.slot=slot
	u.kind=kind
	# Initial terrain and hundreds of units are built synchronously after
	# the first snapshot. Allow this once, only on authenticated island joins.
	u.loading=kind=="sandbox" and rooms[kind].ground!=null
	u.seen=elapsed
	u.nonce=""
	print("JOIN ",kind," peer=",id," slot=",slot)
	Wire.send(net,id,Wire.small(["ok",slot,kind]),true)

func _physics_process(d:float)->bool:
	if net.get_connection_status()!=MultiplayerPeer.CONNECTION_CONNECTED: return false
	frame+=1
	elapsed+=d
	net.poll()
	for i in mini(300,net.get_available_packet_count()):
		var id:=net.get_packet_peer()
		packet(id,net.get_packet())
	for id in users.keys():
		var u:Dictionary=users[id]
		if frame%60==0: u.rate=0
		var timeout:=1.2 if u.closed else (9.0 if u.slot>0 else 6.0)
		if u.loading and not u.closed:timeout=30.0
		if elapsed-u.seen>timeout:
			forget(id)
			net.disconnect_peer(id,true)
	for kind in rooms:
		var room=rooms[kind]
		room.step(d)
		if frame%3: continue
		# Gather shots and consume events exactly once. Only the local
		# contact report differs between the two ground forces.
		var state:=Wire.frame_data(room)
		var packets:={}
		for a in room.players.values():
			if a.bot:continue
			var side:int=a.team if kind=="sandbox" and room.ground!=null else -1
			if not packets.has(side):
				if side>=0:state.contacts=Wire.contact_mask(room.ground,side)
				packets[side]=Wire.fragment(Wire.world(state,room.ground if side>=0 else null),room.tick)
			for chunk in packets[side]:Wire.send(net,a.peer,chunk)
	return false
