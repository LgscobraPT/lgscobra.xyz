/// The one Jellyfin server this app talks to. Sign-in never asks for an
/// address; change this value to point a build at another server.
const String fixedServerUrl = String.fromEnvironment('SERVER_URL', defaultValue: 'https://lgscobra.xyz/streaming');

/// Whether crash reports can be sent at all. Off: they would go to nobody.
const bool crashReportsAvailable = bool.fromEnvironment('ENABLE_SENTRY');

/// The Jellyseerr that takes requests for titles the server does not have.
const String fixedRequestsUrl = String.fromEnvironment('REQUESTS_URL', defaultValue: 'https://requests.lgscobra.xyz');

/// The Discord application whose name and icon stand on the status. Not a
/// secret. Without one the Discord status is off.
const String discordApplicationId = String.fromEnvironment('DISCORD_APP_ID', defaultValue: '1587337899576402025');

/// The page (docs/join/) that opens a Watch Together room in the app; the
/// room's code follows as the fragment. Discord only links to web addresses.
const String roomInvitePageUrl = 'https://lgscobrapt.github.io/lgscobra.xyz/join/';

/// The list the server installs its add-on from (jellyfin-addon/), kept in
/// docs/addon/. With it the accounts of the server see each other's profile.
const String peopleAddOnListUrl = String.fromEnvironment(
  'ADDON_LIST_URL',
  defaultValue: 'https://lgscobrapt.github.io/lgscobra.xyz/addon/manifest.json',
);
