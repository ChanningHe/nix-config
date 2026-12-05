# Boot/shutdown console animation showing the systemd job tree.
# https://codeberg.org/wvhulle/bootvine
{
  services.bootvine.enable = true;

  # Keep pre-bootvine kernel messages to errors
  boot.consoleLogLevel = 3;
}
