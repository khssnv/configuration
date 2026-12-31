{
  alsa-lib,
  at-spi2-core,
  autoPatchelfHook,
  cairo,
  cups,
  dbus,
  dpkg,
  expat,
  fetchurl,
  glib,
  gtk3,
  lib,
  libcap_ng,
  libgbm,
  libglvnd,
  libnotify,
  libseccomp,
  libsecret,
  libx11,
  libxcomposite,
  libxcb,
  libxdamage,
  libxext,
  libxfixes,
  libxkbcommon,
  libxrandr,
  libxtst,
  nspr,
  nss,
  pango,
  pipewire,
  profileXdgOpen ? null,
  stdenv,
  stdenvNoCC,
  udev,
  wrapGAppsHook3,
  xdg-utils,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "claude-desktop";
  version = "20.3155.2";

  src = fetchurl {
    url = "https://downloads.claude.ai/claude-desktop/apt/stable/pool/main/c/claude-desktop/claude-desktop_${finalAttrs.version}_amd64.deb";
    hash = "sha256-6ZmRvvOIW1AjfAq9ZSWdLFAfHU+GY478cIMg8OnbzdA=";
  };

  nativeBuildInputs = [
    autoPatchelfHook
    dpkg
    wrapGAppsHook3
  ];

  buildInputs = [
    alsa-lib
    at-spi2-core
    cairo
    cups
    dbus
    expat
    glib
    gtk3
    libcap_ng
    libgbm
    libseccomp
    libx11
    libxcomposite
    libxcb
    libxdamage
    libxext
    libxfixes
    libxkbcommon
    libxrandr
    libxtst
    nspr
    nss
    pango
    pipewire
    stdenv.cc.cc.lib
    udev
  ];

  unpackPhase = ''
    runHook preUnpack

    # The Debian setuid helper cannot run from the Nix store.
    # Chromium uses its user namespace sandbox on NixOS.
    dpkg-deb --fsys-tarfile "$src" |
      tar -x --exclude=./usr/lib/claude-desktop/chrome-sandbox

    runHook postUnpack
  '';

  dontBuild = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out"
    cp -a usr/{bin,lib,share} "$out/"
    rm -r "$out/share/lintian"
    install -Dm644 usr/lib/claude-desktop/resources/linux-mime/com.anthropic.Claude.xml \
      "$out/share/mime/packages/com.anthropic.Claude.xml"
    addAutoPatchelfSearchPath "$out/lib/claude-desktop"

    runHook postInstall
  '';

  preFixup = ''
    # Electron loads these libraries dynamically.
    gappsWrapperArgs+=(
      --prefix LD_LIBRARY_PATH : ${
        lib.makeLibraryPath [
          libglvnd
          libnotify
          libsecret
          libxtst
        ]
      }:/run/opengl-driver/lib
      --prefix PATH : ${
        lib.makeBinPath (lib.optional (profileXdgOpen != null) profileXdgOpen ++ [ xdg-utils ])
      }
      --add-flags --disable-setuid-sandbox
    )
  '';

  meta = {
    description = "Desktop application for Claude";
    homepage = "https://claude.com/download";
    license = lib.licenses.unfree;
    mainProgram = "claude-desktop";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
