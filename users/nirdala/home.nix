{
  pkgs,
  pkgsUnstable,
  ...
}: {
  home.username = "nirdala";
  home.homeDirectory = "/home/nirdala";
  home.stateVersion = "25.05";

  programs.home-manager.enable = true;

  imports = [
    ../../modules/fish.nix
  ];

  home.packages = with pkgs; [
    ncdu
    pkgsUnstable.noctalia
  ];

  xdg.configFile."niri/config.kdl".source = pkgs.runCommandLocal "niri-config.kdl" {} ''
    ${pkgs.niri}/bin/niri validate --config ${./niri.kdl}
    cp ${./niri.kdl} "$out"
  '';

  programs.kitty = {
    enable = true;
    settings = {
      window_padding_width = 10;

      font_size = 14;
    };
    themeFile = "tokyo_night_night";
  };
}
