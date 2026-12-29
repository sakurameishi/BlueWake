extends RefCounted
# This observer sees the same flight state as the instruments. Only an
# explicit lesson selection or retry sets up an aeroplane over open water.
const Flight=preload("res://flight.gd")
const NAMES:=["筋斗","轴滚","桶滚"]
const STAGES:=[
	["稳翼进场","拉起爬升","过顶倒飞","下半圈改出","恢复平飞"],
	["小幅拉起","开始滚转","倒飞过渡","提前回杆","收平机翼"],
	["拉起建立高度","带杆滚转","绕过顶部","滚出下降","收平机翼"]]
var g
var active:=false
var demo=preload("res://acro_demo.gd").new()
var number:=1
var stage:=0
var result:=""
var passed:=false
var started:=false
var angle:=0.0
var previous:=0.0
var start_pos:=Vector3.ZERO
var axis:=Basis.IDENTITY
var side:=0.0
var high:=0.0
var low:=0.0
var peak_turn:=0.0
var peak_stall:=0.0
var inverted:=false
var held:=0.0
var duration:=0.0
var lost_line:=false

func _init(game):
	g=game

func start():
	g.restart(true)
	active=true
	lesson(1)

func retry():
	lesson(number)

func watch():
	lesson(number)
	demo.playing=true

func switch_lesson(i:int):
	var watching:bool=demo.playing
	lesson(i)
	demo.playing=watching

func pause_demo():
	if demo.playing:
		if demo.frame>=demo.total:watch()
		else:demo.paused=not demo.paused

func lesson(i:int):
	number=clampi(i,1,3)
	demo.setup(number,g.japanese)
	var f=g.f
	f.respot(g.home,true)
	f.p=g.home.pos+Vector3(1200,1750,-750)
	f.heading=0
	f.bank=0
	f.pitch=0
	f.target_p=0
	f.gear=0
	f.gear_cmd=0
	f.flaps=0
	f.flap_cmd=0
	f.hook=0
	f.hook_cmd=0
	f.ammo=Flight.RUNWAY_AMMO.duplicate()
	f.speed=140 if number==1 else 122
	f.power=1.0 if number==1 else 0.85
	f.rpm=f.power
	f.vel=f.forward()*f.speed
	f.since_launch=20
	f.recoveries=0
	f.set_manual(true)
	f.stick=Vector2.ZERO
	f.attitude()
	f.message_time=0
	g.guidance=false
	g.navigate=false
	g.rear=false
	g.zoom=false
	g.view=0
	g.guns_safe=true
	g.sync_model()
	g.look(0)
	start_pos=f.p
	axis=f.track
	stage=0
	result=""
	passed=false
	started=false
	previous=0
	angle=0
	high=0
	low=0
	side=0
	peak_turn=0
	peak_stall=0
	inverted=false
	lost_line=false
	held=0
	duration=0

func tick(d:float):
	var f=g.f
	if f.state!="air":
		passed=false
		result="飞行结束"
		return
	if not result.is_empty(): return
	if not started:
		if absf(f.roll_cmd)<0.045 and absf(f.pitch_cmd)<0.045 and absf(f.rudder_angle)<0.02:
			start_pos=f.p
			return
		started=true
	duration+=d
	var nose:Vector3=-f.track.z
	var relative:Vector3=axis.transposed()*(f.p-start_pos)
	var delta:=atan2(nose.dot(axis.y),-nose.dot(axis.z)) if number==1 else atan2(f.track.y.dot(axis.x),f.track.y.dot(axis.y))
	var change:=wrapf(delta-previous,-PI,PI)
	if absf(change)>0.26: lost_line=true
	angle+=change
	previous=delta
	var degrees:=rad_to_deg(angle if number==1 else absf(angle))
	high=maxf(high,relative.y)
	low=minf(low,relative.y)
	side=maxf(side,absf(relative.x))
	peak_turn=maxf(peak_turn,absf(nose.dot(axis.x)))
	peak_stall=maxf(peak_stall,f.stall)
	if f.track.y.y< -0.65 and degrees>120 and degrees<250: inverted=true
	if number==1:
		stage=0 if degrees<8 else (1 if degrees<68 else (2 if degrees<218 else (3 if degrees<325 else 4)))
	else:
		stage=0 if degrees<5 and f.pitch<0.17 else (1 if degrees<105 else (2 if degrees<235 else (3 if degrees<330 else 4)))
	if peak_stall>0.63:
		result="拉杆过猛，机翼失速。减小杆量后再试"
	elif lost_line or degrees< -45:
		result="偏离动作平面，先稳住机翼再拉杆"
	elif degrees>410 or duration>48:
		result="错过改出点，提前回杆并抵消滚转"
	elif degrees>=338 and inverted:
		if number==1 and (peak_turn>0.34 or high<160):
			result="筋斗偏出垂直平面，减少副翼和方向舵"
		elif number==2 and (side>95 or peak_turn>0.34 or high-low>225):
			result="航迹偏移太大，轴滚时少拉升降舵"
		elif number==3 and (side<85 or high<75 or peak_turn<0.24):
			result="只滚了机身。先抬头，再带住升降舵"
		else:
			var level:bool=f.track.y.y>0.96 and absf(f.pitch)<0.19 and absf(f.heading)<0.31 and absf(f.roll_rate)<0.24
			held=held+d if level and f.speed>65 else 0.0
			if held>=0.55:
				passed=true
				result="完成一圈并稳住航向，用时 %.1f 秒"%duration

