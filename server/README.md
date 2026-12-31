# 碧海归航 · Linux 联机服 v0.17.0-test.1

发布的 Linux ZIP 适用 **x86_64 / amd64** 的 Linux 服务器，需要 Docker Engine 和 Compose V2。ARM 机器不能原生运行此包。无需显卡、桌面、外部数据库或单独安装 Godot。压缩包带有可离线导入的服务端镜像。Docker 启动脚本和游戏日志均不显示房间口令。

一个服务端可以同时运行航母决战、机场空战和自定义沙盒各一场，三者共用同一个 UDP 端口和房间口令，Docker 默认端口为 **27888**。只向玩家提供游戏地址（如 `example.org:27888`）和口令。不要分享宝塔管理地址、登录密码或 SSH 账号。

## 选房与升级

- **常规对战**　玩家在机库按 **8**，填地址和口令，选同一模式和阵营偏好，按 **Enter** 加入。每场 4 对 4，AI 补位。两种常规模式沿用协议 3。
- **沙盒**　客户端与服务端均使用 v0.17.0-test.1。房主在「出击 → 沙盒编辑器」设好方案，点「创建房间」，填地址和口令，选阵营后点「开设沙盒」。朋友从编辑器点「加入房间」，用相同地址和口令选边加入。每方 4 名真人，另可配置最多 8 架 AI 飞机。
- **更换方案**　同一服务器只允许一场沙盒。先创建成功的玩家提供配置，其他人不能覆盖。房主退出后战斗可继续。所有沙盒玩家离开后，房间关闭，任一持有口令的玩家可重新创建。
- **从旧版升级**　旧服可继续运行两种常规对战。要开放沙盒，请通知在线玩家，备份原编排与私有 `.env`。脚本部署可将新版解压到独立目录，沿用原 `.env` 和外部端口映射，再执行 `sh start.sh` 更新同名项目。面板部署应导入新版镜像并更新原编排的镜像标签，保留原口令和外部端口。待新进程日志同时出现 `BLUE WAKE READY` 和 `sandbox=4v4`，再让房主开房测试。

## 方式一 · 宝塔终端一条命令

1. 在宝塔文件管理中将服务器 ZIP 上传到网站公开目录之外的独立文件夹，解压后进入有 `start.sh` 的目录。
2. 在这个目录打开宝塔终端，执行下面的命令。

```sh
sh start.sh
```

脚本会校验镜像、用本机随机数生成 32 位口令、导入镜像并在后台启动。口令保存在同目录的隐藏文件 `.env`，文件只允许其所有者读写。后续执行不会覆盖已有口令。想自定义时，可在首次启动前新建 `.env`，在第一行写 `BLUEWAKE_PASSWORD=` 并紧接一个新口令，建议使用至少 16 位随机字母和数字。启动前会读取该文件。

启动成功后仍须配置下面的公网放行规则。该方式的编排项目名为 `bluewake`。请勿再用方式二重复部署。

## 方式二 · 全程用宝塔面板

1. 打开 **Docker → 本地镜像 → 导入镜像**，选择解压出的 `bluewake-server.tar`。待列表显示 `bluewake-server:0.17.0-test.1`。
2. 打开 **Docker → 容器编排 → 添加容器编排**，项目名填 `bluewake`。粘贴随包的 `docker-compose.yml`。
3. 在面板的环境变量或 `.env` 区域填写 `BLUEWAKE_PASSWORD=` 后紧接房间口令。若面板没有该区域，将 YAML 中 `BLUEWAKE_PASSWORD` 这一行双引号里的内容整体替换为自己设置的随机字母与数字。口令长度为 6 至 80 个字符。保护面板和编排的读取权限。
4. 提交并启动。容器日志中应显示 `BLUE WAKE READY udp=27888`。容器的健康检查仅表示内部端口在监听，不能证明公网访问已放行。

## 公网联机

