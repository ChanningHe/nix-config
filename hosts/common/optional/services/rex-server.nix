{ inputs, config, ... }:
let
  user = config.hostSpec.username;
in
{
  imports = [ inputs.rex.nixosModules.default ];

  services.rex = {
    enable = true;
    inherit user;
    inherit (config.users.users.${user}) group;
    socketMode = "0600";
  };
}
