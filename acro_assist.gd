extends RefCounted
# Flight director for a single charged maneuver. It can only command the same
# controls a human can send. Multiplayer still simulates the aircraft on the host.
const NAMES:=["","筋斗","轴滚","桶滚"]
const HOLD:=1.2
const ALT:=[0,600,300,400]
const SPEED:=[0,450,330,360]
var g
var action:=0
var charge:=0.0
var running:=false
var message:=""
var latch:=false
var original_manual:=false
var age:=0.0
var step_name:=""
var direction:=1.0
var progress:=0.0
var phase:=0
var stable:=0.0
var reference:=Basis.IDENTITY
var last:=0.0
var boost:=false
var axes:=Vector2.ZERO
var cooldown:=0.0

func _init(game):
	g=game

func reset():
	action=0
	charge=0
	running=false
	message=""
	latch=false
	age=0
	step_name=""
	progress=0
	phase=0
	stable=0
	boost=false
	axes=Vector2.ZERO
	cooldown=0

func height()->float:
	var p:Vector3=g.f.p
	return p.y-maxf(0,g.land.terrain.height_at(p) if g.land!=null else 0)

func check(i:int)->String:
	var f=g.f
	if f.state!="air":return "离地后才能启动"
	if g.guidance:return "先按 L 退出进场辅助"
	if g.pointer.active:return "先松开滚转，等机翼收平"
	if f.gear_cmd>0 or f.flap_cmd>0 or f.hook_cmd>0 or maxf(f.gear,maxf(f.flaps,f.hook))>0.05:return "收起起落架、襟翼和尾钩"
	if height()<ALT[i]:return "离地高度需达到 %d 米"%ALT[i]
	if f.speed*3.6<SPEED[i]:return "加速至 %d km/h"%SPEED[i]
	if f.speed>160:return "减速至 576 km/h 以下"
	if absf(f.bank)>0.135 or absf(f.pitch)>0.14 or absf(f.roll_rate)>0.16 or f.stall>0.05:return "先稳住机翼，保持平飞"
	if minf(f.hp.left,minf(f.hp.right,f.hp.tail))<0.78 or f.hp.engine<0.65 or f.fuel<0.035:return "检查机翼、尾翼、发动机和燃油"
	return ""

func cancel(reason:="已接管，当前为手飞"):
	var f=g.f
	var manual:bool=running and f.manual_flight
	reset()
	latch=true
	if manual:
		f.stick=Vector2.ZERO
		f.notify(reason,2.0)

func begin():
	var f=g.f
	original_manual=f.manual_flight
	if not f.set_manual(true):return
	g.pointer.reset()
	f.stick=Vector2.ZERO
	running=true
	f.message_time=0
	reference=Basis(Vector3.UP,-f.heading)
	step_name="建立航迹"
	message=""
	age=0
	progress=0
	last=0
	stable=0
	phase=0

func finish():
	var f=g.f
	var name:String=NAMES[action]
	if not original_manual and not f.set_manual(false):return
	f.target_p=f.pitch
	f.target_h=f.heading
	reset()
	latch=true
	cooldown=2.0
	f.notify(name+"完成  /  "+("已交还手飞" if f.manual_flight else "已恢复鼠标指向"),1.8)

# Call before normal control sampling is consumed. Releasing an unfinished
# charge cancels it. A held key cannot keep spending the same charge.
func update(d:float,key:int,x:float)->bool:
	var f=g.f
	cooldown=maxf(0.0,cooldown-d)
	if f.state!="air":
		reset()
		return false
	if running:
		if not f.manual_flight or f.stall>0.55 or age>42 or height()<80 or f.gear_cmd>0 or f.flap_cmd>0 or f.hook_cmd>0 or minf(f.hp.left,minf(f.hp.right,f.hp.tail))<0.55:
			cancel("机动中断  /  立即接管飞机")
			return false
		fly(d)
		return running
	if key==0:
		action=0
		charge=0
		message=""
		latch=false
		return false
	if latch:return false
	if key!=action:
		action=key
		charge=0
		direction=-1 if x< -0.2 else 1
	message=check(action)
	if cooldown>0:message="等待 %.1f 秒"%cooldown
	if not message.is_empty():
		charge=0
		return false
	if x< -0.2:direction=-1
	elif x>0.2:direction=1
	charge=minf(HOLD,charge+d)
	if charge>=HOLD-0.0001:
		begin()
		if running:fly(d)
	return running

