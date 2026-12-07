# scripts — 内部辅助脚本

这里的脚本由 `bootstrap.sh`、`install-user.sh`、`check.sh` 等入口脚本调用，**不需要手动运行**。日常操作请用仓库根目录的 `oml`。

| 文件 | 调用方 | 作用 |
|---|---|---|
| `config.sh` | 各安装脚本 | 读取 `ohmylinux.toml`（缺省项取 `ohmylinux.example.toml` 的默认值） |
| `gpu-mode.sh` | `bootstrap.sh`、`hyprland/install.sh` | 探测显卡拓扑（AMD / NVIDIA / Intel / 双显卡） |
| `check-secrets.py` | `check.sh` | 提交前扫描隐私信息和密钥 |
| `stage-live-repo.sh` | `bootstrap.sh`（Live ISO 安装） | 把仓库复制到新系统的目标目录 |
| `publish-directory.py`、`publish-app.py` | `stage-live-repo.sh`、`extras/backup.sh`、`portable-install` | 原子地替换目录 / 发布绿色软件，失败时回滚 |
