# On Linux this also runs the Rex server as a user service; pair it with
# hosts/common/optional/services/rex-server.nix for lingering. On macOS, Rex.app runs the server.
{ inputs, hostSpec, ... }:
{
  imports = [ inputs.rex.homeManagerModules.default ];

  programs.rex.enable = true;
  services.rex.enable = !hostSpec.isDarwin;
}
