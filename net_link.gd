extends RefCounted
const Wire=preload("res://net_protocol.gd")
var proposal:=[]
var peer:ENetMultiplayerPeer
var slot:=0
var kind:="fleet"
var preferred:=0
var reason:=""
var secret:=""
var status:=""
var last_tick:=-1
var frames:=[]
var last_recv:=0
var events:=[]
var last_input:=0
var receiver:=Wire.new()

func open(address:String,password:String,mode:String,team:int,config:=[]):
	close()
	proposal=config.duplicate()
	kind=mode
	preferred=clampi(team,0,1)
	last_tick=-1
	last_input=0
	reason=""
	var host:=address.strip_edges()
	var port:=Wire.PORT
	if host.count(":")==1:
		var pieces:=host.split(":")
		if not pieces[1].is_valid_int():
			reason="端口应为 1 到 65535 的整数"
			return
		port=int(pieces[1])
		host=pieces[0]
	if host.is_empty() or port<1 or port>65535 or host.contains("/") or host.contains(" "):
		reason="请输入服务器 IP 或域名，可附加端口"
		return
	if password.length()<6 or password.length()>80:
		reason="房间口令长度为 6 至 80 个字符"
		return
	last_recv=Time.get_ticks_msec()
	secret=password
	peer=ENetMultiplayerPeer.new()
	status="正在连接服务器…"
	if peer.create_client(host,port)!=OK:
		reason="连接失败，请核对地址与端口"
		close()

func close():
	if peer!=null:
		if slot>0: Wire.send(peer,1,Wire.small(["bye"]),true)
		peer.close()
	peer=null
	slot=0
	secret=""
	receiver.pending.clear()
	frames.clear()
	events.clear()

func poll():
	if peer==null: return
	peer.poll()
	var now:=Time.get_ticks_msec()
	receiver.expire(now,last_tick)
	for i in mini(48,peer.get_available_packet_count()):
		var source:=peer.get_packet_peer()
		var data:=peer.get_packet()
		if source!=1 or data.is_empty(): continue
		if data[0]==Wire.FRAGMENT:
			if slot==0: continue
			var state:=receiver.receive(data,now,last_tick,kind)
			if state.is_empty(): continue
			last_tick=int(state.tick)
			last_recv=now
			events.append_array(state.events)
			if events.size()>256: events=events.slice(-256)
			frames.clear()
			frames.append(state)
			continue
		var msg:=Wire.read(data)
		if msg.is_empty() or not msg[0] is String: continue
		if msg.size()==3 and msg[0]=="hello" and slot==0 and not secret.is_empty():
			if not Wire.integer(msg[1],Wire.VERSION,Wire.VERSION) or not msg[2] is String or msg[2].length()!=48 or not msg[2].is_valid_hex_number(false):
				reason="服务器版本不兼容，请使用同版本客户端"
				break
			status="正在验证房间口令…"
			var scope:=kind
			if kind=="sandbox":scope+="/"+str(preferred)+"/"+JSON.stringify(proposal)
			var request:=["join",kind,preferred,Wire.proof(secret,msg[2],scope)]
			if kind=="sandbox":request.append(proposal)
			Wire.send(peer,1,Wire.small(request),true)
			secret=""
		elif msg.size()==3 and msg[0]=="ok" and msg[2] is String and msg[2]==kind and slot==0 and secret.is_empty() and Wire.integer(msg[1],1,2*Wire.SLOTS):
			slot=int(msg[1])
			status="正在同步战场…"
		elif msg.size()==2 and msg[0]=="error" and msg[1] is String:
			reason="服务器未支持沙盒，请使用 0.17 新服务端" if kind=="sandbox" and msg[1]=="客户端版本不匹配" else msg[1].left(80)
			break
	if not reason.is_empty():
		close()
	elif Time.get_ticks_msec()-last_recv>9000 or peer.get_connection_status()==MultiplayerPeer.CONNECTION_DISCONNECTED:
		reason="失去服务器连接，请重新加入" if slot>0 else "连接超时，请核对地址和 UDP 端口"
		close()

func send(inputs:Array):
	if peer==null or slot<=0: return
	last_input+=1
	inputs[1]=last_input
	Wire.send(peer,1,Wire.small(inputs))
