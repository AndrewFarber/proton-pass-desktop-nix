# proton-pass-desktop-nix

[![build](https://github.com/AndrewFarber/proton-pass-desktop-nix/actions/workflows/build.yml/badge.svg)](https://github.com/AndrewFarber/proton-pass-desktop-nix/actions/workflows/build.yml)

Nix flake that packages the Proton Pass desktop app for Linux from Proton's
official `.deb`. The app is downloaded from `proton.me` at build time. This
repo contains no redistributed binaries.

Supports `x86_64-linux` (Proton publishes no arm64 Linux build). The app is
GPL-3.0 ([source](https://github.com/ProtonMail/WebClients/tree/main/applications/pass-desktop)),
but this package uses Proton's prebuilt binary.

> [!NOTE]
> This is an unofficial community packaging, not affiliated with or endorsed
> by Proton AG.

## Try it

```sh
nix run github:AndrewFarber/proton-pass-desktop-nix
```

## Use in a NixOS / Home Manager flake

```nix
inputs.proton-pass-desktop.url = "github:AndrewFarber/proton-pass-desktop-nix";
inputs.proton-pass-desktop.inputs.nixpkgs.follows = "nixpkgs";  # optional

# then either
home.packages = [ inputs.proton-pass-desktop.packages.${pkgs.stdenv.hostPlatform.system}.default ];
# or
nixpkgs.overlays = [ inputs.proton-pass-desktop.overlays.default ];  # -> pkgs.proton-pass-desktop
```

`packages` is built against this flake's locked nixpkgs (`nixos-unstable`)
unless you set `follows`. On NixOS, prefer `follows` or the overlay. Then the
app's mesa/libgbm matches the system's graphics drivers in
`/run/opengl-driver`.

Extra Chromium flags:
`pkgs.proton-pass-desktop.override { commandLineArgs = "--some-flag"; }`.

### How this differs from nixpkgs' `proton-pass`

nixpkgs already has `proton-pass`. It takes only `app.asar` from the `.deb`
and runs it on nixpkgs' own `electron`. This flake keeps the Electron build
Proton ships and tests (patched with `autoPatchelfHook`), and follows
Proton's releases daily, not on the nixpkgs update cadence. Both install
the `proton-pass` command, so install only one of them.

## Wayland

Set `NIXOS_OZONE_WL=1` (e.g. `environment.sessionVariables`) to pass the
native Wayland flags, as with other nixpkgs Electron apps. The wrapper also
sets `CHROME_DESKTOP`, so the Wayland app id matches the installed
`proton-pass.desktop` file and its icons.

## How it works

Proton lists its Linux releases in
<https://proton.me/download/PassDesktop/linux/x64/version.json>: version,
rollout percentage, and the `.deb`/`.rpm` URLs with SHA-512 checksums.

1. [`sources.json`](sources.json) pins one `.deb` by URL and SHA-512, and
   [`package.nix`](package.nix) fetches it with `fetchurl`.
2. `package.nix` unpacks the `.deb`, patches the bundled Electron app with
   `autoPatchelfHook` against nixpkgs libraries, and wraps it with the
   libraries Chromium `dlopen()`s (GL, libsecret, PulseAudio, PipeWire,
   the tray icon, ...). It installs Proton's desktop entry, which also
   registers the `protonpass://` handler used for sign-in, and the icons.

## Updates

`.github/workflows/update.yml` runs daily:

1. `.github/update-sources.sh` reads `version.json` and picks the newest
   Stable release that is fully rolled out (`RolloutPercentage == 1`). For a
   new version it downloads the `.deb`, checks it against the SHA-512 from the
   manifest, and checks the package name, version and architecture in the
   `.deb`'s control file. It refuses a version older than the one pinned, a
   pinned version whose checksum changed upstream, and URLs outside
   `https://proton.me/download/pass/linux/`.
2. If anything changed, the package is built (`build.yml`).
3. Only if the build passes, the new `sources.json` is committed to `main`.
   If `main` moved while the run was building, the commit is skipped (that
   combination was never built), and the next run starts over. The workflow
   only runs from `main`.

`.github/workflows/update-lock.yml` does the same weekly with
`nix flake update nixpkgs` for `flake.lock`, so the nixpkgs libraries the
app links against get security fixes.

To update locally instead: `just update` (Proton Pass) or `just update-lock`
(nixpkgs), then `just build`.

The workflows run with read-only tokens. Only the final commit jobs get
`contents: write`, and every action is pinned to a commit SHA (Dependabot
proposes bumps). Those commit jobs push straight to `main`, so branch
protection on `main` must allow `github-actions[bot]` to push.

## Development

```sh
git clone https://github.com/AndrewFarber/proton-pass-desktop-nix
cd proton-pass-desktop-nix
direnv allow   # or: nix develop
```

The dev shell provides `just`, the lint tools, and `curl`/`jq`/`dpkg` for the
update script. The repo ships an `.envrc` (`use flake`), so with
[direnv](https://direnv.net) and nix-direnv the shell loads automatically on
`cd`. Without direnv, enter it with `nix develop` or prefix commands with
`nix develop -c` (e.g. `nix develop -c just update`).

`just` lists the recipes: `lint`, `fmt`, `check`, `build`, `run`, `update`,
`update-lock`.

## Known limitations

- **No signatures upstream.** Proton signs neither `version.json` nor the
  Linux packages (no `.sig`, no signed apt repo, unsigned RPM). Trust rests
  on TLS to `proton.me` plus the SHA-512 in the manifest. Once pinned, Nix
  enforces the checksum, and the update script refuses downgrades and
  changed checksums.
- **Browser-extension integration doesn't work on Linux.** At startup the app
  writes `me.proton.pass.nm.json` native-messaging manifests into the config
  dirs of the Chromium-based browsers it finds (Chrome, Chromium, Edge,
  Vivaldi, ...). They point to `resources/assets/proton_pass_nm_host`, which
  Proton's Linux `.deb` doesn't ship, so this is broken upstream too. In this
  package the manifests also name a store path, which changes on every update.
- In-app auto-update doesn't apply: Proton's updater only runs on macOS and
  Windows. Update via this flake.
- `chrome-sandbox` is removed (it can't be setuid in the Nix store). Chromium
  uses the unprivileged user-namespace sandbox instead, so the app won't start
  with `security.allowUserNamespaces = false` (e.g. some hardened profiles).

## License

The packaging code in this repository (Nix expressions, scripts and
workflows) is released under the [MIT License](LICENSE). It does not cover
Proton Pass itself, which is © Proton AG, licensed under GPL-3.0, and
downloaded from Proton at build time.
