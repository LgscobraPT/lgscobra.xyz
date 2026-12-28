/// The one Jellyfin server this app talks to. Sign-in never asks for an
/// address; change this value to point a build at another server.
const String fixedServerUrl = String.fromEnvironment('SERVER_URL', defaultValue: 'https://lgscobra.xyz/streaming');
