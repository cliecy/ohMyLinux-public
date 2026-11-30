# mouse-buttons

让 compx MpandaMouse PRO（`3554:f5ab`，换种连接方式后是 `3554:f5a9`，两个都写进了配置）和 Logitech G304（`046d:4074`，走 Lightspeed 接收器）的侧键和迈从 A7 V3 Pro 的板载映射一样：

| 侧键 | 按键码 | 映射成 |
|---|---|---|
| 前侧键 | `BTN_EXTRA` | Super+Tab（Hyprland 里切到下一个非空工作区） |
| 后侧键 | `BTN_SIDE` | Super（按住就是按住 Super，比如按住再用左键拖窗口） |

迈从的映射存在鼠标自己里面。这只鼠标改用 [keyd](https://github.com/rvaiya/keyd) 在系统层面改键，所以 Hyprland、KDE、游戏模式里都生效。

```bash
./install.sh              # 装 keyd（如果还没装），写入 /etc/keyd/mpanda.conf，启用服务
./install.sh --uninstall  # 删掉映射（keyd 保留）
```

- keyd 里 `mouse1` 是 `BTN_SIDE`（后侧键），`mouse2` 是 `BTN_EXTRA`（前侧键）。`mouseback`/`mouseforward` 是另外的 `BTN_BACK`/`BTN_FORWARD`，这只鼠标不发。
- Ubuntu 包里的命令叫 `keyd.rvaiya`，服务名还是 `keyd`。出问题看 `sudo journalctl -eu keyd`。
- `[ids]` 里写的是不带前缀的 `3554:f5ab`，会接管这只鼠标的全部输入设备（它拆成了 7 个）。用 `m:` 前缀的话，侧键所在的设备会被跳过。键盘的 id 不同，不受影响。
- G304 若在 Windows 上被 G HUB 写过板载宏（侧键发 Ctrl+Win+←/→ 之类），keyd 收不到 `mouse1`/`mouse2`。先用 Piper 或 `ratbagctl <设备> button 3 action set button 4`（后侧键）、`button 4 action set button 5`（前侧键） 把侧键改回普通按键（存在鼠标里，只需做一次）。
- keyd 的鼠标支持官方标注为实验性质。如果装完光标异常，先运行 `./install.sh --uninstall`。
