# euca_player

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Spotify account connection

Register this redirect URI in the Spotify Developer Dashboard:

```text
http://127.0.0.1:8888/callback
```

Run the Windows app with the Spotify application Client ID:

```powershell
flutter run -d windows --dart-define=SPOTIFY_CLIENT_ID=your_client_id
```

The Client ID is public application configuration; do not provide a Client
Secret. OAuth uses Authorization Code with PKCE, opens the system browser, and
stores tokens using Windows secure storage. Disconnecting removes the locally
stored session.

The Spotify page lists online Spotify Connect devices and provides remote
playback, seek, and volume controls through the Spotify Web API. Spotify
playback is separate from EUCA Player's local music playback. Playback status
is refreshed periodically while the Spotify page is open.
