# lgscobra.xyz

<img src="assets/lgscobra.png" alt="" width="120" />

Movies and series from lgscobra.xyz, on Android and Windows. Sign in with your
Jellyfin username and password. There is nothing else to set up.

## Based on Plezy

This is a modified version of [Plezy](https://github.com/edde746/plezy) 2.26.0
(commit `b3d4e66`), changed from 28 December 2026. It is not made or endorsed by
the Plezy project. Main changes:

- Works with one Jellyfin server, set in `lib/app_config.dart`. Plex, Emby and
  other servers cannot be added.
- New name, icon, sign-in screen and default theme. All themes are free.
- Plezy's own services are disconnected: crash reports, log uploads, Discord,
  and sign-in for Trakt, MyAnimeList, AniList, Simkl and MDBList.

Like Plezy, it is licensed under [GPL-3.0](LICENSE). Anyone who receives the app
may have this source code.

## Build

Needs Flutter 3.47.1.

```bash
flutter pub get
flutter build apk --release --split-per-abi   # Android
flutter build windows --release               # Windows, on a Windows PC
```

On Windows, run `windows\tool\install-patched-engine.ps1` first. The "Windows
app" workflow does this and makes the installer. Icons are regenerated with
`python3 scripts/codegen/generate_brand_assets.py`.
