# fcitx5

Fcitx5 用户层配置（NixOS 与 FHS 发行版通用，免 sudo），按 `ohmylinux.toml` 的 `[input]` 开关决定是否启用雾凇拼音（rime-ice）、微信输入法（wetypex）、日语（Mozc）及万象语言模型。`./install-user.sh` 会自动调用：

```bash
./fcitx5/install.sh                  # 部署配置
./fcitx5/install.sh --refresh-fcitx5 # 停掉 fcitx5 后按 [input] 重写 profile
```
