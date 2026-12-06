{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeShellWrapper,
  wrapGAppsHook3,
  alsa-lib,
  at-spi2-atk,
  at-spi2-core,
  atk,
  cairo,
  coreutils,
  cups,
  dbus,
  expat,
  gdk-pixbuf,
  glib,
  gtk3,
  jq,
  libdrm,
  libGL,
  libpulseaudio,
  libva,
  libx11,
  libxcb,
  libxcomposite,
  libxdamage,
  libxext,
  libxfixes,
  libxkbcommon,
  libxrandr,
  mesa,
  nspr,
  nss,
  pango,
  pipewire,
  qt6,
  systemdLibs,
  widevine-cdm,
  writeScript,
  writeShellScript,
  xdg-utils,
}:
let
  registerWidevine = writeShellScript "helium-register-widevine" ''
    set -euo pipefail
    umask 077

    cdm=$1
    shift

    default_dir="''${XDG_CONFIG_HOME:-$HOME/.config}/net.imput.helium"
    data_dir="''${CHROME_USER_DATA_DIR:-$default_dir}"
    for arg in "$@"; do
      case "$arg" in
        --user-data-dir=*|-user-data-dir=*) data_dir="''${arg#*=}" ;;
        --version|-version|-v|--help|-help|-h) exit 0 ;;
        --) break ;;
      esac
    done

    data_dir="''${data_dir:-$default_dir}"
    if [[ "$data_dir" != /* ]]; then
      data_dir="$PWD/$data_dir"
    fi

    # Helium discovers the CDM through Chromium's profile hint. Keep the link
    # stable across package updates and leave any existing hint in place.
    component_dir="$data_dir/WidevineCdm"
    cdm_link="$component_dir/nix-store"
    hint="$component_dir/latest-component-updated-widevine-cdm"
    mkdir -p -- "$component_dir"
    ln -sfnT -- "$cdm" "$cdm_link"

    if [[ -e "$hint" || -L "$hint" ]]; then
      exit 0
    fi

    temp_hint=$(mktemp -- "$component_dir/.widevine.XXXXXXXX")
    trap 'rm -f -- "$temp_hint"' EXIT
    ${lib.getExe jq} -n --arg path "$cdm_link" '{Path: $path}' > "$temp_hint"
    ln -T -- "$temp_hint" "$hint" 2>/dev/null || [[ -e "$hint" || -L "$hint" ]]
  '';

  runtimeLibraryPath = lib.makeLibraryPath [
    gtk3
    libGL
    libpulseaudio
    libva
    pipewire
  ];
in
stdenv.mkDerivation (finalAttrs: {
  pname = "helium";
  version = "0.22.7.1";

  src = fetchurl {
    url = "https://github.com/imputnet/helium-linux/releases/download/${finalAttrs.version}/helium-${finalAttrs.version}-x86_64_linux.tar.xz";
    hash = "sha256-eTzO/hwYkCMK3Njaf3styZPrs61gzRdZIc3Fd4IH3M0=";
  };

  nativeBuildInputs = [
    autoPatchelfHook
    (wrapGAppsHook3.override { makeWrapper = makeShellWrapper; })
  ];

  buildInputs = [
    alsa-lib
    at-spi2-atk
    at-spi2-core
    atk
    cairo
    cups
    dbus
    expat
    gdk-pixbuf
    glib
    gtk3
    libdrm
    libx11
    libxcb
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxkbcommon
    libxrandr
    mesa
    nspr
    nss
    pango
    qt6.qtbase
    systemdLibs
  ];

  dontWrapGApps = true;
  dontWrapQtApps = true;

  # Helium ships both Qt shims. The Qt 6 shim is the one supported here.
  autoPatchelfIgnoreMissingDeps = [
    "libQt5Core.so.5"
    "libQt5Gui.so.5"
    "libQt5Widgets.so.5"
  ];

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/bin" "$out/opt/helium"
    cp -R ./. "$out/opt/helium/"
    ln -s "${widevine-cdm}/share/google/chrome/WidevineCdm" "$out/opt/helium/WidevineCdm"
    install -Dm444 helium.desktop "$out/share/applications/helium.desktop"
    install -Dm444 product_logo_256.png "$out/share/icons/hicolor/256x256/apps/helium.png"

    runHook postInstall
  '';

  preFixup = ''
    makeWrapper "$out/opt/helium/helium-wrapper" "$out/bin/helium" \
      "''${gappsWrapperArgs[@]}" \
      --suffix PATH : "${
        lib.makeBinPath [
          coreutils
          xdg-utils
        ]
      }" \
      --prefix LD_LIBRARY_PATH : "${runtimeLibraryPath}" \
      --run "${registerWidevine} \"$out/opt/helium/WidevineCdm\" \"\$@\" || echo 'Helium could not register Widevine' >&2" \
      --add-flags "\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations --enable-wayland-ime=true}}"
  '';

  passthru.updateScript = writeScript "helium-update" (builtins.readFile ./update.sh);

  meta = {
    description = "Chromium-based web browser with built-in privacy features";
    homepage = "https://github.com/imputnet/helium-linux";
    downloadPage = "https://github.com/imputnet/helium-linux/releases/tag/${finalAttrs.version}";
    changelog = "https://github.com/imputnet/helium-linux/releases/tag/${finalAttrs.version}";
    license = with lib.licenses; [
      gpl3Plus
      bsd3
    ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    maintainers = [ { name = "frahz"; } ];
    mainProgram = "helium";
    platforms = [ "x86_64-linux" ];
  };
})
