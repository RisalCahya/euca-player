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

The Spotify page includes debounced catalog search for tracks, artists, and
albums; the current playback queue; recently played tracks; and a responsive
Now Playing view with Spotify Connect controls. Selecting a track sends its
Spotify URI to the Spotify Web API; EUCA Player does not stream or download
Spotify audio. Spotify playback is separate from EUCA Player's local music
playback. Playback status is refreshed while Now Playing is selected.

Search returns up to 10 tracks, artists, and albums per query, matching the
Spotify Search API limit. Spotify exposes queue contents but no queue-index
playback action; choosing a queued track starts its URI on the active Connect
device and can replace the current queue.

Recently Played requires the `user-read-recently-played` permission. If an
existing Spotify session does not include that permission, disconnect and
connect again to approve the updated access.
