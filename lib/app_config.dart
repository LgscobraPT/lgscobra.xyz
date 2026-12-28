/// The one Jellyfin server this app talks to. Sign-in never asks for an
/// address; change this value to point a build at another server.
const String fixedServerUrl = String.fromEnvironment('SERVER_URL', defaultValue: 'https://lgscobra.xyz/streaming');

/// The Jellyseerr that takes requests for titles the server does not have.
const String fixedRequestsUrl = String.fromEnvironment('REQUESTS_URL', defaultValue: 'https://requests.lgscobra.xyz');
