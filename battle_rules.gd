extends RefCounted
## Read once per game/server start. Only decimal integers can affect the battle.
const Plan=preload("res://sandbox_plan.gd")
const Armor=preload("res://armor.gd")
const SIDE:=["us","jp"]
var _values:={}

func _init(path:=""):
	if path.is_empty():
		path=OS.get_environment("BLUEWAKE_CONFIG")
		if path.is_empty():
			path=OS.get_executable_path().get_base_dir().path_join("battle.ini")
			if not FileAccess.file_exists(path):path="res://battle.ini"
	if not FileAccess.file_exists(path):return
	var block:=""
	for raw in FileAccess.get_file_as_string(path).split("\n"):
		var line:=raw.trim_prefix("\ufeff").get_slice("#",0).get_slice(";",0).strip_edges()
		if line.begins_with("[") and line.ends_with("]"):
			block=line.substr(1,line.length()-2).strip_edges()
			continue
		var pair:=line.split("=",true,1)
		if pair.size()!=2:continue
		var value:=pair[1].strip_edges()
		if value.is_empty():continue
		var key:=block+"."+pair[0].strip_edges()
		if not value.is_valid_int() or value.length()>5:
			push_warning("battle.ini 忽略无效数值 "+key)
			continue
		_values[key]=int(value)

func _number(key:String,lo:int,hi:int,fallback:int)->int:
	var n:int=_values.get(key,fallback)
	if n<lo or n>hi:
		push_warning("battle.ini 忽略超范围项 "+key)
		return fallback
	return n

func campaign(japanese:bool)->int:
	return _number("campaign."+SIDE[int(japanese)]+"_reserves",-1,98,2)+1

func defaults()->Dictionary:
	return apply(Plan.defaults())

func apply(input:Dictionary)->Dictionary:
	var p:=Plan.clean(input)
	if p.is_empty():return {}
	for side in 2:
		var t:Dictionary=p.teams[side]
		var prefix:String="sandbox_"+SIDE[side]+"."
		t.lives=_number(prefix+"reserves",-1,Plan.CAPS.lives-1,int(t.lives)-1)+1
		var wave:=_number(prefix+"wave",0,Plan.CAPS.wave,t.wave)
		if wave==0 or wave>=15:t.wave=wave
		else:push_warning("battle.ini 增援间隔应为 0 或 15–120 秒")
		var mix:=Plan.distribution(t,side)
		var custom:=false
		var total:=0
		for i in mix.size():
			var key:String=prefix+Armor.ROSTERS[side][i]
			if _values.has(key):
				mix[i]=_number(key,0,Plan.CAPS.tank,mix[i])
				custom=true
			total+=mix[i]
		if not custom:continue
		if total>Plan.CAPS.tank or (side==0 and p.mode in ["landing","fields"] and t.rifle+total==0):
			push_warning("battle.ini 装甲总数超限或无法登陆，已沿用原编制 "+prefix)
			continue
		if mix!=Plan.distribution(t,side):
			t.mix=mix
			t.tank=total
	return p
