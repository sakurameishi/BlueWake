# 碧海归航 · Blue Wake

以 1945 年西太平洋为背景的 3D 飞行游戏。单人模式下，驾驶舰载机从移动中的曙光号或朝凪号出击，拦截机群、攻击舰队、支援地面部队。联机模式下，和朋友从航母或陆地机场起飞，展开 4 对 4 对战。战场和机型为虚构设定，飞行和损伤采用简化模拟。

## 下载与试玩

从 [v0.12.1-test.1 发布页](https://github.com/sakurameishi/BlueWake/releases/tag/v0.12.1-test.1) 下载 `BlueWake-0.12.1-test.1-windows-x64.zip`，完整解压，再双击 `BlueWake.exe`。请将同名的 `BlueWake.pck` 保留在程序旁边。单人模式可离线运行，无需安装 Godot。仅开服者需要另下 Linux 服务端包。

## 默认操作

| 操作 | 按键 |
| --- | --- |
| 阵营与操纵 | 机库按 P 切换阵营，F2 调节灵敏度和死区，再按 K 编辑键位 |
| 起飞 | 机库按 1 开始「破晓行动」。按住 Shift 逐渐加到满油门，按 B 松轮刹，离舰后按 G 收轮、F 收襟翼 |
| 飞行 | W 抬头，S 低头，Q / E 左右滚转，A / D 左右蹬舵。Ctrl 收油门，滚轮微调 |
| 改平与切换 | X 渐进改平，空中按 R 切换直操与鼠标指向 |
| 武器 | 左键机炮。Z / C 循环有弹的挂载，或按 1 / 2 / 3 选火箭、航弹、鱼雷。右键或空格投放 |
| 观察 | V 切换视角，U 放大，按住 K 后视，N 返航导航 |
| 着舰训练 | 机库按 T，默认指向飞行。H 放尾钩，L 接通进场辅助，挂索停稳后结算 |
| 联机对战 | 机库按 8，填地址和房间口令，选模式和阵营偏好，Enter 连接 |
| 界面 | F1 单人暂停，M 开关声音，F3 切换画质。游戏默认静音 |

## v0.12.1-test.1 岛战曳光

硫磺岛和冲绳的高炮、步兵与坦克防空机枪、支援巡洋舰每发实弹后多两道跟进曳光。新增曳光只表现连续射击，不判伤，不增加空爆和炮声。单发命中威力、机体各部件损伤和海空战规则维持上版。

## v0.12.0-test.1 岛屿攻防

- 硫磺岛和冲绳每局约 12–16 分钟。主动支援、稳住圈内优势可以加快推进。失去优势会延长争夺。
- 每个据点首轮支援后，第三波起再支援一次。可以亲自攻击，或调兵到位、指挥舰炮或友机命中。重复点同一位置不会增加战果。
- 日方可以退守。三处全失才因失守战败，打完三处后保住任一阵地即获胜。作战图会保留每处阵地的结果。
- 岛上高炮、步坦防空机枪和支援巡洋舰的弹幕加密，单发伤害降低。仅专职高炮在远距离偶尔定时空爆。海战和联机平衡不变。

## v0.11.0-test.1 键盘直操与自定义按键

默认直操时，先按 **Q** 或 **E** 压翼，松开后仍保留坡度，再轻拉 **W** 转弯。持续压翼可以连续横滚。按 **X** 会逐渐收平机翼和机头，操作舵面可中断。要用鼠标指向或接通母舰进场辅助，先稳住姿态并恢复空速，再按 **R** 切换。切换驾驶方式会保留当前键位。

在操纵设置按 **K** 或手柄 **X**，可为每个动作分配两组键鼠输入和一个手柄输入。点击对应的 **×** 可逐项解绑。选择「使用经典布局」可恢复旧键位并默认使用鼠标指向。切换预设会覆盖自定义绑定。

单人和联机合计前五次出击显示操作引导。机库改键后下一次出击重显，单人战斗中改键则在本局重显。训练和教学始终保留引导。详见[中文飞行手册](docs/flight-manual.md)。

## 多阶段战役

五项海空任务按约 8–12 分钟设计，两项岛屿任务约 12–16 分钟，实际时长取决于攻击速度、伤亡与指挥。主攻、侦察和舰队战迎战三支编队。防空有八波来袭，护航有三批轰炸机。美日两条岛屿战线都要在三个据点分别应对四轮攻防。每关含首架共三条命，战斗中仍可返舰换机。

## 手飞与机动教学

机库按 **9** 进入高空教学，按 **1 / 2 / 3** 练筋斗、轴滚和桶滚，**P** 看教练实飞，**空格** 暂停或继续，**T** 回到起点亲自练习。每段演示显示当前按键、剩余秒数和下一步。详见[手飞与机动练习](docs/flight-manual.md#手飞与机动练习)。

## 自动换机与联机对战

**单人实战返航**。当任务还在进行且母舰可用时，真正挂索并停稳后会黑屏 1 秒，再从起飞位接手一架完好、满油、满弹的新机。战况、战果、挂载配置与备用机数量保留。松开轮刹前可以重新选择挂载。通场、擦地和漏索均不补给。着舰训练和胜利后自选返舰在挂索停稳时直接结算。

**和朋友联机**。机库按 **8**，输入同一台服务器的 IP 或域名、房间口令，选同一种模式。默认使用 UDP 27888，若房主修改过外部端口，填写形如 `example.org:30000` 的地址。房间口令为 6 至 80 个字符，客户端不保存。服务器按阵营偏好和人数分队，空位由 AI 补齐。

| 模式 | 目标 | 起降 |
| --- | --- | --- |
| 航母决战 | 保护己方航母，击沉敌方航母 | 舰上滑跑，返舰放下起落架、襟翼和尾钩，挂索停稳 |
| 机场空战 | 每击落一架敌机得 1 分，先到 20 分获胜。10 分钟到时，得分高的一方获胜，同分为平局 | 从有高炮守卫的机场起飞。机炮 720 发、火箭 4 枚。手动进场，放下起落架和襟翼，接地后按住 B 或手柄 A 刹停，无需尾钩 |

联机安全降落停稳后黑屏 1 秒换机。坠毁后等待 10 秒重生，起飞位被占用时排队等候。**O** 或手柄 **Back** 查看战绩，**V** 切换视角，**Esc** 呼出退出确认，对战持续进行。

**Linux 开服**。本次沿用原联机协议。从 [v0.11.0-test.1 发布页](https://github.com/sakurameishi/BlueWake/releases/tag/v0.11.0-test.1) 下载 `BlueWake-0.11.0-test.1-linux-amd64.zip`。在装有 Docker Engine 和 Compose V2 的 Linux x86_64 主机上解压，在含有 `start.sh` 的目录执行 `sh start.sh`。两种模式各一场 4 对 4，共用一个 UDP 端口。按 [Linux 部署说明](server/README.md) 配置面板、放行 UDP 端口并从外网验证连接。

## v0.7.0-test.1 空地协同与航母轮换

- 首次离舰后，友军依次滑跑起飞，按战况补充巡逻、护航、侦察和攻击编队。友机完成任务或受损后返航，进场冲突时复飞让出甲板，挂索停稳后入库整备。
- 标准模式的交战高峰目标为双方各 6–10 架。作战图统计在空友机与回收架次。甲板损伤、任务阶段、战损和补给会改变数量。F3 轻量模式减少新派机和地面增援。
- 友机自动攻击护航舰。指定旗舰时，打开海空作战图，点选敌航母后按 **4**。按 **5** 召回友机，暂停自动派机 65 秒。
- 硫磺岛和冲绳加入双方对地扫射与投弹。打开陆战图按 **6** 呼叫双机前往争夺区。部分步兵和坦克装有近防机枪，可从图上小尖角识别。低空攻击时避开枪口一侧。
- 训练保留单机起降。实战中的备用机仍与友机库存分开。

## v0.6.0-test.1 友军协同与备用机

- 每个作战任务可用 3 架飞机。飞机坠毁后按 Enter 或手柄 A 换机，保留战场进度，从母舰重新起飞。母舰失去作业能力、阵地失守或护航目标全损仍会失败。
- 达成目标立即记录胜利，按 Enter 结算或按 R 继续返舰。返舰过程中失事不会撤销胜利。训练需实际挂索停稳。
- 对舰任务分批击沉敌方航母。防空时主动拦截或按 O 派巡逻机，护航每批至少护回一架。侦察需要逐区确认航母。岛屿战役每区都需要玩家开火或指挥。
- 首次离舰后友军自动提供空中支援，起飞前手动下达的空中命令优先。友军分配拦截目标，攻击机逐枚瞄准。地面步兵和坦克协同争夺据点，守军保留后方驻防兵力。
- 稳定转速下仅用一条主引擎录音，调整油门时平滑衔接。同速伴飞不再反复触发掠过声。

## v0.5.0-test.1 着舰机构与座舱光学瞄具

- 两架玩家机的主轮和尾轮独立转动，压缩量由轮轴相对甲板的实际位置决定。落舰时机身随减震行程下沉、回弹。离舰后车轮保留转动惯性，收轮时舱门、轮腿和尾轮依次动作。
- 尾钩受甲板限制，接地滑跑时在移动甲板坐标中检查钩口扫过的三维空间。阻拦索穿过钩口再沿两侧拉出，回收时先退索再收钩。
- 按 V 进入座舱。0 选择机炮瞄具，1 / 2 / 3 选择火箭、航弹、鱼雷。U 靠近镜片，空中选择航弹再按 U 使用独立下视镜。Y 切换光学辅助，[ 和 ] 调整当前瞄具。I 精简仪表。
- 座舱使用实体支架、调节轮和镜片。刻线按观察方向计算，并受镜片边缘裁切。投弹镜内实时渲染另一视角，退出时停止额外渲染。预测点使用游戏当前挂点和弹道，不更改实际发射方向或自动投放。
- 详见[飞行手册](docs/flight-manual.md)。

## v0.4.0-test.3 飞行舵面与舰岛细化

- 两款玩家机都能在起飞前试舵。保持轮刹，按 Q / E 观察左右副翼反向偏转，按 W / S 看升降舵同步向上或向下，F 收放内侧襟翼。起飞前确认襟翼已放下。副翼和升降舵逐步偏转，在挂索制动和停稳后回中。
- 副翼、襟翼和升降舵补齐边缘和铰接处的几何结构。襟翼的中段沿实际转轴运动。指向模式下，松开转向后自动收坡会短时反打副翼。
- 曙光号新增外挑飞行管制室、露天观察位、烟囱检修平台和排汽管组。朝凪号增设独立的后部管制室和测距平台，沿舷通道跨过双弯烟道内侧。两舰都增加信号旗、舷梯、瞭望设备、救生圈和管线。近景小件随投影尺寸缩小而简化。
- 修正穿过舰桥玻璃的斜撑、舷梯和舷窗重合、航母副炮损毁后脱离炮座的问题。原有舰名、载机操控增益、任务规则和武器配置不变。

## v0.4.0-test.2 舰岛支承与方向舵

- 曙光号和朝凪号的舰岛下增加了钢制舷台、支承肋和连续底座。调整了甲板边灯和朝凪号的弯烟道。舰桥损伤后，烟道仍由船体支承。
- 美日两款自机都把垂尾后缘拆成独立方向舵。停在甲板上，按 **A / D** 或左右推手柄右摇杆，可以看到舵面和尾号一起偏转。
- 平飞时小幅移动鼠标，航向误差在约 5.5° 内由方向舵微调，转大弯再逐渐压翼。手动踩舵优先。右坡度下左舵抬头、右舵压头，左坡度下相反。松舵后侧滑逐渐消退。
- 两方独立检查包括舵面铰链、机炮瞄线、左右坡度、尾翼受损、整备复位和舰岛远近景支承。

## v0.4.0-test.1 岛屿战役

- 按 **P** 选美军登陆或日军防守，**6** 飞往硫磺岛，**7** 飞往冲绳岛。美军掩护地面部队逐段占领，日军依次防御三处阵地，丢掉一处可以退守。完成三阶段后可自选返舰。
- **O** 暂停查看战场，点地面指定位置。**1 / 2 / 3** 调步兵、调坦克、呼叫三发舰炮，**4 / 5** 护航、召回，**6** 呼叫对地支援。**R** 回到当前目标。**V** 近看选点，左键拖动环视，滚轮缩放。飞行中 **1 / 2** 选择火箭、航弹。
- 机库、碉堡、木屋与沙袋可局部破坏。承重段失效会牵连屋顶，油罐殉爆可扩大弹坑。爆坑改变地面高度，残墙继续遮挡射线，坦克和步兵会在起伏地面上行动。
- 地形与战线按飞行节奏压缩。玩家驾驶舰载机，地面单位由 AI 执行命令。碎片数量受限，落地瓦砾只作视觉表现。

## v0.3.0-test.2 舰艇与甲板作业

美日两方的航母、战列舰、巡洋舰和驱逐舰各有轮廓。美式舰桥采用斜面塔楼，日式舰桥有层叠挑台。曙光号的高舰岛带独立烟囱，朝凪号采用低舰岛和右舷弯烟道。原有舰名、炮位、武器数量和任务目标保持不变。

近看可见装甲炮盾、炮根防水套、分段身管、炮膛、测距仪、舷窗与桅楼索具。远景简化小零件。起飞时横索放平，两舷保留导索滚轮。进场时索自动升起，仍需按 H 放下尾钩。挂索后钢索随钩爪移动，换机时自动回收。

## v0.3.0-test.1 舰队决战与战场声音

主界面按 **5** 出击。双方各七艘战舰，护航舰会机动选敌、展开侧舷齐射、发射扇形鱼雷和规避来袭鱼雷。用 **O** 查看舰队航迹、交火方向和水面鱼雷。可直袭各支编队的航母，击沉三艘后可选择返回本舰挂索。保住己方战列舰可得额外一星。

按 **M** 开启声音。十八段原创音效素材由 OpenAI Sound 生成，经过裁剪、环接和混音，随游戏离线分发。主炮、弹着水柱、爆炸和防空近炸均来自游戏事件。传播延迟、方位和远距滤波随飞行变化，近爆会压低背景声。俯冲风噪随空速和下沉率变化，临近机群按相对运动改变音调。

慢车、中转和全功率录音随转速切换，另有较轻的桨叶风切声。发动机受损会断续失火，停车后螺旋桨随来流空转。滑跑、接地、刹车、起落架和襟翼作动、尾钩锁止、整备、海浪、舰船轮机与近处火场都有对应声音。机身抖振、无线电静噪和空弹仓等短音效由游戏生成。

## 五项海空任务

主界面用 1–5 选择对舰突击、航母防空、轰炸机护航、侦察打击或舰队决战。原来的着舰训练仍在 T 键。单人实战均可舰上滑跑、挂索返舰和自动换机。

按 **O** 打开暂停计时的海空作战图。点击敌舰选择打击目标，鼠标滚轮查看无线电记录。图内按 1 巡逻、2 护航、3 侦察、4 打击、5 召回。飞行中按 1–3 仍为武器选择。待飞时可按 **J** 选择本机的混合对舰、轻装截击或低空雷击配置。

推荐先玩「长空警戒」。按 2 进入防空任务，起飞后巡逻机自动跟进。注意低空来袭的鱼雷攻击机，完成八波防御后可结算或返舰。

v0.12.1-test.1 客户端沿用 v0.11.0-test.1 的联机服务端。以往开发记录可查看 Git 提交历史。

## 飞行与战损

美日两方使用不同的飞机轮廓、机徽和航母甲板涂装，七项任务和训练都可选。飞行加入滚转、俯仰惯性和转弯诱导阻力，受损后进场空速随翼面状态与挂载调整。炮口火光随翼面移动，炮弹离膛后独立飞行。甲板材质减弱了规则横纹。

被击落后镜头跟随飞机坠海或撞舰。撞击会影响命中部件，产生火焰、碎片和进水。失控时可按 Enter 或手柄 A 快进，撞击后可跳到战报。

### v0.2.0-test.6 指向飞行与转弯

鼠标小幅移动时，飞机用方向舵配合轻微侧倾修正航向。大角度转弯会逐渐压低一侧机翼，机头沿弧线切入，接近目标时提前收坡。机外镜头略微滞后，座舱和放大视角仍跟随炮口。

在鼠标指向模式下短按 **Q / E** 或小幅左右推左摇杆可压翼转向，松开后开始收坡。用 **A / D** 或右摇杆左右微调航向，适合对准目标或甲板中线。接手后横移鼠标，可从当前航向重新指向。低于下滑道时，进场辅助会先恢复空速，在升力足够时允许小幅爬升。

### v0.2.0-test.5 舰艇战损与沉没

火箭弹在近水线处留下破口，弹药库殉爆会喷出火星与碎片。鱼雷在舷侧激起水柱，航弹会在飞行甲板上留下焦痕。多个命中位置可分别燃烧，后续命中检测会跟随舰体姿态。

破口大小与命中侧决定横倾，五个舱段的积水分布决定舰艏或舰艉先下沉。失去浮力后，没入水中的舱室继续进水，火焰随起火点没入海面而熄灭。舰体消失后仍有短暂的泡沫和水纹。武器威力与判沉阈值保持不变。

### v0.2.0-test.4 击落与撞击画面

失控飞机的火焰从受损位置拖出，烟迹沿航迹逐渐散开。入水时，水花沿飞行方向展开，镜头随水柱抬升，再回到漂浮的残骸上。撞舰时能看到短暂闪光、飞散的碎片和持续燃烧的火焰。航母飞行甲板上的焦痕跟随撞击点，靠近边缘时会缩小。

复查机炮时，可在机外视角滚转并连续开火。左右机翼的炮口依次闪亮，曳光弹离膛后继续向前飞。此版延续原有炮口跟随机制和弹道。

### v0.2.0-test.3 甲板投影稳定性

本机、舰艇和相机共用随飞机水平移动的渲染原点，避免待飞和挂索停稳时，甲板上的机影因航母前进而不停跳动。实时投影保留，滑跑、离舰和返航时仍随飞机位置和姿态变化。海浪从模拟坐标取样，航母仍在海面上航行。此次调整不改变飞行和作战规则。

用标准画质在起飞位保持轮刹，观察尾翼下方和右翼外侧的投影边缘。按 T 进入训练，H 放钩，L 接通进场辅助，在挂索减速时复查投影。

### 机身波纹修复

标准画质下，自机机身和机翼保留直接光照、反光及投向甲板的阴影，停止接收实时阴影贴图，避免近距离跟机时出现游动的明暗斜纹。舰岛等物体的阴影也不会投到自机表面。友机、敌机和甲板仍接收场景阴影。近距离阴影分辨率提高，阴影贴图总尺寸保持不变。

## 测试重点

- 在单人任务中先漏索复飞，随后挂索停稳。确认黑屏 1 秒后得到新机，备用机数量不变。再到训练里验证挂索停稳直接结算。
- 两位玩家连接同一地址并选同一模式，查看战绩、击落和重生。切换模式后再试机场滑跑、无钩刹停换机及航母挂索。
- 用机炮、火箭、航弹和鱼雷分别攻击战斗机、轰炸机和舰队。观察武器、轮机、舰桥、甲板受损后的战斗能力与舱段进水情况。
- 切换座舱和尾追视角、标准和轻量画质，检查中文显示、操控手感及帧率。

反馈请附上游戏版本、Windows 版本、显卡、操作步骤、预期与实际结果。可在[问题列表](https://github.com/sakurameishi/BlueWake/issues)提交反馈。

## 开发和复测

工程入口为 `project.godot`，使用 Godot 4.7.2 标准版和 GL Compatibility 渲染。飞机、甲板、舰艇与座舱由 GDScript 构建，海面与天空使用随工程提供的纹理和着色器。

在工程根目录用 PowerShell 执行以下命令，请将示例目录替换为实际 Godot 所在目录。

```powershell
$godot = 'C:\Tools\Godot_v4.7.2-stable_win64_console.exe'
& $godot --headless --audio-driver Dummy --path . --script res://tests/regression.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/mission.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/operations.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/wing_ai.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/air_battle.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/deck_cycle.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/air_support.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/field_aa.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/sortie_state.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/handling.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/direct_flight.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/bindings.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/binding_editor.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/hint_policy.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/rudder.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/acro.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/acro_view.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/acro_demo.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/pointer_roll.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/sea_campaign.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/flight_surfaces.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/crash.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/naval.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/audio.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/engine.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/ambience.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/surface.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/fleet.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/wires.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/landing_gear.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/optical_impact.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/cockpit_optics.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/ship_detail.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/fortifications.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/land.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/island_sortie.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/runway.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/net_combat.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/net_match.gd
& $godot --headless --audio-driver Dummy --path . --script res://tests/net_fragments.gd
```

直操、按键、编辑器和引导测试分别输出 `DIRECT FLIGHT`、`BINDINGS`、`BINDING EDITOR`、`HINT POLICY`。

回归测试检查起降、操控、武器、分区损伤及任务切换。连续任务测试用固定随机种子模拟一次从派遣护航、起飞、投弹、击沉敌航母到挂索停稳的完整出击。测试驾驶员会根据发动机损伤和进场速度调整油门。方向舵测试另行覆盖左右各 36 米横偏、尾翼受损时的进场。新增任务测试从甲板出发，实际派遣、拦截、侦察和投弹，再飞回移动母舰挂索。两组连续飞行测试覆盖美日双方。操纵和坠毁测试还覆盖模拟手柄事件、飞机惯性、炮口跟随、坠海、撞舰与战报。舰艇测试覆盖鱼雷解保、左右舷对称命中、舱室进水、倾斜甲板命中、火势熄灭及击沉计数。模型测试核对两方各舰的几何、炮口位置和单舰损伤隔离。阻拦索测试检查起飞收索、钩眼对位、漏索复飞和整备回收。舰队测试追踪双方选敌、齐射、鱼雷实弹命中与规避，并分别飞完两方的旗舰突击任务。声音测试校验十八段采样、转速过渡与引擎损伤、甲板机械动作与立体声总线。无头测试不覆盖实体手柄、实际 GPU 光影、帧率或音箱回放。

跑道测试检查滑跑、着陆制动、复飞和一秒换机。联机战斗与比赛测试在本地模拟两种模式，不访问公网。服务器的实际连通性请按 [Linux 部署说明](server/README.md) 单独验证。

单独执行以下回环测试可检查真实 UDP 通信。测试程序会在 127.0.0.1 的临时端口上启动独立服务端，用一次性口令检查双房分队与开火、满员与掉线补位、机库连接与飞行。运行结束后测试进程会关闭。

```powershell
python tools/test_network.py --godot $godot --script net_loop
python tools/test_network.py --godot $godot --script net_capacity
python tools/test_network.py --godot $godot --script net_play
```

## 生成 Windows 测试包

需要 Python 3.10 或更高版本和原版 Godot 4.7.2 Windows x64 程序。下方命令使用标准主程序，文件名不含 `_console`。Python 脚本只依赖标准库。

```powershell
python tools/package_windows.py --godot 'C:\Tools\Godot_v4.7.2-stable_win64.exe' --version 0.12.1-test.1
```

脚本在临时目录内构建 PCK，并将原版 Godot 程序、资源包、中文说明和引擎许可打包。它会校验解压文件、无头启动游戏并运行打包测试，通过后才在 `dist/` 生成 ZIP 及 SHA-256 校验文件。可追加 `--jobs 3` 并行运行测试。

PCK 中包含可读的 GDScript。将 ZIP 转发给测试者时，请同时考虑代码可见性。
