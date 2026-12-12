# Aseprite Builder for CachyOS & Windows

Builds [Aseprite](https://github.com/aseprite/aseprite) from source via GitHub Actions `workflow_dispatch` and produces:

- **CachyOS / Arch Linux (`x86_64`)**: Native `.pkg.tar.zst` package built inside an `archlinux:latest` container using `makepkg` (with desktop shortcut, MIME associations, thumbnailer, and hicolor icons).
- **Windows (`x64`)**: Portable `aseprite-<version>-windows-x64.zip` compiled with MSVC + Ninja.

## Licensing & EULA Notice

Aseprite is **source-available** under Igara Studio's [EULA](https://github.com/aseprite/aseprite/blob/main/EULA.txt) — it is **not** open-source software, and Section 2(b) prohibits redistributing compiled binaries to third parties.

To respect the EULA:
- Keep this GitHub repository **private**.
- Do **not** publish compiled binaries to public GitHub Releases or public downloads.
- Have each person trigger/download their own workflow artifact (or compile locally on their own machine), or purchase official builds from [aseprite.org](https://www.aseprite.org/).

## One-Time GitHub Setup

1. Create a **private** empty repository on GitHub (for example, `aseprite-cachyos-builder`).
2. Push this local repository to GitHub:

```bash
git remote add origin <your-private-repo-url>
git push -u origin main
```

## Building via GitHub Actions

1. Open your private repository on GitHub and go to **Actions -> Build Aseprite -> Run workflow**.
2. Choose your inputs:
   - `target`: `both`, `cachyos`, or `windows`
   - `aseprite_ref`: `latest` (default) or a specific tag/branch/SHA (e.g. `v1.3.18.6`)
   - `skia_url_override`: optional custom Skia zip URL (leave empty to auto-match Aseprite's `laf/misc/skia-tag.txt`)
   - `retention_days`: how long to keep the workflow artifact (`1`, `7`, `14`, or `30`)
3. Download the artifact (`aseprite-cachyos-pkg-...` and/or `aseprite-windows-x64-...`) once the run finishes.

## Installing on CachyOS

Unzip the downloaded `aseprite-cachyos-pkg-...` artifact, verify the checksum, and install with `pacman`:

```bash
sha256sum -c SHA256SUMS.txt
sudo pacman -U aseprite-*.pkg.tar.zst
```

To uninstall cleanly later:

```bash
sudo pacman -R aseprite
```

### Optional: Build Locally on CachyOS

```bash
sudo pacman -S --needed base-devel git clang cmake ninja unzip curl jq \
  libx11 libxcursor libxi libxrandr libglvnd mesa fontconfig libwebp hicolor-icon-theme
./scripts/build-cachyos.sh
```

## Using on Windows

Unzip the downloaded `aseprite-windows-x64-...` artifact, verify `SHA256SUMS.txt` if desired, and extract `aseprite-<version>-windows-x64.zip` anywhere. Run `aseprite.exe` inside the extracted `aseprite/` folder (keep the `data/` folder alongside `aseprite.exe`).

Because Aseprite links the static MSVC runtime (`/MT`), no separate Visual C++ Redistributable installer is required.

### Optional: Build Locally on Windows

Open **x64 Native Tools Command Prompt for VS 2022** (with CMake, Ninja, and Git in `PATH`) and run:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\build-windows.ps1
```