func fly(d:float):
	var f=g.f
	var axis:Basis=reference.transposed()*f.track
	var angle:=atan2(-axis.z.y,axis.z.z) if action==1 else atan2(axis.y.x,axis.y.y)*direction
	progress+=wrapf(angle-last,-PI,PI)
	last=angle
	age+=d
	var roll:=clampf(-f.bank*1.65-f.roll_rate*0.18,-0.85,0.85)
	var pull:=0.0
	boost=true
	var pitch:float=f.pitch
	if phase!=2 and action==1:
		# Keep the lift vector in the initial vertical plane, including
		# passage through both verticals where compass heading reverses.
		roll=clampf(1.6*axis.x.y-0.26*f.roll_rate,-0.60,0.60)
		var capacity:=pow(f.speed/f._one_g_speed(),2.0)
		var usable:=clampf((capacity*0.91-1.0)/5.35,0.0,0.92)
		pull=minf(usable,0.93 if progress<1.2 or progress>4.9 else 0.46)
		step_name="拉起" if progress<1.3 else ("过顶" if progress<3.8 else "俯冲改出")
		if progress>TAU-0.12:phase=2
	elif phase==0:
		step_name="抬头"
		pull=minf(0.78,maxf(0.16,(0.86*pow(f.speed/f._one_g_speed(),2.0)-1.0)/5.35))
		if pitch>(0.10 if action==2 else 0.225):phase=1
	elif phase==1:
		step_name=("左" if direction<0 else "右")+"滚 / "+("保持机头" if action==2 else "带杆划弧")
		var remaining:=TAU-progress
		roll=direction*clampf(remaining*2.15,0.12,0.88)
		if action==2:pull=-0.46 if axis.y.y< -0.35 else 0.0
		else:pull=0.61 if remaining>0.18 else 0.15
		if remaining<0.13:phase=2
	if phase==2:
		step_name="收平机翼"
		roll=clampf(-f.bank*1.85-0.15*f.roll_rate,-0.75,0.75)
		pull=clampf(-pitch*3.3-f.pitch_rate*0.48,-0.7,0.85)
		if absf(f.bank)<0.062 and absf(pitch)<0.055 and absf(f.roll_rate)<0.15:
			stable+=d
			if stable>0.42:
				finish()
				return
		else:stable=0
	axes=Vector2(roll,-pull)

func draw(ui):
	var f=g.f
	if action==0:
		if g.show_info and f.state=="air" and not g.navigate and not g.rear and (g.view!=1 or not g.zoom):
			ui.plaque(1094,394,314,41,Color("061d2ac9"))
			ui.txt(1251,420,"长按   4 筋斗    5 轴滚    6 桶滚",16,ui.IVORY,ui.bold,1)
		return
	var c:Color=ui.ALERT if not message.is_empty() else (ui.GOOD if running else ui.GOLD)
	var text:String=message
	if running:text=step_name+"   ·   X 接管"
	elif text.is_empty():text="继续按住 %d   ·   提前松开取消"%(action+3)
	var portion:=clampf(progress/TAU,0,1) if running else charge/HOLD
	var value:="%.0f°"%rad_to_deg(progress) if running else "%.1f / %.1f 秒"%[charge,HOLD]
	ui.plaque(478,123,484,90,Color("061b28ee"))
	ui.txt(496,154,("自动执行   " if running else "蓄力   ")+NAMES[action],18,c,ui.bold)
	ui.txt(944,154,value,18,ui.IVORY,ui.bold,2)
	ui.box(497,165,446,5,ui.GRID)
	ui.box(497,165,446*portion,5,c)
	ui.txt(497,197,text,16,ui.IVORY,ui.bold)
