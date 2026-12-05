# libfuse 2.x, removed from nixpkgs in 26.11 as end-of-life. Kept here only
# because `ltfs` upstream still requires `fuse >= 2.6.0` and has no fuse3 port.
{
  lib,
  stdenv,
  fetchFromGitHub,
  fetchpatch,
  autoreconfHook,
  gettext,
  util-linuxMinimal,
  runtimeShell,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "fuse";
  version = "2.9.9";

  src = fetchFromGitHub {
    owner = "libfuse";
    repo = "libfuse";
    rev = "fuse-${finalAttrs.version}";
    hash = "sha256-dgjM6M7xk5MHi9xPyCyvF0vq0KM8UCsEYBcMhkrdvfs=";
  };

  patches = [
    (fetchpatch {
      name = "fuse-2.9.9-closefrom-glibc-2-34.patch";
      url = "https://gitweb.gentoo.org/repo/gentoo.git/plain/sys-fs/fuse/files/fuse-2.9.9-closefrom-glibc-2-34.patch?id=8a970396fca7aca2d5a761b8e7a8242f1eef14c9";
      hash = "sha256-ELYBW/wxRcSMssv7ejCObrpsJHtOPJcGq33B9yHQII4=";
    })
  ]
  ++ lib.optional stdenv.hostPlatform.isAarch64 (fetchpatch {
    url = "https://github.com/libfuse/libfuse/commit/914871b20a901e3e1e981c92bc42b1c93b7ab81b.patch";
    sha256 = "1w4j6f1awjrycycpvmlv0x5v9gprllh4dnbjxl4dyl2jgbkaw6pa";
  });

  # - Unprivileged mounts must exec a setuid fusermount, which on NixOS can only
  #   live in /run/wrappers/bin, never in the store.
  # - The bundled gettext m4 macros are too old for the gettext autoreconf uses.
  postPatch = ''
    substituteInPlace lib/Makefile.am \
      --replace-fail '-DFUSERMOUNT_DIR=\"$(bindir)\"' '-DFUSERMOUNT_DIR=\"/run/wrappers/bin\"'
    substituteInPlace configure.ac \
      --replace-fail 'AM_INIT_AUTOMAKE([foreign])' 'AM_INIT_AUTOMAKE([foreign])
    AM_GNU_GETTEXT_VERSION([0.25])
    AM_GNU_GETTEXT([external])'
    substituteInPlace lib/mount_util.c \
      --replace-fail "/bin/mount" "${lib.getBin util-linuxMinimal}/bin/mount" \
      --replace-fail "/bin/umount" "${lib.getBin util-linuxMinimal}/bin/umount"
    substituteInPlace util/mount.fuse.c \
      --replace-fail "/bin/sh" "${runtimeShell}"
  '';

  nativeBuildInputs = [
    autoreconfHook
    gettext
  ];

  preConfigure = ''
    export MOUNT_FUSE_PATH=$out/bin
    export INIT_D_PATH=$TMPDIR/etc/init.d
    export UDEV_RULES_PATH=$TMPDIR/etc/udev/rules.d
  '';

  enableParallelBuilding = true;

  meta = {
    description = "Library that allows filesystems to be implemented in user space (EOL 2.x series)";
    homepage = "https://github.com/libfuse/libfuse";
    platforms = lib.platforms.linux;
    license = with lib.licenses; [
      gpl2Only
      lgpl21Only
    ];
  };
})
