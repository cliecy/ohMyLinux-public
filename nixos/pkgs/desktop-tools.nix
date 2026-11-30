{ pkgs }:
let
  inherit (pkgs) appimageTools fetchurl;
  fhs = appimageTools.defaultFhsEnvArgs;

  debApp = { name, version, url, hash, executable, libs, profile ? "", postExtract ? "" }:
    let
      src = fetchurl { inherit url hash; name = "${name}.deb"; };
      files = pkgs.runCommand "${name}-files-${version}" { } ''
        mkdir -p "$out"
        ${pkgs.dpkg}/bin/dpkg-deb -x ${src} "$out"
        ${postExtract}
      '';
    in pkgs.buildFHSEnv (fhs // {
      pname = name;
      inherit version profile;
      targetPkgs = p: fhs.targetPkgs p ++ libs p;
      runScript = "${files}${executable}";
      extraInstallCommands = ''
        mkdir -p "$out/share/applications"
        cp ${files}/usr/share/applications/*.desktop "$out/share/applications/"
        ln -s ${files}/usr/share/icons "$out/share/icons"
        substituteInPlace "$out"/share/applications/*.desktop --replace-quiet "${executable}" "$out/bin/${name}"
      '';
    });

  sdkVersion = "3.50.1";
  sdk = fetchurl {
    url = "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${sdkVersion}-stable.tar.xz";
    hash = "sha256-StF/yEYvvO8roZ/0p4wKFrcUf94a3YV44mfqYs25Jng=";
  };
  sdkCommand = name: pkgs.buildFHSEnv (fhs // {
    pname = name;
    version = sdkVersion;
    targetPkgs = p: fhs.targetPkgs p ++ (with p; [ clang cmake ninja pkg-config gtk3.dev git unzip xz util-linux ]);
    runScript = pkgs.writeShellScript "run-${name}" ''
      set -eu
      base="''${XDG_DATA_HOME:-$HOME/.local/share}/ohmylinux/flutter"
      dest="$base/${sdkVersion}"
      mkdir -p "$base"
      (
        flock 9
        if [[ ! -d "$dest" ]]; then
          tmp=$(mktemp -d "$base/.extract.XXXXXXXX")
          trap 'rm -rf "$tmp"' EXIT
          tar --no-same-owner -xJf ${sdk} -C "$tmp"
          mv "$tmp/flutter" "$dest"
        fi
      ) 9>"$base/install.lock"
      export PATH="$dest/bin:$PATH"
      exec "$dest/bin/${name}" "$@"
    '';
  });
in {
  wechat = let contents = appimageTools.extract {
    pname = "wechat";
    version = "4.1.13";
    src = fetchurl {
      url = "https://dldir1v6.qq.com/weixin/Universal/Linux/WeChatLinux_x86_64.AppImage";
      hash = "sha256-ZbFSuutgutjU8bjlq/gAse/WHkKUUh1pQFgQFos/wsM=";
    };
  };
  payload = pkgs.runCommand "wechat-payload-4.1.13" {} ''
    mkdir -p "$out"
    tar xf ${contents}/wechat-payload.tar -C "$out"
    test -x "$out/wechat"
  '';
  in pkgs.buildFHSEnv (fhs // {
    pname = "wechat";
    version = "4.1.13";
    targetPkgs = p: fhs.targetPkgs p ++ [ p.vlc p.libtiff ];
    runScript = pkgs.writeShellScript "run-wechat" ''
      export APPDIR=${payload}
      export PATH="${payload}:$PATH"
      exec ${payload}/wechat "$@"
    '';
    inherit (pkgs.wechat) meta;
    extraInstallCommands = ''
      install -Dm644 ${contents}/wechat.desktop "$out/share/applications/wechat.desktop"
      substituteInPlace "$out/share/applications/wechat.desktop" --replace-fail AppRun "$out/bin/wechat"
      install -Dm644 ${contents}/wechat.png "$out/share/pixmaps/wechat.png"
    '';
  });
  qoder = debApp {
    name = "qoder";
    version = "0.5.21";
    url = "https://download.qoder.com/qoder-app/releases/latest/Qoder-linux-amd64.deb";
    hash = "sha256-/3Y7g8tRGEfiw4Ugo45w3NixfWuV04rqPy2b6u8szuw=";
    executable = "/opt/Qoder/qoder";
    libs = p: [ p.nodejs p.libsecret ];
  };
  kazumi = debApp {
    name = "kazumi";
    version = "2.4.6";
    url = "https://github.com/Predidit/Kazumi/releases/download/2.4.6/Kazumi_linux_2.4.6_amd64.deb";
    hash = "sha256-Tag4ZzCSClVJROJufYwViaxo+63WoxGPhLC9PoWroQ8=";
    executable = "/opt/Kazumi/kazumi";
    # FHS 内也使用本机的 EGL 厂商和 Wayland 平台登记目录，兼容混合显卡。
    profile = ''
      export __EGL_VENDOR_LIBRARY_DIRS="''${__EGL_VENDOR_LIBRARY_DIRS:-/run/opengl-driver/share/glvnd/egl_vendor.d}"
      export __EGL_EXTERNAL_PLATFORM_CONFIG_DIRS="''${__EGL_EXTERNAL_PLATFORM_CONFIG_DIRS:-/run/opengl-driver/share/egl/egl_external_platform.d}"
    '';
    postExtract = ''
      lib="$out/opt/Kazumi/lib"
      ln -sf ${pkgs.mpv-unwrapped}/lib/libmpv.so.2 "$lib/libmpv.so.2"
      ln -s ${pkgs.jre_headless}/lib/server/libjvm.so "$lib/libjvm.so"
      ${pkgs.patchelf}/bin/patchelf --set-rpath '$ORIGIN' "$lib/libdartjni.so"
    '';
    libs = p: with p; [
      mpv-unwrapped webkitgtk_4_1 libsoup_3 libepoxy
      libayatana-appindicator libayatana-indicator ayatana-ido libdbusmenu-gtk3 mimalloc
    ];
  };
  flutter = sdkCommand "flutter";
  dart = sdkCommand "dart";
}
