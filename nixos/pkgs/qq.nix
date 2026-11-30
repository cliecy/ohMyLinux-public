# QQ：nixos-26.05 自带的 pkgs.qq 指向 QQNT/9.9.31 的旧 .deb，腾讯已下架（404）；
# 新版 QQNTV2 CDN 又要求先向 im.qq.com 换取带签名的临时链接，直接 fetchurl 会 403。
# 这里沿用 nixpkgs master 的做法（先签名再下载的固定输出派生），只替换 version/src，
# 其余打包逻辑（autoPatchelf、Wayland 输入法参数、禁用自更新）仍用 26.05 原版。
# 升级：从 nixpkgs master 的 pkgs/by-name/qq/qq/sources.nix 抄 version/url/hash 过来即可；
# 等跟进的发行版自带这个修复后，删掉本文件改回 pkgs.qq。
{ pkgs }:
let
  source = {
    version = "3.2.35-2026-11-03";
    url = "https://qqdl.gtimg.cn/qqfile/QQNTV2/9.9.37/release/816b3c79/QQ_3.2.35_261103_amd64_01.deb";
    hash = "sha256-feA4YjJ6u9FtonEwQTaYyVF3grJxlK/Fk7w6v5tV+aw=";
  };

  src =
    pkgs.runCommandLocal (baseNameOf source.url)
      {
        outputHash = source.hash;
        outputHashMode = "flat";
        nativeBuildInputs = with pkgs; [
          curl
          jq
          cacert
        ];
      }
      ''
        # https://github.com/flathub/com.qq.QQ/issues/274#issuecomment-5512982615
        signedUrl=$(
          curl -fsS --retry 3 -X POST "https://im.qq.com/http2rpc/gotrpc/noauth/trpc.qqntv2.urlsign.UrlSign/GetSign" \
            -H "Content-Type: application/json" \
            -H 'x-oidb: {"uint32_command":"0x9b8e","uint32_service_type":1}' \
            -d '{"url":"${source.url}"}' | jq -er '.data.url'
        )
        curl -fL --retry 3 -o "$out" "$signedUrl"
      '';
in
pkgs.qq.overrideAttrs (_: {
  inherit (source) version;
  inherit src;
})
