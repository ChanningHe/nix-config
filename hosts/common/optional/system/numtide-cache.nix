# Binary cache for the packages home/<user>/common/optional/llm-agents.nix installs.
# System-level on purpose: a user's nix.conf only covers that user's own builds, so
# nixbot and root (`just deploy`) would otherwise compile these packages from source.
{
  nix.settings = {
    substituters = [ "https://cache.numtide.com?priority=100" ];
    trusted-public-keys = [ "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g=" ];
  };
}
