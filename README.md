<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/brand/puffer-lockup-horizontal-on-dark.svg">
    <img src="assets/brand/puffer-lockup-horizontal-on-light.svg" alt="Puffer" width="320">
  </picture>
</h1>

Puffer is a music player for Subsonic and OpenSubsonic servers, such as Navidrome, Gonic and Airsonic-Advanced. It runs on Android, iOS, macOS, Windows and Linux, and on the Apple Watch. For multi-room playback, Puffer uses [Music Assistant](https://music-assistant.io).

Puffer is in early development.

| Home | Now playing | Lyrics | Album | Artist | Search |
| --- | --- | --- | --- | --- | --- |
| <img src="docs/screenshots/phone-dark-home.jpg" width="140" alt="Home, dark theme"> | <img src="docs/screenshots/phone-dark-now-playing.jpg" width="140" alt="Now playing, dark theme"> | <img src="docs/screenshots/phone-dark-lyrics.jpg" width="140" alt="Lyrics, dark theme"> | <img src="docs/screenshots/phone-dark-album.jpg" width="140" alt="Album, dark theme"> | <img src="docs/screenshots/phone-dark-artist.jpg" width="140" alt="Artist, dark theme"> | <img src="docs/screenshots/phone-dark-search.jpg" width="140" alt="Search, dark theme"> |
| <img src="docs/screenshots/phone-light-home.jpg" width="140" alt="Home, light theme"> | <img src="docs/screenshots/phone-light-now-playing.jpg" width="140" alt="Now playing, light theme"> | <img src="docs/screenshots/phone-light-lyrics.jpg" width="140" alt="Lyrics, light theme"> | <img src="docs/screenshots/phone-light-album.jpg" width="140" alt="Album, light theme"> | <img src="docs/screenshots/phone-light-artist.jpg" width="140" alt="Artist, light theme"> | <img src="docs/screenshots/phone-light-search.jpg" width="140" alt="Search, light theme"> |

On the desktop, the navigation and the playlists sit in a sidebar, and the player bar shows the waveform of the song.

<img src="docs/screenshots/desktop-dark-home.jpg" width="49%" alt="Home on the desktop, dark theme"> <img src="docs/screenshots/desktop-light-album.jpg" width="49%" alt="An album on the desktop, light theme">

On the Apple Watch, Puffer plays without the iPhone and controls the Music Assistant speakers.

<img src="docs/screenshots/watch-home.png" width="140" alt="Home on the Apple Watch"> <img src="docs/screenshots/watch-album.png" width="140" alt="An album on the Apple Watch"> <img src="docs/screenshots/watch-now-playing.png" width="140" alt="Now playing on the Apple Watch"> <img src="docs/screenshots/watch-speaker.png" width="140" alt="A Music Assistant speaker on the Apple Watch">

The screenshots show an invented library. `make screenshots` renders them again.

## Features

### Library and playback

- Home has shelves for recently played, recently added and most played albums. Other shelves show recent playlists, favourites, downloads and Discover (random albums). Users choose the shelves and their order. Users can also pin a filtered view to Home as a shelf.
- The library lists playlists, artists, albums, genres and songs. Albums, songs, artists and playlists have filters, and each list has a search.
- Users choose the tabs of the navigation bar (Home, Library, Search, Playlists, Artists, Albums, Downloaded) and the order of the library sections.
- Mixes for you makes mixes from the sonic analysis of the server. One of them is a mix for each artist of the week. Users can add songs to a mix and change their order.
- The artist page sorts the releases into albums, EPs, singles, live albums and compilations. When users tap a top song, the top songs after it play next.
- Search keeps the recent searches.
- The now-playing view fills the screen with the album artwork, and the colours of the app follow the artwork. Puffer has a dark theme and a light theme.
- On servers with the OpenSubsonic `songWaveform` extension, the seek bar shows the waveform of the song. The seek bar also shows how much of the song is ready to play.
- On servers with the `songLyrics` extension, a tap on the artwork shows the lyrics.
- A badge shows the format and quality of the song that plays. A tap on the badge shows the song info and the signal path from the file to the output.
- Below the player, tabs show the songs played, the queue and the rest of the album. Other tabs show the other albums of the artist, the biography of the artist and similar artists.
- Users can drag songs to change the order of the queue and save the queue as a playlist. A list keeps the earlier queues, and users can play them again.
- Instant mix starts a queue of songs similar to one song. The songs come from `getSimilarSongs` or from the sonic analysis of the server.
- Endless radio adds similar songs when the queue gets to its last song.
- A sleep timer makes the volume lower to zero and pauses playback. It stops after a set time, at the end of the song or at the end of the album.
- Users give songs a rating with stars. A double tap on the artwork, or the song menu, adds an item to their library.
- Users make and edit playlists. Songs in a playlist move with a drag. A playlist has a name, a description, a cover made from its title, and a public or private setting.
- Crossfade fades one song into the next. It does not fade between songs of the same album.
- Puffer makes the volume equal with the ReplayGain values from the server, per track or per album.
- Puffer gets the next songs of the queue before they play, so they start immediately. When users go back a few songs, Puffer plays them from the files it already has.
- Puffer sends each play to the server (scrobbling), so "Recently played" and "Most played" stay correct. When Puffer is offline, it keeps the plays and sends them when it is online again.
- Playback continues in the background. The lock screen and the Android notification have playback controls.
- The interface is available in English and 25 other languages.

### Downloads

- Users download songs, albums, playlists and artists. Each download is a pin. A song file stays on the device while one or more pins hold it.
- Thus, when users select "Remove download" on an album, Puffer keeps the songs that a downloaded playlist holds.
- A downloaded playlist stays the same as the playlist on the server. Puffer downloads the songs that the playlist gets on the server. It deletes the songs that the playlist no longer has.
- With "Automatic downloads" on, Puffer downloads each item that users add to their library.
- "Remove download" and "Remove from library" are two different actions.
- A download keeps the artwork, the waveform, the lyrics, the rating and the heart of each song. Thus, downloaded music shows in full when Puffer is offline.
- When someone deletes a song file outside Puffer, Puffer downloads it again.
- The library has a "Downloaded" section, which also shows the downloads in progress.
- When Puffer is offline, Home keeps its shelves and shows the music that can play. Puffer hides the buttons that need the server.
- In Settings, users set the download quality (original or transcoded), downloads over cellular data and a storage limit.
- With "Optimize storage" on, Puffer deletes the songs that only automatic downloads hold, starting with the songs played longest ago.
- On a desktop computer, users pick a library folder for the downloads. Puffer puts each album in `Music/<artist>/<album>/` with the album cover.
- The library folder also has an M3U8 file for each downloaded playlist and an `iTunes Library.xml` file.

### Speakers

- Puffer connects to [Music Assistant](https://music-assistant.io) and plays the queue on any Music Assistant player.
- Music Assistant gets the audio from the Subsonic server. It sends the audio to the speakers over [Sendspin](https://www.sendspin-audio.com).
- The "Play on" sheet lists the players with their icons, the music that they play and their volume. From the sheet, users pause and start players, and group speakers.
- Users can disconnect Puffer from a player, and the player continues to play.
- The lock screen shows and controls the Music Assistant player.
- Puffer can stay on the speaker when Puffer starts again or when the network stops for a short time. Puffer can also leave the speaker when the phone leaves the local network.
- When a Music Assistant player is the output, Search can also search all Music Assistant providers. The results include songs, albums, artists, playlists, podcasts, audiobooks, radio and more.
- Users can browse the albums, playlists, artists, podcasts and audiobooks that Music Assistant finds. Each one has a page with its songs, episodes or chapters, and each episode shows the time left.
- All the music on these pages plays on the Music Assistant player.
- With "Play as a speaker" on, the phone joins Music Assistant as a Sendspin player. The phone then plays in sync with the other speakers.
- The phone pairs with Music Assistant through the pairing token in the Music Assistant settings. Puffer encrypts the connection.

### Apple Watch

- The watch app comes with the iOS app. It signs in to the server of the iPhone and to its Music Assistant server. The iPhone sends a token, not the password.
- The watch plays music from the server without the iPhone, also over Bluetooth headphones in the background.
- Users browse recently played, recently added, favourites and playlists, open albums and artists, and play or shuffle them.
- The player has the queue, endless radio, shuffle, repeat, instant mix and the heart, as on the phone. Puffer sends each play to the server.
- Users play music on a Music Assistant speaker, pause it, skip songs and set its volume with the Digital Crown.

### Desktop, car and kiosk

- In a wide window, Puffer has a sidebar, a player bar and a queue panel. It also has menus on the right mouse button and keyboard shortcuts.
- On Linux and Windows, the media controls of the system show and control playback.
- In Android Auto, users can browse and search the library, and play music from it.
- A Raspberry Pi kiosk image starts Puffer full screen when the computer starts. Puffer reads its servers and settings from a file on the boot partition ([`distribution/kiosk`](distribution/kiosk)).
- Short screens have a special layout. An on-screen keyboard opens when users tap a text field.

### Privacy

Puffer connects only to the servers that users configure. It has no advertising, no analytics and no proprietary dependencies.

## Requirements

- A Subsonic or OpenSubsonic server. Puffer signs in with a username and a password. On servers with the OpenSubsonic `apiKeyAuthentication` extension, Puffer can sign in with an API key.
- For multi-room playback, a Music Assistant server at its full URL, such as `http://<host>:8095`. Puffer signs in with a long-lived access token or with a username and a password.

## Install

- Android: APKs are on [GitHub Releases](https://github.com/Boarlab/puffer/releases) and in the F-Droid repository at [boarlab.github.io/puffer/fdroid/repo](https://boarlab.github.io/puffer/fdroid/repo?fingerprint=BEF73814AF9AAA087C0D1E1585B92777674363B35CBE50D125C04846593D8ECF). The key that signs them has the fingerprint `BEF73814AF9AAA087C0D1E1585B92777674363B35CBE50D125C04846593D8ECF`.
- iOS and Apple Watch: not published yet. The watch app comes with the iOS app.
- macOS: a zipped app on [GitHub Releases](https://github.com/Boarlab/puffer/releases). The app has no Apple Developer ID signature. Thus, the first start needs System Settings → Privacy & Security → Open Anyway.
- Windows: a zipped folder on [GitHub Releases](https://github.com/Boarlab/puffer/releases). Unzip it and run `puffer.exe`. The build has no signature, so Windows SmartScreen may show a warning at the first start.
- Linux: bundles for x64 and arm64 on [GitHub Releases](https://github.com/Boarlab/puffer/releases). Unpack one bundle and run `puffer`. Puffer needs libmpv and libsecret.
- Raspberry Pi: a kiosk image on [GitHub Releases](https://github.com/Boarlab/puffer/releases). The instructions to install it are in [`distribution/kiosk`](distribution/kiosk/README.md).

## Build

Puffer is a Flutter app. `environment.flutter` in `pubspec.yaml` sets the Flutter version.

```sh
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter test
flutter run
```

The Linux and Windows builds play audio through media_kit.

- Linux needs the development packages of libsecret and mpv (`libsecret-devel` and `mpv-devel` on Fedora).
- The Windows build downloads mpv itself. It needs Visual Studio 2022 with the C++ workload.
- iOS and macOS builds need a Mac with Xcode.

To build the Android APKs:

```sh
flutter build apk --release --split-per-abi
```

## License

Puffer is free software under the [GNU General Public License v3.0 or later](LICENSE).

The logo and app icons are in [`assets/brand`](assets/brand). The fonts are Noto Sans and Libre Franklin, both under the SIL Open Font License 1.1 ([`assets/fonts`](assets/fonts)).
