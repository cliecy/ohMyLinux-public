# terminal

终端模拟器与监控工具的用户层配置（NixOS 与 FHS 发行版通用，免 sudo）。`./install-user.sh` 会自动调用：

```bash
./terminal/install.sh
```

## 部署策略

| 项目 | 目标路径 | 方式 | 原因 |
|---|---|---|---|
| Alacritty | `~/.config/alacritty` | 软链接 | 纯静态配置，改本机即改仓库 |
| Ghostty | `~/.config/ghostty` | 软链接 | 纯静态配置，改本机即改仓库 |
| btop 主配置 | `~/.config/btop/btop.conf` | 首次拷贝 | btop 退出和升级时会自动重写该文件，软链会污染 Git 工作区 |
