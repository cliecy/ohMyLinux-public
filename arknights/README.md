# 明日方舟 + MAA

在作者参考工作站（Ubuntu 26.10、Hyprland、Intel i7-14700、AMD 显卡）上实测可行：跑明日方舟国服官服，并用 MAA 自动做日常。

- 安卓环境：Waydroid（容器，直接用宿主机显卡），纯净版镜像，不带谷歌服务。
- ARM 转译：libhoudini。明日方舟安装包只有 ARM 架构，x86 机器必须装。
- MAA：命令行版 maa-cli，装在 `~/.local/bin/maa`，核心与资源在 `~/.local/share/maa`。

## 系统级步骤

```bash
./install.sh
```

需要 sudo。它会：安装 adb 和 lzip；初始化 Waydroid；
通过 [waydroid_script](https://github.com/casualsnek/waydroid_script) 安装 libhoudini；
把 `maa/` 里的配置写到 `~/.config/maa`（已存在则不覆盖）。

## 用户级步骤

```bash
# maa-cli：从 https://github.com/MaaAssistantArknights/maa-cli/releases 下载后放进 ~/.local/bin
maa install                      # 下载 MaaCore 和资源

waydroid session start &         # 启动安卓会话
# MAA 要求 16:9 且不低于 720p。显示器缩放是 2，这里填 640x360，安卓里实际是 1280x720。
waydroid prop set persist.waydroid.width 640
waydroid prop set persist.waydroid.height 360
waydroid session stop && waydroid session start &

# 官服安装包：https://ak.hypergryph.com/downloads/android_lastest
waydroid app install arknights-official.apk
waydroid app launch com.hypergryph.arknights   # 首次启动要下载约 15GB 资源

adb connect 192.168.240.112:5555
```

Hyprland 里给 Waydroid 窗口加了浮动 + 640x360 的规则（`~/.config/hypr/conf/windows.lua`），
平铺会把画面拉变形。

## 日常使用

在 fish 或 zsh 里直接 `maa <任务>`（zsh 版是 [zsh/maa.zsh](zsh/maa.zsh)，`~/.zshrc` 会自动 source）。自己写的任务都在后台（systemd 用户服务 `maa-task`）无人值守、用显卡跑：
自动拉起安卓会话、连 adb、开游戏，出错最多重试 3 次，跑完弹桌面通知。关掉终端也不停。

```bash
maa daily            # 开游戏、公招、基建、刷上次的关、信用商店、领奖励
maa roguelike        # 黑流树海，默认 5 局；maa roguelike 20 打 20 局
maa collect          # 只做信用商店和领奖励
maa operbox          # 识别账号拥有的干员（干员列表要按等级从高到低排）
maa log              # 看实时日志（Ctrl+C 只退出查看）
maa status           # 看是否在跑
maa stop             # 停止
```

其余子命令照常交给 maa-cli：

```bash
maa fight 1-7        # 单独刷某一关
maa update           # 更新资源（游戏更新后先跑这个）
maa self update      # 更新 maa-cli 本身
```

### 改任务

- `~/.config/maa` 是指向本目录 [maa/](maa/) 的软链接，任务和连接配置只在仓库里改一处。
- 加新任务：往 [maa/tasks/](maa/tasks/) 放一个 `<名字>.toml`，就能 `maa <名字>`。任务里第一项放 `StartUp` 才会自动开游戏。
  各任务参数见 https://maa.plus/docs/zh-cn/protocol/integration.html
- 路由在 [fish/maa.fish](fish/maa.fish)（软链接到 `~/.config/fish/functions/`）：第一个参数是任务名或
  `log`/`status`/`stop` 就交给 [maa-task](maa-task)，否则交给 maa-cli。别的 shell 里直接用 `maa-task <任务>`。

## 用显卡跑肉鸽

肉鸽战斗时 MAA 要持续跑几个识别模型。官方 Linux 版只能用处理器推理，会占掉约 23 个核，
游戏被拖卡、怪全漏。解决办法是自己编译带 WebGPU（Vulkan）后端的 MaaCore：

```bash
./build-maacore-gpu.sh     # 编译并装到 ~/.local/share/maa-gpu，不动 maa-cli 那套
```

- 补丁来自上游未合并的 PR [#19223](https://github.com/MaaAssistantArknights/MaaAssistantArknights/pull/19223)，合并发版后就不需要自己编译了。
- `maa-gpu` 是 [maa-gpu](maa-gpu) 的软链接，放在 `~/.local/bin`。maa-cli 的 `gpu_ocr` 只能填数字，
  传不了 `webgpu:0`，所以另写了这个启动器直接调 libMaaCore。
- 实测（RX 9070 XT，RADV）：战斗中 MAA 占用从约 2280% 降到约 70%，显卡占用约 10%。
- 安卓分辨率要是实际的 1280×720。显示器缩放是 2，所以设的是 640×360：

```bash
waydroid prop set persist.waydroid.width 640
waydroid prop set persist.waydroid.height 360
```

## 备注

- 日常里的刷图打「上次作战」的关卡。新装的设备上这个记录是空的，MAA 会一直点「前往上一次作战」而卡住；
  先手动打一次想刷的关就好了。
- 基建换班最慢，整套日常约 15 分钟。
- maa-cli 自带的 `maa roguelike` 子命令不认黑流树海，所以肉鸽用自定义任务 [roguelike.toml](maa/tasks/roguelike.toml)（主题名 `BlackFlow`）。
- 开跑时游戏里进行中的局会被 MAA 放弃重开；想保留手动打的局，先打完再跑。
- 第一次进某个集成战略主题会弹新手教程，MAA 不会关，要手动点掉「关闭」再重跑。

- ufw 开着也不影响容器联网，不需要额外放行规则。
- 用 adb 直接截图时要加 `2>/dev/null`（`adb exec-out "screencap -p 2>/dev/null"`），
  否则错误输出会混进图片；MAA 的 `Waydroid` 连接配置已经处理了这一点。
- MAA 截图耗时约 110 毫秒，触控用 MaaTouch。
