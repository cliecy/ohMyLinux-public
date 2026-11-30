# zsh

zsh + oh-my-zsh + powerlevel10k。由 `./install-user.sh` 自动调用，也可以单独运行：

```bash
./zsh/install.sh
```

它会：

- 把 oh-my-zsh、powerlevel10k、zsh-autosuggestions、zsh-syntax-highlighting `git clone` 到 `~/.oh-my-zsh`（重复跑就是更新）。不走官方的 `curl | sh`，因为它会改写 `~/.zshrc`。
- `~/.zshrc` → [zshrc](zshrc)，`~/.p10k.zsh` → [p10k.zsh](p10k.zsh)，都是软链接，改家目录里的就是改仓库。
- `chsh -s zsh`，要输登录密码，重新登录后全局生效。

## 配置里有什么

- PATH：`~/.local/bin`、`~/.bun/bin`、`~/.cargo/bin`、`~/go/bin`，统一收口并自动去重。
- 插件：`git`、`sudo`（按两下 Esc 加 sudo）、`extract`、`colored-man-pages`、`zoxide`、自动建议、语法高亮。
- 装了 zoxide 时，`cd` 指向 zoxide 的 `z`。
- 会自动 source 仓库里所有 `*/zsh/*.zsh`，模块可以借此带上自己的 shell 函数。
- p10k 一开始用的是自带的 lean 样式。想换就跑 `p10k configure`，它会把结果写进 `~/.p10k.zsh`。如果它把软链接换成了普通文件，再跑一次 `./zsh/install.sh` 不行（会被当成旧文件挪成 `.bak`），要先 `mv ~/.p10k.zsh zsh/p10k.zsh` 再重跑。
- 提示符图标需要 Nerd Font，安装流程已带上 0xProto Nerd Font。
