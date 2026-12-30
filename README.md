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
- Plezy's own services are disconnected: crash reports, log uploads, and
  sign-in for Trakt, MyAnimeList, AniList, Simkl and MDBList.
- Updates come from the [releases](../../releases) of this repository. The app
  asks at launch before it installs one.
- The Discord status uses this app's own Discord application, takes pictures
  straight from the server and is off until the person turns it on.
- "Popular around the world" is worked out on the device from the most read
  Wikipedia articles. Nothing about the library is sent.
- Public profiles: everyone with an account sees what the others watch, unless
  they turn theirs off. This needs the add-on in `jellyfin-addon/` on the
  server, which its administrator installs from the Friends page of the app.

Like Plezy, it is licensed under [GPL-3.0](LICENSE). Anyone who receives the app
may have this source code.

## Build

Needs Flutter 3.47.1.

```bash
flutter pub get
flutter build apk --release --split-per-abi   # Android
flutter build windows --release               # Windows, on a Windows PC
```

On Windows, run `windows\tool\install-patched-engine.ps1` first. The "Release"
workflow does this and makes the installer. Icons are regenerated with
`python3 scripts/codegen/generate_brand_assets.py`.

## Jellyfin add-on

An ordinary Jellyfin account cannot see what others watch, so
`jellyfin-addon/` holds a small add-on for the server that tells the app. It
changes nothing on the server and keeps one file of its own, with titles that
were only opened: those count from 5 minutes of watching on, or a tenth of
something shorter. Titles go out as ids, which the app looks up with the account
of whoever is looking, and nothing goes out about those who turned their profile
off. `python3 jellyfin-addon/package.py --docker` builds it into `docs/addon/`,
where servers fetch it once it is on `main`. `jellyfin-addon/check.py` tries it
on a throwaway server.

## Release

Raise the version in `pubspec.yaml`, describe it in `RELEASE_NOTES.md` and push
to `main`. The "Release" workflow publishes it with the Windows installer and the
two Android files: `lgscobra-android.apk` (arm64) and
`lgscobra-android-older-phones.apk` (arm). Each device is offered a release once
its own file is in it.

The Android files are signed with the key in the `ANDROID_SIGNING` repository
secret, see `scripts/release/sign_android.sh`. Without it they are left out.
