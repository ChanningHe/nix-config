# SSH public keys whose private half lives on a YubiKey. Every host gives them
# root login and sudo, and the key type cannot tell a YubiKey from a key file,
# so never put a software key in ./keys.
{ lib }: map (f: lib.trim (builtins.readFile f)) (lib.filesystem.listFilesRecursive ./keys)
