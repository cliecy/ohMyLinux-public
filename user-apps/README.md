# user-apps — 不归系统包管理器管的用户态软件

有些软件不适合交给 `apt` 或 `nixpkgs` 管理：

- 自带原位自动更新的 CLI（官方给的是 `curl … | sh` 安装方式），
- 运行时自己管理的全局工具（`bun add -g`、`uv tool install`），
- 官网只提供绿色目录、`.tar.gz` 或 `.AppImage` 的桌面软件。

本模块**不替你装任何软件**，只负责准备好它们的落脚点，在 NixOS 和各 FHS 发行版上用法相同（NixOS 上依靠 `nix-ld` 和 `steam-run` 运行预编译程序）：

```bash
# 由 ./install-user.sh 自动调用：建 ~/.local/bin、~/.local/opt，写图形会话 PATH，链接下面两个命令
./user-apps/install.sh

# 把下载好的绿色目录 / .tar.gz / .zip / .AppImage 归位到 ~/.local/opt/<app>
# （自动提取图标生成菜单项，并链接 ~/.local/bin/<app> 命令）
portable-install ~/Downloads/SomeApp-linux-x64.tar.gz
portable-install --move ./SomeApp-x64

# 并行升级已经装上的自更新 CLI 和全局包（装了哪个就升级哪个）
user-apps-up
```

可选的 `./extras/backup.sh` 会把 `~/.local/opt/manifest.tsv`、bun / uv 全局包等清单备份到仓库外的目录。
