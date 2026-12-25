{ pkgs, ... }:

{
  # Ruby + bundler for building docs (asciidoctor), replaces Homebrew ruby
  languages.ruby = {
    enable = true;
    version = "3.4";
  };

  packages = with pkgs; [
    bash # bash 5 required by script/setup.sh (macOS ships bash 3)
    fish # build-shell-completion.sh
    git
    gnupg # script/publish-site.sh
    cargo # script/install-dep.sh builds complgen from source
    rustc
    stdenv.cc # cc/clang for cargo build scripts (not present in a pure nix shell)
    python3 # build-docs.sh: asciidoctor pygments integration spawns python3
  ];

  # BUNDLE_PATH comes from the repo's committed .bundle/config (.deps/bundler-path)

  # The nix apple-sdk setup hook sets DEVELOPER_DIR, which breaks Apple's xcselect
  # shims (/usr/bin/xcrun, /usr/bin/python3): they look for tools inside the nix SDK
  # instead of Xcode. Repo scripts build against the real Xcode, so unset it.
  enterShell = ''
    unset DEVELOPER_DIR
  '';
}
