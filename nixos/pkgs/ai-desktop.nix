# OpenAI ChatGPT / Codex 与 Anthropic Claude 官方 Linux DEB 的 FHS 封装。
# 保留原始客户端与 Chromium namespace sandbox；ChatGPT 默认加上 fcitx 输入法与 X11 参数
# （规避 Ozone Wayland 下无法复制与中文输入问题，见 TROUBLESHOOTING.md）。
{ pkgs }:
let
  mkClient =
    {
      pname,
      version,
      url,
      sha256,
      desktopId,
      homepage,
      description,
      extraExecEnv ? "",
      extraExecArgs ? "",
    }:
    let
      payload = pkgs.stdenvNoCC.mkDerivation {
        pname = "${pname}-vendor-payload";
        inherit version;
        src = pkgs.fetchurl { inherit url sha256; };
        nativeBuildInputs = [
          pkgs.dpkg
          pkgs.gnutar
        ];
        unpackPhase = ''
          runHook preUnpack
          mkdir extracted
          dpkg-deb --fsys-tarfile "$src" | tar --extract --no-same-owner --no-same-permissions --directory extracted
          runHook postUnpack
        '';
        installPhase = ''
          runHook preInstall
          mkdir -p "$out"
          cp -a extracted/usr/. "$out/"
          test -e "$out/bin/${pname}"
          test -f "$out/share/applications/${desktopId}"
          runHook postInstall
        '';
        dontConfigure = true;
        dontBuild = true;
        dontFixup = true;
      };
    in
    pkgs.buildFHSEnv {
      name = pname;
      inherit version;
      targetPkgs =
        p:
        (with p; [
          payload
          stdenv.cc.cc
          glibc
          bash
          coreutils
          findutils
          gnugrep
          gnused
          gtk3
          glib
          gsettings-desktop-schemas
          adwaita-icon-theme
          fcitx5-gtk
          libnotify
          nss
          nspr
          at-spi2-core
          at-spi2-atk
          atk
          cairo
          cups
          dbus
          expat
          libdrm
          libgbm
          libGL
          vulkan-loader
          wayland
          alsa-lib
          libpulseaudio
          gdk-pixbuf
          pango
          fontconfig
          freetype
          openssl
          tpm2-tss
          systemd
          libusb1
          libuuid
          libsecret
          libx11
          libxcb
          libxcomposite
          libxdamage
          libxext
          libxfixes
          libxrandr
          libxtst
          libxi
          libxcursor
          libxrender
          libxscrnsaver
          libxshmfence
          libxkbcommon
          libayatana-appindicator
          zlib
          xz
          git
          xdg-utils
          curl
          util-linux
        ]);
      runScript = pkgs.writeShellScript "${pname}-launcher" ''
        ${extraExecEnv}
        exec "${payload}/bin/${pname}" ${extraExecArgs} "$@"
      '';
      extraInstallCommands = ''
        mkdir -p "$out/share"
        cp -r --no-preserve=mode ${payload}/share/applications "$out/share/"
        if [ -d ${payload}/share/icons ]; then
          cp -r --no-preserve=mode ${payload}/share/icons "$out/share/"
        fi
        substituteInPlace "$out/share/applications/${desktopId}" \
          --replace-fail 'Exec=${pname} ' "Exec=$out/bin/${pname} "
      '';
      meta = {
        inherit homepage description;
        license = pkgs.lib.licenses.unfree;
        platforms = [ "x86_64-linux" ];
        mainProgram = pname;
        sourceProvenance = [ pkgs.lib.sourceTypes.binaryNativeCode ];
      };
    };
in
{
  chatgpt = mkClient {
    pname = "chatgpt";
    version = "26.930.51102";
    url = "https://persistent.oaistatic.com/codex-app-prod/linux/deb/pool/main/c/chatgpt/chatgpt_26.930.51102_amd64.deb";
    sha256 = "637c3c94bc50f8ee33a15e2e28ec7f92a787f0943e700efe111bc0bf0d4813b4";
    desktopId = "chatgpt.desktop";
    homepage = "https://developers.openai.com/codex/app";
    description = "Official OpenAI ChatGPT / Codex desktop client for Linux";
    extraExecEnv = ''
      export GTK_IM_MODULE=fcitx
      export XMODIFIERS=@im=fcitx
    '';
    extraExecArgs = "--ozone-platform=x11";
  };

  claude-desktop = mkClient {
    pname = "claude-desktop";
    version = "2.9939.4";
    url = "https://downloads.claude.ai/claude-desktop/apt/stable/pool/main/c/claude-desktop/claude-desktop_2.9939.4_amd64.deb";
    sha256 = "3cfddb23bf2911e05e27b4ed3856b8e795df94643b2c35b59deb317cf995bca0";
    desktopId = "com.anthropic.Claude.desktop";
    homepage = "https://claude.ai";
    description = "Official Anthropic Claude desktop client for Linux";
  };
}
