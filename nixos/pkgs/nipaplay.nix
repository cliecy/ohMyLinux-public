{
  lib,
  appimageTools,
  fetchurl,
}:
let
  pname = "nipaplay";
  version = "1.10.12";

  src = fetchurl {
    url = "https://github.com/AimesSoft/NipaPlay-Reload/releases/download/v${version}/NipaPlay-${version}-Linux-amd64.AppImage";
    hash = "sha256-tqGz8AoOEdXHjquUx9DSXsmGt/0ltr51KHA4V+bVvDM=";
  };

  conflictingLibs = [
    "libglib-2.0.so.0"
    "libgobject-2.0.so.0"
    "libgio-2.0.so.0"
    "libgmodule-2.0.so.0"
    "libgdk_pixbuf-2.0.so.0"
    "libgdk-3.so.0"
    "libgtk-3.so.0"
    "libcairo.so.2"
    "libcairo-gobject.so.2"
    "libpango-1.0.so.0"
    "libpangocairo-1.0.so.0"
    "libpangoft2-1.0.so.0"
    "libatk-1.0.so.0"
    "libatk-bridge-2.0.so.0"
    "libatspi.so.0"
    "libharfbuzz.so.0"
    "librsvg-2.so.2"
    "libgraphite2.so.3"
    "libthai.so.0"
    "libdatrie.so.1"
    "libpixman-1.so.0"
  ];

  appimageContents = appimageTools.extract {
    inherit pname version src;
    postExtract = ''
      rm -f ${lib.concatMapStringsSep " " (l: "$out/lib/${l}") conflictingLibs}
    '';
  };
in
appimageTools.wrapAppImage {
  inherit pname version;
  src = appimageContents;

  extraPkgs = pkgs: [ pkgs.sqlite ];

  extraInstallCommands = ''
    install -m 444 -D ${appimageContents}/io.github.MCDFsteve.NipaPlay-Reload.desktop \
      $out/share/applications/${pname}.desktop
    install -m 444 -D ${appimageContents}/io.github.MCDFsteve.NipaPlay-Reload.png \
      $out/share/icons/hicolor/512x512/apps/${pname}.png
    substituteInPlace $out/share/applications/${pname}.desktop \
      --replace-fail 'Exec=/opt/nipaplay/NipaPlay %f' 'Exec=${pname} %f' \
      --replace-fail 'Icon=io.github.MCDFsteve.NipaPlay-Reload' 'Icon=${pname}'
  '';

  meta = {
    description = "跨平台本地弹幕视频播放器 (Flutter + Rust)，支持 Emby/Jellyfin";
    homepage = "https://nipaplay.aimes-soft.com";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
    mainProgram = "nipaplay";
  };
}
