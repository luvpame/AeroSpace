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
  ];

  # BUNDLE_PATH comes from the repo's committed .bundle/config (.deps/bundler-path)
}
