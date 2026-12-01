# 一键会话切换（session-switch，总是安装）与 Steam Gaming Mode（features.gaming = true 时安装）的 NixOS 模块。
# 直接复用本仓库的 gaming-mode/ 与 session-switch/：
#   - Hyprland 单屏模式（hypr-monitor-solo）输出联动
#   - 清理 systemd --user 残留的 WAYLAND_DISPLAY
#   - 留标记由 hypr-reset-hdr 清除 gamescope 退出后的残留 HDR 信号
#   - Super+Ctrl+Alt+Shift+K/G/H 一键切 KDE / Gaming Mode / 干净重启 Hyprland
#   - Steam 菜单「切换到桌面」直接回 Hyprland（通过 Polkit 调 systemd 服务，不受 Steam bwrap 沙盒限制）
{
  config,
  lib,
  pkgs,
  username,
  profile,
  settings,
  ...
}:
let
  # features.gaming：装 Steam；纯 NVIDIA 独显直连的机器上 gamescope 会话不正常，只装桌面版 Steam、不注册 Gaming Mode 会话。
  # 核显+独显笔记本（hybrid）由核显出画面，不受影响。
  enableSteam = settings.features.gaming;
  enableGamingMode = enableSteam && (profile.gpu or "amd") != "nvidia";
  allowedSwitchTargets = [
    "hyprland"
    "kde"
  ] ++ lib.optional enableGamingMode "gaming";

  sessionDesktopDir = "${config.services.displayManager.sessionData.desktops}/share/wayland-sessions";

  sessionSwitchPkg =
    pkgs.runCommand "ohmylinux-session-switch"
      {
        nativeBuildInputs = [ pkgs.makeWrapper ];
      }
      ''
        install -Dm755 ${../../session-switch/system/usr/local/sbin/ohmylinux-session-switch} \
          $out/bin/ohmylinux-session-switch
        install -Dm755 ${../../session-switch/system/usr/lib/os-session-select} \
          $out/libexec/os-session-select

        substituteInPlace $out/bin/ohmylinux-session-switch \
          --replace-fail '#!/usr/bin/env bash' '#!${pkgs.bash}/bin/bash' \
          --replace-fail 'SESSION_DIRS=(' 'SESSION_DIRS=("${sessionDesktopDir}" '

        substituteInPlace $out/libexec/os-session-select \
          --replace-fail '#!/usr/bin/env bash' '#!${pkgs.bash}/bin/bash' \
          --replace-fail 'ohmylinux-session-switch' "$out/bin/ohmylinux-session-switch"

        wrapProgram $out/bin/ohmylinux-session-switch \
          --prefix PATH : "${
            lib.makeBinPath [
              pkgs.systemd
              pkgs.coreutils
              pkgs.util-linux
              pkgs.procps
            ]
          }"
      '';

  gamingModePkg =
    pkgs.runCommand "ohmylinux-gaming-mode"
      {
        passthru.providedSessions = [ "gamescope-session-steam" ];
      }
      ''
        mkdir -p $out/bin $out/share/gamescope-session-plus/sessions.d \
          $out/lib/systemd/user $out/share/wayland-sessions

        install -m755 ${../../gaming-mode/system/usr/bin/gamescope-session-plus} \
          $out/bin/gamescope-session-plus
        install -m755 ${../../gaming-mode/system/usr/bin/steamos-session-select} \
          $out/bin/steamos-session-select
        install -m755 ${../../gaming-mode/system/usr/bin/steamos-update} \
          $out/bin/steamos-update

        install -m755 ${../../gaming-mode/system/usr/share/gamescope-session-plus/gamescope-session-plus} \
          $out/share/gamescope-session-plus/gamescope-session-plus
        install -m644 ${../../gaming-mode/system/usr/share/gamescope-session-plus/sessions.d/steam} \
          $out/share/gamescope-session-plus/sessions.d/steam

        install -m644 ${
          # 文件名里的 @ 既不能出现在 Nix 路径字面量里，也不能出现在 store 路径名里，所以拼接后另起一个名字入库
          builtins.path {
            path = ../../gaming-mode/system/usr/lib/systemd/user + "/gamescope-session-plus@.service";
            name = "gamescope-session-plus-template.service";
          }
        } \
          $out/lib/systemd/user/gamescope-session-plus@.service
        install -m644 ${../../gaming-mode/system/usr/share/wayland-sessions/gamescope-session-steam.desktop} \
          $out/share/wayland-sessions/gamescope-session-steam.desktop

        for f in $out/bin/* $out/share/gamescope-session-plus/gamescope-session-plus \
                 $out/share/gamescope-session-plus/sessions.d/steam; do
          substituteInPlace "$f" \
            --replace-quiet '#!/usr/bin/env bash' '#!${pkgs.bash}/bin/bash' \
            --replace-quiet '#!/bin/bash' '#!${pkgs.bash}/bin/bash' \
            --replace-quiet '#! /bin/bash' '#!${pkgs.bash}/bin/bash'
        done

        substituteInPlace $out/bin/steamos-session-select \
          --replace-fail '/usr/lib/os-session-select' '/etc/ohmylinux/os-session-select'

        substituteInPlace $out/share/gamescope-session-plus/gamescope-session-plus \
          --replace-fail '/usr/share/gamescope-session-plus' "$out/share/gamescope-session-plus" \
          --replace-fail '/usr/bin/gamescope' '${pkgs.gamescope}/bin/gamescope'

        substituteInPlace $out/lib/systemd/user/gamescope-session-plus@.service \
          --replace-fail '/usr/share/gamescope-session-plus/gamescope-session-plus' \
          "$out/share/gamescope-session-plus/gamescope-session-plus"

        substituteInPlace $out/share/wayland-sessions/gamescope-session-steam.desktop \
          --replace-fail '/usr/bin/gamescope-session-plus' "$out/bin/gamescope-session-plus"
      '';
in
{
  # 注册 Steam Gaming Mode 登录会话与 systemd --user 服务单元
  services.displayManager.sessionPackages = lib.optionals enableGamingMode [ gamingModePkg ];
  # gamingModePkg 不能直接引用 sessionSwitchPkg：后者内嵌了 SDDM 的会话目录，而那个目录又包含 gamingModePkg，
  # 三者成环会让整个系统求值报 infinite recursion。改为经由 /etc 下的固定路径间接引用
  environment.etc."ohmylinux/os-session-select" = lib.mkIf enableGamingMode {
    source = "${sessionSwitchPkg}/libexec/os-session-select";
  };
  systemd.packages = lib.optionals enableGamingMode [ gamingModePkg ];

  # 开机启动 SDDM 前自动清除可能因断电/内核崩溃残留的一次性自动登录配置
  systemd.tmpfiles.rules = [
    "r /etc/sddm.conf.d/zz-ohmylinux-oneshot.conf"
    "r /etc/sddm.conf.d/99-ohmylinux-oneshot.conf"
  ];

  # 托管会话切换的系统级模板服务（跑在 PID 1 下，不会随用户会话一起被结束）
  systemd.services."ohmylinux-session-switch@" = {
    description = "ohMyLinux one-shot session switch to %i";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${sessionSwitchPkg}/bin/ohmylinux-session-switch --run %i ${username}";
    };
  };

  # 仅放行本地活跃会话中的当前用户触发已启用的固定实例（防远程 SSH 触发；在 Steam FHS bwrap 内同样生效）
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          subject.user == "${username}" &&
          subject.local && subject.active &&
          action.lookup("verb") == "start" &&
          /^ohmylinux-session-switch@(${lib.concatStringsSep "|" allowedSwitchTargets})\.service$/.test(action.lookup("unit"))) {
        return polkit.Result.YES;
      }
    });
  '';

  # 同时兼容在终端 / 脚本里通过 sudo -n 调用
  security.sudo.extraRules = [
    {
      users = [ username ];
      commands = map (t: {
        command = "/run/current-system/sw/bin/ohmylinux-session-switch ${t}";
        options = [ "NOPASSWD" ];
      }) allowedSwitchTargets;
    }
  ];

  programs.gamescope.enable = enableGamingMode;
  programs.gamemode.enable = enableSteam;

  programs.steam = lib.mkIf enableSteam {
    enable = true;
    # 把静态中文字体、mangoapp、steamos-session-select / steamos-update 一并放进 Steam FHS 环境
    package = pkgs.steam.override {
      extraPkgs =
        p:
        (with p; [
          noto-fonts-cjk-sans-static
          noto-fonts-cjk-serif-static
          wqy_zenhei
          mangohud
          systemd
          dbus
          sessionSwitchPkg
        ])
        ++ lib.optionals enableGamingMode [ gamingModePkg ];
    };
    extraCompatPackages = with pkgs; [
      proton-cachyos-bin_edge
    ];
  };

  environment.systemPackages = [
    sessionSwitchPkg
  ]
  ++ lib.optionals enableSteam [
    pkgs.mangohud # 提供 mangoapp 与 mangohud
    pkgs.protontricks
  ]
  ++ lib.optionals enableGamingMode [ gamingModePkg ];
}
