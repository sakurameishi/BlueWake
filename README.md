# 碧海归航 · Blue Wake

以 1945 年西太平洋为背景的单人 3D 舰载机游戏。驾驶舰载机从移动中的曙光号或朝凪号起飞，拦截来袭机群、攻击敌方舰队，再返回母舰挂索着舰。战场和机型为虚构设定，飞行和损伤采用简化模拟。

## 下载与试玩

从 [Windows x64 测试版](https://github.com/sakurameishi/BlueWake/releases/tag/v0.2.0-test.1) 下载 `BlueWake-0.2.0-test.1-windows-x64.zip`，完整解压，再双击 `BlueWake.exe`。请将同名的 `BlueWake.pck` 保留在程序旁边。游戏离线运行，无需安装 Godot。下载页的 Source code 供开发者使用。

| 操作 | 按键 |
| --- | --- |
| 阵营与操纵 | P 切换美日两方，F2 调节鼠标、键盘、手柄灵敏度及摇杆死区 |
| 着舰训练 | T 进入训练，H 放尾钩，L 接通进场辅助，挂索停稳后按 R 整备 |
| 舰队出击 | Enter 进入任务，按住 Shift 推满油门，按 B 松开轮刹 |
| 飞行 | 移动鼠标，W / S 调整油门，X 改平，G 收放起落架，F 收放襟翼 |
| 攻击 | 左键开炮，1 / 2 / 3 选火箭、航弹或鱼雷，右键或空格投放 |
| 辅助 | N 返航导航，V 切换视角，F1 暂停查看按键，M 开关声音，F3 切换画质 |

手柄可通过十字键、A、X、Y 选择任务、确认、切换阵营和打开设置。游戏默认静音。详见[中文飞行手册](docs/flight-manual.md)。

## 四项作战任务

主界面用 1–4 选择对舰突击、航母防空、轰炸机护航或侦察打击。原来的着舰训练仍在 T 键。所有实战都保留舰上滑跑、挂索和整备流程。

按 **O** 打开暂停计时的海空作战图。点击敌舰选择打击目标，鼠标滚轮查看无线电记录。图内按 1 巡逻、2 护航、3 侦察、4 打击、5 召回。飞行中按 1–3 仍为武器选择。待飞时可按 **J** 选择本机的混合对舰、轻装截击或低空雷击配置。

推荐先玩「长空警戒」。按 2 进入防空任务，按 O、1、O 派出巡逻机，然后推油门起飞。注意低空来袭的鱼雷攻击机，并在完成三波防御后按导航返回母舰。

[上一版 v0.1.0-test.1](https://github.com/sakurameishi/BlueWake/releases/tag/v0.1.0-test.1) 仍可用于对比测试。

## 飞行与战损

美日两方使用不同的飞机轮廓、机徽和航母甲板涂装，四项任务和训练都可选。飞行加入滚转、俯仰惯性和转弯诱导阻力，受损后进场空速随翼面状态与挂载调整。炮口火光随翼面移动，炮弹离膛后独立飞行。甲板材质减弱了规则横纹。

被击落后镜头跟随飞机坠海或撞舰。撞击会影响命中部件，产生火焰、碎片和进水。失控时可按 Enter 或手柄 A 快进，撞击后可跳到战报。

## 测试重点

- 在移动甲板上实际接地、挂索并停稳。试一次漏索复飞，再完成维修补给。
- 用机炮、火箭、航弹和鱼雷分别攻击战斗机、轰炸机和舰队。观察武器、轮机、舰桥、甲板受损后的战斗能力与舱段进水情况。
- 切换座舱和尾追视角、标准和轻量画质，检查中文显示、操控手感及帧率。

反馈请附上游戏版本、Windows 版本、显卡、操作步骤、预期与实际结果。可在[问题列表](https://github.com/sakurameishi/BlueWake/issues)提交反馈。

## 开发和复测

工程入口为 `project.godot`，使用 Godot 4.7.2 标准版和 GL Compatibility 渲染。飞机、甲板、舰艇与座舱由 GDScript 构建，海面与天空使用随工程提供的纹理和着色器。

在工程根目录用 PowerShell 执行以下命令，请将示例目录替换为实际 Godot 所在目录。

```powershell
$godot = 'C:\Tools\Godot_v4.7.2-stable_win64_console.exe'
& $godot --headless --path . --script res://tests/regression.gd
& $godot --headless --path . --script res://tests/mission.gd
& $godot --headless --path . --script res://tests/operations.gd
& $godot --headless --path . --script res://tests/handling.gd
& $godot --headless --path . --script res://tests/crash.gd
```

回归测试检查起降、操控、武器、分区损伤及任务切换。连续任务测试用固定随机种子模拟一次从起飞、投弹、击沉敌航母到挂索停稳的完整出击。新增任务测试从甲板出发，实际派遣、拦截、侦察和投弹，再飞回移动母舰挂索。两组连续飞行测试覆盖美日双方。操纵和坠毁测试还覆盖模拟手柄事件、飞机惯性、炮口跟随、坠海、撞舰与战报。无头测试不覆盖实体手柄、实际 GPU 光影、帧率或音箱回放。

## 生成 Windows 测试包

需要 Python 3.10 或更高版本和原版 Godot 4.7.2 Windows x64 程序。下方命令使用标准主程序，文件名不含 `_console`。Python 脚本只依赖标准库。

```powershell
python tools/package_windows.py --godot 'C:\Tools\Godot_v4.7.2-stable_win64.exe' --version 0.2.0-test.1
```

脚本在临时目录内构建 PCK，并将原版 Godot 程序、资源包、中文说明和引擎许可打包。它会校验解压文件、无头启动游戏并运行五套测试，通过后才在 `dist/` 生成 ZIP 及 SHA-256 校验文件。

PCK 中包含可读的 GDScript。将 ZIP 转发给测试者时，请同时考虑代码可见性。
