{
  # devbox のカタログに Node.js 24.23.0 以降が入るまでの一時的な定義。
  # ソースからのビルドは長くかかるため、nodejs.org の公式バイナリを使う。
  # カタログの corepack は自分用の古い Node.js に固定されていて、yarn がその版で動いてしまう。
  # そのため corepack もここに含め、同じ Node.js で動かす（版は CI と Dockerfile に合わせる）。
  # 入ったら devbox.json を nodejs-slim と corepack の指定へ戻し、このディレクトリを削除する。
  description = "Node.js 24.23.0 and Corepack 0.35.0 for touhou_karaoke_admin";

  # nix/ruby と同じコミットに固定し、nixpkgs の取得を 1 回で済ませる。
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/5d2b81a7a3be3e2f832879028e4d60abbf58e9a0";

  outputs =
    { nixpkgs, ... }:
    let
      version = "24.23.0";
      corepackVersion = "0.35.0";

      # https://nodejs.org/dist/v24.23.0/SHASUMS256.txt
      sources = {
        aarch64-darwin = {
          platform = "darwin-arm64";
          hash = "sha256-SCa4FVQ4nlBbOTKCclVEoNvzYEcB1qHzcBgQYyIAwBc=";
        };
        aarch64-linux = {
          platform = "linux-arm64";
          hash = "sha256-KIenh+YAWIwLrGl0j4VEtWJ6/x5pV2NCJeb1mUApfXs=";
        };
        x86_64-linux = {
          platform = "linux-x64";
          hash = "sha256-L8Ihh/8PhBQgYRErs0+o4fUWEXLwc1uKqYukWRf6I2k=";
        };
      };
    in
    {
      packages = nixpkgs.lib.mapAttrs (
        system: source:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (pkgs) lib stdenv;
        in
        {
          default = stdenv.mkDerivation {
            pname = "nodejs-bin";
            inherit version;

            src = pkgs.fetchurl {
              url = "https://nodejs.org/dist/v${version}/node-v${version}-${source.platform}.tar.xz";
              inherit (source) hash;
            };

            corepack = pkgs.fetchurl {
              url = "https://registry.npmjs.org/corepack/-/corepack-${corepackVersion}.tgz";
              hash = "sha512-9BuIGHDFE7Zieor1CeRsvt7X7AJFEuJ6OnbSbsVprq83ChDFoBh1wP98NeUS9FT3ZwlzFllPElXcz/OiDf0YGw==";
            };

            nativeBuildInputs = lib.optionals stdenv.hostPlatform.isLinux [ pkgs.autoPatchelfHook ];
            buildInputs = lib.optionals stdenv.hostPlatform.isLinux [ stdenv.cc.cc.lib ];

            dontConfigure = true;
            dontBuild = true;
            # strip すると macOS の署名が壊れ、起動できなくなる。
            dontStrip = true;

            installPhase = ''
              runHook preInstall

              install -Dm755 bin/node -t $out/bin
              install -Dm644 LICENSE -t $out/share/doc/nodejs

              mkdir -p $out/lib/corepack
              tar -xzf $corepack --strip-components=1 -C $out/lib/corepack
              for name in corepack yarn yarnpkg pnpm pnpx; do
                chmod +x $out/lib/corepack/dist/$name.js
                substituteInPlace $out/lib/corepack/dist/$name.js \
                  --replace-fail '#!/usr/bin/env node' "#!$out/bin/node"
                ln -s ../lib/corepack/dist/$name.js $out/bin/$name
              done

              runHook postInstall
            '';

            doInstallCheck = true;
            installCheckPhase = ''
              runHook preInstallCheck

              test "$($out/bin/node --version)" = "v${version}"
              test "$(HOME=$TMPDIR $out/bin/corepack --version)" = "${corepackVersion}"

              runHook postInstallCheck
            '';

            meta = {
              description = "Node.js official binary with Corepack";
              homepage = "https://nodejs.org/";
              license = lib.licenses.mit;
              mainProgram = "node";
              platforms = lib.attrNames sources;
              sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
            };
          };
        }
      ) sources;
    };
}
