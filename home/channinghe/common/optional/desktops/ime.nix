{
  pkgs,
  ...
}:
{
  i18n.inputMethod = {
    enable = true;
    type = "fcitx5";
    fcitx5.addons = with pkgs.qt6Packages; [
      fcitx5-chinese-addons
    ];
    fcitx5.waylandFrontend = true;

    # Any `settings` entry makes home-manager own the whole ~/.config/fcitx5 directory,
    # so the profile and addon configs must be declared here too.
    fcitx5.settings = {
      # One input state for every window, like macOS; CapsLock toggles it (see keyd.nix).
      globalOptions.Behavior.ShareInputState = "All";

      inputMethod = {
        GroupOrder."0" = "Default";
        "Groups/0" = {
          Name = "Default";
          "Default Layout" = "us";
          DefaultIM = "pinyin";
        };
        "Groups/0/Items/0".Name = "keyboard-us";
        "Groups/0/Items/1".Name = "pinyin";
      };

      addons.pinyin.globalSection = {
        CloudPinyinEnabled = true;
        FirstRun = false;
      };
    };
  };
}
