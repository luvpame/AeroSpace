{
  description = "AeroSpace (luvpame fork) - binary distribution from the rolling dev release";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs = { self, nixpkgs }:
    let
      # Updated by the dist workflow on every build
      release = import ./nix/dev-release.nix;
      forSystem = system:
        let pkgs = nixpkgs.legacyPackages.${system};
        in pkgs.stdenvNoCC.mkDerivation {
          pname = "aerospace";
          version = release.version;

          src = pkgs.fetchurl {
            url = "https://github.com/luvpame/aerospace/releases/download/dev/AeroSpace-dev.zip";
            hash = release.hash;
          };

          nativeBuildInputs = [ pkgs.unzip ];
          sourceRoot = ".";

          installPhase = ''
            runHook preInstall
            mkdir -p $out/Applications $out/bin $out/share/man/man1
            dist=$(echo AeroSpace-v*)
            cp -R "$dist/AeroSpace.app" $out/Applications/
            cp "$dist/bin/aerospace" $out/bin/
            for man in "$dist"/manpage/*.1; do
              cp "$man" $out/share/man/man1/ 2>/dev/null || true
            done
            runHook postInstall
          '';
        };
    in
    {
      packages = {
        aarch64-darwin.aerospace = forSystem "aarch64-darwin";
        x86_64-darwin.aerospace = forSystem "x86_64-darwin";
      };
      packages.aarch64-darwin.default = self.packages.aarch64-darwin.aerospace;
      packages.x86_64-darwin.default = self.packages.x86_64-darwin.aerospace;
    };
}
