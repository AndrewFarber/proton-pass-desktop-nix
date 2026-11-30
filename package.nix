# Repackages Proton's official Linux .deb (with its bundled Electron) for Nix.
# Version and checksum live in sources.json, bumped by .github/workflows/update.yml.
{
  lib,
  stdenv,
  fetchurl,
  dpkg,
  autoPatchelfHook,
  makeShellWrapper,
  wrapGAppsHook3,
  addDriverRunpath,

  alsa-lib,
  at-spi2-atk,
  at-spi2-core,
  cairo,
  cups,
  dbus,
  expat,
  glib,
  gtk3,
  libdrm,
  libgbm,
  libGL,
  libnotify,
  libayatana-appindicator,
  libpulseaudio,
  libsecret,
  libxkbcommon,
  nspr,
  nss,
  pango,
  pipewire,
  systemd,
  wayland,
  xdg-utils,
  libx11,
  libxcb,
  libxcomposite,
  libxdamage,
  libxext,
  libxfixes,
  libxrandr,
  libxshmfence,

  commandLineArgs ? "",
}:

let
  sources = lib.importJSON ./sources.json;

  # Unlisted systems fall back to an arbitrary entry so `name`, `version` and
  # `meta` still evaluate; `meta.platforms` then rejects the package with
  # Nix's usual unsupported-platform error instead of a hard `throw`.
  source = sources.${stdenv.hostPlatform.system} or sources.x86_64-linux;

  # Libraries that are dlopen()ed at runtime rather than linked, so
  # autoPatchelf can't see them: GL, notifications, the tray icon, audio,
  # Chromium's Secret Service backend (libsecret), PipeWire, udev and Wayland.
  runtimeLibs = [
    libGL
    libnotify
    libayatana-appindicator
    libpulseaudio
    libsecret
    pipewire
    (lib.getLib systemd)
    wayland
  ];
in
stdenv.mkDerivation {
  pname = "proton-pass-desktop";
  inherit (source) version;

  src = fetchurl {
    inherit (source) url;
    hash = "sha512:${source.sha512}";
  };

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
    makeShellWrapper
    wrapGAppsHook3
  ];

  buildInputs = [
    alsa-lib
    at-spi2-atk
    at-spi2-core
    cairo
    cups
    dbus
    expat
    glib
    gtk3
    libdrm
    libgbm
    libxkbcommon
    nspr
    nss
    pango
    (lib.getLib systemd)
    (lib.getLib stdenv.cc.cc)
    libx11
    libxcb
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxrandr
    libxshmfence
  ];

  runtimeDependencies = runtimeLibs;

  dontConfigure = true;
  dontBuild = true;
  dontWrapGApps = true;

  unpackPhase = ''
    runHook preUnpack
    # Plain `dpkg-deb -x` fails: it tries to keep chrome-sandbox setuid.
    dpkg-deb --fsys-tarfile $src | tar -x --no-same-permissions --no-same-owner
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out/lib $out/bin
    cp -r usr/lib/proton-pass $out/lib/

    # The setuid sandbox helper cannot be setuid in the Nix store; Chromium
    # falls back to its user-namespace sandbox instead.
    rm $out/lib/proton-pass/chrome-sandbox
    # macOS/Windows installer artwork, unused on Linux.
    rm -f $out/lib/proton-pass/resources/assets/{dmg-background.png,installSpinner.gif,installSpinner@2x.gif,logo.icns,logo.ico,volume-icon.icns,.gitignore}

    # Desktop entry (also registers the protonpass:// handler used for sign-in).
    # StartupWMClass is the X11 WM_CLASS; on Wayland the app id comes from
    # CHROME_DESKTOP (set in the wrapper) and matches the file name.
    install -Dm644 usr/share/applications/proton-pass.desktop \
      $out/share/applications/proton-pass.desktop
    substituteInPlace $out/share/applications/proton-pass.desktop \
      --replace-fail 'Icon=proton-pass' $'Icon=proton-pass\nStartupWMClass=Proton Pass'

    # The .deb's /usr/share/pixmaps/proton-pass.png is really an SVG; install
    # the app's own icons into the hicolor theme instead.
    res=usr/lib/proton-pass/resources/assets
    install -Dm644 $res/logo.svg $out/share/icons/hicolor/scalable/apps/proton-pass.svg
    install -Dm644 $res/logo.png $out/share/icons/hicolor/512x512/apps/proton-pass.png

    # Licenses of the bundled Electron and Chromium (the app itself is GPL-3.0).
    install -Dm644 usr/share/doc/proton-pass/copyright \
      $out/share/licenses/proton-pass-desktop/electron-LICENSE
    mv $out/lib/proton-pass/LICENSES.chromium.html $out/share/licenses/proton-pass-desktop/

    runHook postInstall
  '';

  # gappsWrapperArgs is only populated in preFixup, so wrap after it.
  postFixup = ''
    makeShellWrapper "$out/lib/proton-pass/Proton Pass" $out/bin/proton-pass \
      "''${gappsWrapperArgs[@]}" \
      --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath runtimeLibs}:${addDriverRunpath.driverLink}/lib \
      --suffix PATH : ${lib.makeBinPath [ xdg-utils ]} \
      --set-default CHROME_DESKTOP proton-pass.desktop \
      --add-flags "\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations --enable-wayland-ime=true}}" \
      --add-flags ${lib.escapeShellArg commandLineArgs}
  '';

  meta = {
    description = "Proton Pass password manager, from Proton's official Linux .deb";
    homepage = "https://proton.me/pass";
    downloadPage = "https://proton.me/pass/download";
    changelog = "https://proton.me/support/pass-desktop-release-notes";
    license = lib.licenses.gpl3Only;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = lib.attrNames sources;
    mainProgram = "proton-pass";
  };
}