func hints()->Array:
	var f=g.f
	var caps=g.keys
	var pull:String=caps.hint("pitch_up")
	var rolls:String=caps.hint("roll_left")+" 或 "+caps.hint("roll_right")
	var full:String=caps.hint("boost" if caps.classic else "throttle_up")
	if not result.is_empty():return [result,"%s 重试，或 %s / %s / %s 换课"%[caps.hint("retry"),caps.hint("lesson1"),caps.hint("lesson2"),caps.hint("lesson3")]]
	if f.p.y<450: return ["高度不足，停止滚转，先收平机翼","留足改出空间，%s 回到初始高度"%caps.hint("retry")]
	if f.stall>0.16: return ["接近失速，减小拉杆量","待速度恢复后再逐渐加大杆量"]
	if number==1:
		return [
			["保持机翼水平，%s 推满油门"%full,"速度接近 500 km/h，按 %s 平顺拉起"%pull],
			["用升降舵向上拉出垂直弧线","仰角快到 70° 时将拉杆量减至一半"],
			["倒飞时仍向座舱上方拉，保持正过载","轻拉约三四成，可间歇点按 %s"%pull],
			["俯冲可用 %s 收油，过垂直后拉杆"%caps.hint("throttle_down"),"接近地平线时逐渐松开 %s"%pull],
			["沿进场方向改出，恢复水平","稳定半秒，坡度和俯仰都要足够小"]][stage]
	if number==2:
		return [
			["约 440 km/h，点按 %s 抬头 10°"%pull,"松开升降舵，给滚转预留掉高空间"],
			["按住 %s，沿机身纵轴滚转"%rolls,"保持机头朝前，尽量少带升降舵"],
			["倒飞时机头会下沉，轻推 %s"%caps.hint("pitch_down"),"继续同向压杆，留意机头和地平线"],
			["距滚平还差约 15° 时松开 %s"%rolls,"有滚转惯性，必要时短按反向键"],
			["滚平后修正俯仰，回到原航向","稳住半秒，尽量减小航迹偏移"]][stage]
	return [
		["约 440 km/h，按 %s 抬头 15° 至 20°"%pull,"为绕轴飞行建立上升航迹"],
		["继续拉杆，同时按住 %s 滚转"%rolls,"让机头在侧面划弧，别只转机身"],
		["倒飞过顶仍需带杆，观察侧移","保持同向滚转，机头应绕回原航向"],
		["沿弧线下降，逐渐松开升降舵","机翼将要滚平前回杆，防止滚过头"],
		["反向短压副翼收平，修正航向","稳住半秒，检查是否拉出空间弧线"]][stage]

func draw(ui):
	if demo.playing:
		demo.draw(ui)
		return
	var info:=hints()
	var tint:Color=ui.GOLD if result.is_empty() else (ui.GOOD if passed else ui.ALERT)
	ui.plaque(32,28,433,296,Color("071d2aef"))
	ui.box(32,28,4,296,tint)
	ui.txt(54,61,"飞行教学    /    0%d   %s"%[number,NAMES[number-1]],21,ui.IVORY,ui.bold)
	ui.txt(441,60,"手飞",16,ui.BLUE,ui.bold,2)
	ui.line(55,80,441,80,ui.GRID)
	var label:String=STAGES[number-1][stage] if result.is_empty() else ("课目通过" if passed else "重新练习")
	ui.txt(54,114,label,21,tint,ui.bold)
	ui.txt(441,114,"%03d°"%roundi(absf(rad_to_deg(angle))),22,ui.IVORY,ui.digits,2)
	for i in 5:
		ui.box(55+78*i,132,73,5,tint if i<=stage else ui.GRID)
	ui.fit(54,174,388,info[0],18,ui.IVORY,ui.bold)
	ui.fit(54,205,388,info[1],17,ui.IVORY)
	ui.line(55,224,441,224,ui.GRID)
	ui.txt(54,257,"最大升高 %d m     横向偏移 %d m"%[roundi(high),roundi(side)],16,ui.BLUE)
	ui.fit(54,293,388,"%s 筋斗     %s 轴滚     %s 桶滚     %s 重试"%[ui.key("lesson1"),ui.key("lesson2"),ui.key("lesson3"),ui.key("retry")],16,ui.DIM,ui.bold)
	ui.plaque(250,700,940,76,Color("071d2ae8"))
	ui.fit(720,730,900,"%s 拉杆   %s 推杆     %s 滚转     %s 方向舵     鼠标保持杆量，%s 只回杆"%[ui.key("pitch_up"),ui.key("pitch_down"),ui.pair("roll_left","roll_right"),ui.pair("yaw_left","yaw_right"),ui.key("level")],17,ui.IVORY,ui.bold,1)
	ui.fit(720,759,900,"%s 教练演示    ·    %s 换课    ·    %s 重试    ·    %s 换视角    ·    %s 返回机库"%[ui.key("demo"),ui.pair("prev_lesson","next_lesson"),ui.key("retry"),ui.key("view"),ui.key("lesson_exit")],16,ui.DIM,ui.regular,1)