- 在云主机安全组和服务器防火墙放行入站 **UDP 27888**。只放 TCP 或配置网页反向代理不能转发这项游戏通信。若在路由器或 NAT 后，另需把公网 UDP 端口转发到该主机。已知玩家来源 IP 时可缩小放行范围。
- 端口冲突时可把编排中的 `27888:27888/udp` 改为 `30000:27888/udp`。此时玩家连接 30000，安全组也放行 UDP 30000，容器内端口及健康检查保持原值。
- 让一位朋友从另一网络实际进房。服务器日志出现 `JOIN` 且双方能看见对方飞行，才算公网联通。两人选择不同模式会进入不同战局。
- 使用独立房间口令，勿复用其他账号密码。仅与参与测试的朋友共享。服务器没有账号系统，重启或全员离开会结束相应战局。

## 运维

用面板部署时，编辑编排或 `.env` 中的口令后重新部署。用脚本部署时，修改 `.env` 后再执行 `sh start.sh`。更新前请通知在线玩家。

在脚本部署目录可用以下命令查看状态、日志或停止服务。

```sh
docker compose -p bluewake ps
docker compose -p bluewake logs --tail=50
docker compose -p bluewake down
```

出现 `UDP bind failed` 时检查端口冲突。出现 `Set BLUEWAKE_PASSWORD` 时检查环境变量和口令长度。若镜像导入后仍提示找不到镜像，核对镜像名、版本标签及面板连接的 Docker 主机。不要在网站下载路径存放 `.env` 或私有镜像。

## 简幻欢 AIO 实例

此方式独立于 Docker。**仅限允许在私有终端显示房间口令的实例。** 每次正常启动时，`run.sh` 会在终端和专用启动日志 `join-info.log` 中显示 `play.simpfun.cn:主端口`、现有口令与加入步骤。脚本把 `room.key` 和 `join-info.log` 的权限设为 `0600`，每次启动只保留一份联机信息。普通启动日志 `startup.log` 和游戏日志 `server.log` 不记录口令。面板可能保留终端历史，请限制访问，勿公开截图或分享整个目录。

1. 在源码根目录用 Python 3.10 或更高版本运行下方命令。将指定的 v0.13.0-test.1 Linux 发布包放在当前目录即可离线构建，脚本会校验其 SHA-256，复用 Debian 基础层、Godot 和许可声明，游戏代码取自当前源码。命令生成 Docker ZIP 和一个全新的独立部署目录，后者不包含口令。

   ```sh
   python tools/package_server.py --reuse BlueWake-0.13.0-test.1-linux-amd64.zip --output dist --simpfun-dir dist/simpfun
   ```

2. 把 `dist/simpfun` 下的文件上传到实例的独立版本目录。源码中的 `server/simpfun.sh` 已随部署文件生成 `run.sh`。用旧版 `godot.gz` 时，须与新目录 `payload.sha256` 中的校验值一致。不要在面板编辑受校验的脚本。
3. 在服务器上将原有的 `room.key` 放入新目录。首次部署时单独创建此文件，写入一行 6 至 80 个字符的独立口令。脚本不会生成或更换口令。不要把该文件加入源码、发布包或校验清单。
4. 进入该目录，运行 `bash run.sh`。脚本从实例的 `SERVER_PORT` 读取主端口，校验部署文件和引擎。等终端出现 `BLUE WAKE READY` 后，按联机信息中的步骤连接。若口令泄露，更换 `room.key` 后重启实例。

## 镜像来源与授权

- [Godot 4.7.2 官方发布](https://github.com/godotengine/godot-builds/releases/tag/4.7.2-stable)，授权与第三方声明见随包的 `Godot-LICENSE.txt`。
- [Debian bookworm-slim 官方镜像源](https://github.com/debuerreotype/docker-debian-artifacts/tree/487d9833dca11a746bb161bf9c7d7277a17c41b3/bookworm/slim/oci)，软件包的授权见镜像内 `/usr/share/doc`，源码可按随包清单中的包名和版本从 [Debian 软件源](https://snapshot.debian.org/) 查阅。
- 面板操作可参阅宝塔官方的[本地镜像](https://docs.bt.cn/user-guide/docker/images)和[容器编排](https://docs.bt.cn/user-guide/docker/compose)说明。
