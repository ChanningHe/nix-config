# macOS-style CapsLock: tap toggles the input method, hold past the timeout is a real CapsLock.
# Ctrl+Space is fcitx5's default trigger key.
{ ... }:
{
  services.keyd = {
    enable = true;
    keyboards.default = {
      ids = [ "*" ];
      settings.main.capslock = "timeout(C-space, 300, capslock)";
    };
  };
}
