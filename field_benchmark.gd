extends RefCounted
# Use real game draw calls and the live Berlin battle. Frame boundaries
# are measured in wall time, never from capped physics deltas.
const DURATION:=6.0
const WARM:=1.4
const LABELS:=["北岸集结","沿街推进","建筑坍塌"]
const CLOSE:=Rect2(1115,46,258,54)
const AGAIN:=Rect2(840,620,226,58)
const EXIT:=Rect2(1080,620,226,58)
var g
var active:=false
var previous_side:=false
var samples:=[]
var results:=[]
var phase:=0
var time:=0.0
var previous:=0
var strikes:=0
var pixels:=Vector2i.ZERO
var adapter:=""
var quality:=""
var reduced:=false
var muted:=true
var focused:=true

func _init(game):
	g=game

func begin():
	if not active:
		previous_side=g.japanese
		muted=g.sound.muted
	active=true
	g.japanese=false
	g.sound.muted=true
	g.restart(false,false,"berlin")
	g.mode="benchmark"
	g.capture()
	g.combat=true
	g.f.p=g.land.zones[0]
	g.sky.reset_budget()
	phase=0
	strikes=0
	results.clear()
	samples.clear()
	time=-WARM
	previous=0
	reduced=false
	focused=true
	pixels=g.get_viewport().get_texture().get_size()
	adapter=RenderingServer.get_video_adapter_name()
	quality=g.quality_name()
	_camera()

func close():
	active=false
	g.japanese=previous_side
	g.sound.muted=muted
	g.restart(false,true)
	g.hangar.show_page(g.hangar.SETTINGS,g.hangar.BENCH)

func input(ev:InputEvent):
	var action:String=g.keys.action(ev,"hangar")
	if action=="back" or action=="resume":
		close()
	elif action=="accept" and phase==3:
		begin()
	elif ev is InputEventMouseButton and ev.pressed and ev.button_index==MOUSE_BUTTON_LEFT:
		var p:Vector2=g.ui.get_local_mouse_position()
		if (phase==3 and EXIT.has_point(p)) or (phase!=3 and CLOSE.has_point(p)):close()
		elif phase==3 and AGAIN.has_point(p):begin()

func tick(dt:float):
	if phase>=3 or not focused:return
	var l=g.land
	g.t+=dt
	g.frames+=1
	for base in g.fields:base.step(dt)
	g.airborne_units(dt)
	g.war.step(dt)
	l.step(dt)
	g.wreckage.step(dt,g.fx)
	g.fx.step(dt,g.ships,g.cam.position)
	if phase==2 and time>0.42*strikes and strikes<6 and l.forts.monuments.blocks[0].fall<0:
		var monument=l.forts.sites[0]
		var p:Vector3=monument.frame*Vector3(-49,5,-60+strikes*22)
		var hit:Array=l.forts.trace(p+Vector3.LEFT*18,p+Vector3.RIGHT*28)
		l.hit(hit if hit.size()==3 else [p],"bomb",0)
		strikes+=1

func _camera():
	var t:=clampf(time/DURATION,0.,1.)
	var pos:Vector3=[Vector3(-580,48,-515).lerp(Vector3(-550,43,-504),t),
		Vector3(-333,44,-179).lerp(Vector3(-328,40,-213),t),
		Vector3(-212,62,-71).lerp(Vector3(-212,74,32),t)][phase]
	var focus:Vector3=[Vector3(-482,38,-575),Vector3(-301,39,-268),Vector3(-12,45,0)][phase]
	g.position=Vector3.ZERO
	g.cam.position=g.land.center+pos
	g.cam.look_at(g.to_global(g.land.center+focus),UP)
	g.cam.fov=55

const UP:=Vector3.UP

static func summary(values:Array)->Array:
	var sorted:=values.duplicate()
	sorted.sort()
	var n:=sorted.size()
	if n==0:return [0.,0.,0]
	return [n*1000./maxf(float(sorted.reduce(func(a,b):return a+b,0.)),.01),sorted[ceili(.95*n)-1],n]

func step(now:int):
	if not focused or phase>=3:
		previous=0
		return
	if previous==0:
		previous=now
		return
	var ms:float=(now-previous)*.001
	previous=now
	if ms<=0:return
	g.sky.monitor(g.low_spec)
	if time>=0.:
		samples.append(ms)
		reduced=reduced or g.sky.economy
	time+=ms*.001
	if time>=DURATION and samples.size()>0:
		results.append(summary(samples))
		samples.clear()
		phase+=1
		time=-WARM
		previous=0
		if phase>=3:return
	_camera()

func draw(ui):
	var name:="柏林  /  "+quality+"画质    %d × %d"%[pixels.x,pixels.y]
	if phase<3:
		ui.box(54,46,579,108,ui.PLATE)
		ui.txt(78,83,"性能测试     %02d / 03     %s"%[phase+1,LABELS[phase]],24,ui.IVORY,ui.bold)
		ui.txt(78,123,name,16,ui.DIM)
		ui.txt(605,123,"预热" if time<0 else "%.1f 秒"%(DURATION-time),17,ui.GOLD,ui.bold,2)
		ui.box(54,150,579*clampf((phase+time/DURATION)/3.,0.,1.),4,ui.GOLD)
		ui.draw_rect(CLOSE,ui.PLATE)
		ui.txt(1244,81,"停止测试",20,ui.IVORY,ui.bold,1)
		return
	ui.box(0,0,1440,810,Color("07151bcf"))
	ui.box(90,91,1260,629,Color("0d202af5"))
	ui.box(90,91,7,629,ui.GOLD)
	ui.txt(140,161,"柏林战区   /   性能报告",33,ui.IVORY,ui.bold)
	ui.fit(140,208,1115,name+"    ·    "+adapter,18,ui.DIM)
	for i in 4:
		ui.txt([140,556,803,1071][i],287,["采样场景","平均帧率","P95 帧耗时","采样帧数"][i],18,ui.GOLD,ui.bold)
	for i in 3:
		var row:Array=results[i]
		var y:=349+71*i
		ui.line(140,y-41,1298,y-41,ui.GRID)
		for j in 4:
			ui.txt([140,556,803,1071][j],y,[LABELS[i],"%.1f FPS"%row[0],"%.1f ms"%row[1],str(row[2])][j],23,ui.IVORY,ui.bold)
	ui.txt(140,555,"P95 表示约 95% 的采样帧不超过该耗时。数据受当前分辨率、垂直同步及 90 帧上限影响。",17,ui.DIM)
	ui.txt(140,594,"采样期间使用了减负渲染。" if reduced else "采样期间未触发自动减负。",17,ui.GOLD)
	for r in [AGAIN,EXIT]:
		ui.draw_rect(r,Color("284859"))
		ui.txt(r.get_center().x,r.position.y+37,"重新测试" if r==AGAIN else "返回设置",20,ui.IVORY,ui.bold,1)
