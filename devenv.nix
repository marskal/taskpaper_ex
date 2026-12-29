{ pkgs, ... }:
let
  beam = pkgs.beam.packages.erlang_29;
in
{
  # The versions CI tests (.github/workflows/ci.yml).
  languages.erlang = {
    enable = true;
    package = beam.erlang;
  };

  languages.elixir = {
    enable = true;
    package = beam.elixir_1_20;
  };

  # devenv gives the project its own Mix home, which starts without Hex.
  tasks."taskpaper:hex" = {
    exec = "mix local.hex --force";
    status = "ls -d \"$MIX_HOME\"/archives/hex-*";
    before = [ "devenv:enterShell" ];
  };

  # `devenv test` runs what CI does.
  enterTest = ''
    set -e
    export MIX_ENV=test
    mix deps.get
    mix compile --warnings-as-errors
    mix format --check-formatted
    mix test
  '';
}
