# git-auth

让 git 通过 gh 拿 GitHub 凭据，并且只用 SSH 登录时也不卡住（NixOS 与各 FHS 发行版通用，免 sudo）。`./install-user.sh` 第 3 步会调用它；单独跑：

```bash
./git-auth/install.sh          # 写入凭据助手、把 hosts.yml 收紧到 600；token 存放的问题只提示
./git-auth/install.sh --check  # 只检查，不改；有问题退出码为 1（oml doctor 也会跑）
```

## 管哪些东西

| 项目 | 写到哪里 | 说明 |
|---|---|---|
| github.com / gist.github.com 的凭据助手 | `~/.gitconfig` `[credential "https://github.com"]` 等 | 先写一个空值清掉别处配置的助手，再写 `!gh auth git-credential` |
| gh 能否取出 token（只检查） | `~/.config/gh/hosts.yml` | 本模块要求 token 存这里（`--insecure-storage`），不存 KWallet；检查只报探测结果，不推断 token 存在哪里（见下文） |
| `hosts.yml` 权限 | 同上 | 里面是明文 token，所以 `group`/`other` 不能有权限位；写入模式执行 `chmod go-rwx`，`--check` 里不合规会报错 |

## 为什么不用 `gh auth setup-git`

它把正在运行的 gh 的绝对路径写进 `~/.gitconfig`。Ubuntu 上是 `/usr/bin/gh`，没问题；NixOS 上是 `/nix/store/…-gh-2.105.0/bin/.gh-wrapped` 这种带版本号的路径，gh 升级并垃圾回收后这个路径就没了，git 拿不到凭据。这里写成 `!gh auth git-credential`，按名字在 `PATH` 里找 gh。

## 为什么 token 不能存钱包

gh 登录时默认把 token 存进系统密码服务，本仓库里是 KWallet（`ksecretd`）。钱包在图形登录时由 PAM 解锁；只用 SSH 登录、没进桌面时，钱包是锁着的。这时 gh 去读 token，`ksecretd` 返回一个「等用户输密码」的请求，可解锁窗口没地方显示，gh 就一直等下去：`gh auth status`、`gh auth logout`，以及把 gh 当凭据助手的 `git push` / `git pull` 全都卡住。

所以登录时要加 `--insecure-storage`，把 token 存进 `~/.config/gh/hosts.yml`（文件权限 600）。代价是 token 以明文放在磁盘上。

```bash
# 前缀让 gh 连不上密码服务、立刻放弃，不再等锁着的钱包
DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent gh auth login -h github.com -p https --insecure-storage
```

已经把 token 存进钱包的话，先在本地登出（`DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent gh auth logout -h github.com`）再按上面的命令重新登录。

`--check` 探测时带着这个前缀跑 `gh auth token`，探测设有 10 秒超时，超时会单独报告。它只报告看得见的行为，不推断 token 存在哪里：

- 探测成功 → 只能说本次调用没等密码服务（当前环境里有 `GH_TOKEN`/`GITHUB_TOKEN` 时单独报，因为那只对当前进程成立）。其他 SSH 会话里能不能同样取出，需在那边单独验证。
- 探测超时 → 只能确认 gh 10 秒没返回。钱包锁着、解锁提示没地方显示是常见原因之一，但探测本身区分不了其他可能，所以提示里写成可能；登出 + 重登命令照样给出。
- 其他失败 → 不猜原因，把 gh 的原话转出来并提示跑 `gh auth status` 看当前账号（没登录、账号不对、token 在钱包里都会是这一类）。

权限单独查：只看 `group`/`other` 有没有权限位，有就报错，写入模式只执行 `chmod go-rwx`（不动 owner：`0440` 收紧后是 `0400`，用 `chmod 600` 会变成 `0600`）。`hosts.yml` 是软链接时按真文件判，不看链接自身的 777。注意 `stat` 只能看出权限位，看不出里面到底有没有 token；按本模块的约定里面就是明文，所以权限位宽就不能接受。

提示里的 `gh auth logout` 会先查 `gh auth logout --help` 有没有 `--no-revoke` 再决定带不带：Ubuntu 源的 gh 2.46.0 的 logout 帮助未列出这个选项，脚本会省略它。

没装 gh 时写入模式不报错，但会说清 gh 要从哪里装（NixOS 在 `ohmylinux.toml` 的 `packages.nix` 加 `"gh"`，其他发行版由 `./bootstrap.sh` 按各自的包名装）以及补装后重跑；`--check` 仍然返回 1。
