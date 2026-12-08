# System half of the Rex server. Pair with home/<user>/common/optional/rex-server.nix:
# Rex runs as a home-manager user service, which needs lingering to start at boot
# and keep running after logout.
{ config, ... }:
{
  users.users.${config.hostSpec.username}.linger = true;
}
