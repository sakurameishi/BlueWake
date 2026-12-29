extends RefCounted
# The coach uses the same control inputs, 60 Hz simulation and camera as
# a pilot, with the factory keyboard gain. Playback never changes settings.
const HZ:=60
const NAMES:=["筋斗","轴滚","桶滚"]
const SETTLE:=60
var playing:=false
var paused:=false
var frame:=0
var lesson:=1
var jp:=false
var rows:Array=[]
var total:=0
var observed:=false

func setup(number:int,japanese:bool):
	playing=false
	paused=false
	frame=0
	observed=false
	lesson=number
	jp=japanese
	rows.clear()
	total=0
	if number==1:
		add(360,"Shift  +  ↑","全油门，平稳拉起",true,true,false)
		add(480,"Shift","松开 ↑，保持油门过顶",true,false,false)
		add(540,"Shift  +  ↑","再拉起，带回原航向",true,true,false)
	else:
		add(78,"↑","先抬头，留出改平高度",false,true,false)
		if number==2:
			add(294 if jp else 324,"D","松开 ↑，向右压杆",false,false,true)
		else:
			add(264 if jp else 294,"↑  +  D","保持 ↑，同时向右压杆",false,true,true)
	add(SETTLE,"全部松开","收平机翼，稳住航向",false,false,false)

func add(ticks:int,keys:String,action:String,boost:bool,pull:bool,roll:bool):
	rows.append({"start":total,"ticks":ticks,"keys":keys,"action":action,"boost":boost,"pull":pull,"roll":roll})
	total+=ticks

func index(at:int)->int:
	for i in rows.size():
		if at<rows[i].start+rows[i].ticks:return i
	return rows.size()-1

func advance(game,dt:float):
	if paused or frame>=total:return
	var r:Dictionary=rows[index(frame)]
	game.f.stick=Vector2.ZERO
	game.simulate(dt,0,0.8 if r.roll else 0.0,0,0.8 if r.pull else 0.0,r.boost,false)
	frame+=1
	if frame==total:
		observed=game.school.passed
		# A demonstration can never be credited as a personal pass.
		game.school.passed=false

func draw(ui):
	var done:=frame>=total
	var step:=index(frame)
	var r:Dictionary=rows[step]
	var elapsed:int=frame-r.start
	var remain:float=(r.ticks-elapsed)/float(HZ)
	var state:="演示结束" if done else ("演示暂停" if paused else "教练演示")
	ui.plaque(32,28,454,296,Color("071d2af0"))
	ui.box(32,28,4,296,ui.GOLD)
	ui.txt(54,63,state+"    /    0%d  %s"%[lesson,NAMES[lesson-1]],22,ui.GOLD,ui.bold)
	ui.txt(463,62,("日机" if jp else "美机")+"  ·  80%",16,ui.BLUE,ui.bold,2)
	ui.line(54,80,463,80,ui.GRID)
	for i in rows.size():
		var v:Dictionary=rows[i]
		var y:=87+43*i
		var active:=i==step and not done
		var c:Color=ui.GOLD if active else (ui.GOOD if done or i<step else ui.DIM)
		if active:ui.box(49,y,419,39,Color("a5c4c91f"))
		ui.txt(60,y+26,"%02d"%(i+1),16,c,ui.digits)
		ui.txt(100,y+26,v.keys,18,c,ui.bold)
		ui.txt(455,y+26,"%.1f 秒"%(v.ticks/float(HZ)),17,c,ui.bold,2)
	ui.line(54,265,463,265,ui.GRID)
	var sub:="看机头越过地平线，留意空速" if lesson==1 else ("向左练习时，把 D 换成 A" if lesson==2 else "和轴滚的区别在于滚转时仍按住 ↑")
	ui.txt(54,300,sub,17,ui.IVORY)
	ui.plaque(195,640,1050,145,Color("061b28ee"))
	ui.txt(220,680,"按 T 亲自练习" if done else r.keys,26,ui.GOLD,ui.bold)
	ui.txt(472,679,("教练已改平" if observed else "演示结束") if done else r.action,20,ui.IVORY,ui.bold)
	ui.txt(1218,679,"%.1f / %.1f 秒"%[frame/float(HZ),total/float(HZ)] if done else "还剩 %.1f 秒"%remain,20,ui.BLUE,ui.bold,2)
	ui.box(220,698,998,8,ui.GRID)
	ui.box(220,698,998.0*elapsed/r.ticks,8,ui.GOOD if done else ui.GOLD)
	var next:="T  重置到练习起点"
	if step+1<rows.size():
		var v:Dictionary=rows[step+1]
		next="下一步    %s    /    %.1f 秒"%[v.keys,v.ticks/float(HZ)]
	ui.txt(220,744,next,17,ui.IVORY,ui.bold)
	ui.txt(1218,744,"空格  %s      P  重播      T  练习      V  视角"%("继续" if paused else ("重播" if done else "暂停")),16,ui.BLUE,ui.bold,2)
	ui.txt(720,772,"1 / 2 / 3  切换演示     ·     手柄 A 暂停，Y 重播，Back 练习     ·     Esc 返回机库",15,ui.DIM,ui.regular,1)
