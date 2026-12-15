<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/brand/puffer-lockup-horizontal-on-dark.svg">
    <img src="assets/brand/puffer-lockup-horizontal-on-light.svg" alt="Puffer" width="320">
  </picture>
</h1>

A music player for Android, iOS, macOS, Windows and Linux for Subsonic and OpenSubsonic servers (Navidrome, Gonic, Airsonic-Advanced, …). The interface follows Plexamp, downloads follow Apple Music, and multi-room playback goes through [Music Assistant](https://music-assistant.io).

The app is in early development.

| Home | Now playing | Recently played | Search | Track menu |
| --- | --- | --- | --- | --- |
| <img src="docs/screenshots/home-dark.webp" width="200"> | <img src="docs/screenshots/now-playing-dark.webp" width="200"> | <img src="docs/screenshots/recently-played-dark.webp" width="200"> | <img src="docs/screenshots/search-dark.webp" width="200"> | <img src="docs/screenshots/track-menu-dark.webp" width="200"> |
| <img src="docs/screenshots/home-light.webp" width="200"> | <img src="docs/screenshots/now-playing-light.webp" width="200"> | <img src="docs/screenshots/recently-played-light.webp" width="200"> | <img src="docs/screenshots/search-light.webp" width="200"> | <img src="docs/screenshots/track-menu-light.webp" width="200"> |

## Features

### Library and playback

- Home has shelves for recently played, recently added and most played albums, recent playlists, favourites, downloads and Discover (random albums). A person chooses which shelves it shows and in what order, and pins their own from a filtered view.
- The library lists playlists, artists, albums, genres and songs. Albums, songs, artists and playlists have filters, and every list has a search. A person chooses the tabs of the navigation bar (Home, Library, Search, Playlists, Artists, Albums, Downloaded) and the order of the library sections.
- Mixes for you builds mixes from the sonic analysis of the server, among them a mix for each artist of the week; a person adds to them and reorders them.
- The page of an artist groups the releases into albums, EPs, singles, live albums and compilations, and its top songs play on after the one tapped. Search keeps the recent searches.
- The now-playing view fills the screen with the album artwork, and the colours of the app follow the artwork. The app has a dark and a light theme. The seek bar shows the waveform of the song on servers with the OpenSubsonic `songWaveform` extension, and how much of the song has loaded. A tap on the artwork shows the lyrics on servers with `songLyrics`.
- A badge shows the format and quality of what plays; a tap on it shows the song info and the signal path from the file to the output.
- Below the player, tabs show the songs played, the queue, the rest of the album, the artist's other albums, the artist's biography and similar artists. The queue reorders by dragging and saves as a playlist, and earlier queues come back from a list.
- Instant mix starts a queue of songs similar to a song, from `getSimilarSongs` or the sonic analysis of the server. Endless radio adds similar songs when the queue reaches its last song. A sleep timer fades out and pauses playback after a set time, at the end of the song or at the end of the album.
- A person rates songs with stars, adds items to their library with a double tap on the artwork or from the song menu, and creates and edits playlists: songs reorder by dragging, and a playlist has a name, a description, a cover made from its title and a public or private setting.
- Crossfade fades one song into the next, except between songs of the same album.
- Volume is normalised with the ReplayGain values the server reports, per track or per album.
- The next songs of the queue are fetched ahead of playback, so they start at once, and going back a few songs plays from the fetched file.
- Plays are reported to the server (scrobbling), so "Recently played" and "Most played" stay up to date; plays made offline are reported once the app is online again.
- Playback continues in the background, with controls on the lock screen and in the Android notification.
- The interface is translated into 25 languages besides English.

### Downloads

Downloads follow Apple Music.

- A person downloads a song, an album, a playlist or an artist. Each download is a pin, and a song file stays on the device while any pin holds it. Thus removing an album download keeps the songs that a downloaded playlist holds.
- A downloaded playlist stays in sync with the server: added songs are downloaded and removed songs are deleted.
- With "Automatic downloads" on, every item a person adds to their library is downloaded.
- "Remove download" and "Remove from library" are two separate actions.
- A download keeps the artwork, the waveform, the lyrics, the rating and the heart of each song, so downloaded music shows in full offline. Files deleted outside Puffer are downloaded again.
- The library has a "Downloaded" section with the downloads in progress. Offline, Home keeps its shelves with the music that can play, and the buttons that need the server go away.
- Settings sets the download quality (original or transcoded), downloads over cellular, and a storage limit. With "Optimize storage" on, the app removes the least recently played songs that only automatic downloads hold.
- On the desktop, downloads go into a library folder a person picks, as `Music/<artist>/<album>/` with the album cover, an M3U8 file for each downloaded playlist and an `iTunes Library.xml`.

### Speakers

- Puffer connects to [Music Assistant](https://music-assistant.io) and plays the queue on any of its players. Music Assistant fetches the audio from the Subsonic server and sends it to the speakers over [Sendspin](https://www.sendspin-audio.com).
- The "Play on" sheet lists the players with their icon, what they play and their volume, pauses and resumes them, groups speakers, and disconnects from a player without stopping it. The lock screen shows and controls the Music Assistant player.
- Puffer can stay on the speaker across restarts and network drops, and can leave it when the phone leaves the local network.
- While a Music Assistant player is the output, Search can also look through every Music Assistant provider: songs, albums, artists, playlists, podcasts, audiobooks, radio and more. Albums, playlists, artists, podcasts and audiobooks open a page that lists their songs, episodes or chapters, with what is left of each episode, and everything plays on the player.
- With "Play as a speaker" on, the phone joins Music Assistant as a Sendspin player and plays in sync with the other speakers. The phone pairs with Music Assistant through the pairing token in the Music Assistant settings, over an encrypted connection.

### Desktop, car and kiosk

- In a wide window, Puffer has a sidebar, a player bar, a queue panel, menus on the right click and keyboard shortcuts. The media controls of Linux and Windows show and control playback.
- Android Auto browses and searches the library and plays from it.
- A Raspberry Pi kiosk image starts Puffer full screen at boot and reads its servers and settings from a file on the boot partition ([`distribution/kiosk`](distribution/kiosk)). Short screens get a layout of their own, and an on-screen keyboard opens for text fields.

### Privacy

The app connects only to the servers a person configures. It has no advertising, no analytics and no proprietary dependencies.

## Requirements

- A Subsonic or OpenSubsonic server. Puffer signs in with a username and a password, or with an API key on servers that support the OpenSubsonic `apiKeyAuthentication` extension.
- For multi-room playback, a Music Assistant server, reached at its full URL, such as `http://<host>:8095`, with a long-lived access token or a username and a password.

## Install

- Android: APKs are on [GitHub Releases](https://github.com/Boarlab/puffer/releases) and in the F-Droid repository at [boarlab.github.io/puffer/fdroid/repo](https://boarlab.github.io/puffer/fdroid/repo?fingerprint=BEF73814AF9AAA087C0D1E1585B92777674363B35CBE50D125C04846593D8ECF), signed with the key of fingerprint `BEF73814AF9AAA087C0D1E1585B92777674363B35CBE50D125C04846593D8ECF`.
- iOS: not yet published.
- macOS: a zipped app on [GitHub Releases](https://github.com/Boarlab/puffer/releases). It is not signed with an Apple Developer ID, so the first launch needs System Settings → Privacy & Security → Open Anyway.
- Windows: a zipped folder on [GitHub Releases](https://github.com/Boarlab/puffer/releases); unzip it and run `puffer.exe`. Windows SmartScreen may warn on the first launch, as the build is not signed.
- Linux: bundles for x64 and arm64 on [GitHub Releases](https://github.com/Boarlab/puffer/releases); unpack one and run `puffer`. It needs libmpv and libsecret.
- Raspberry Pi: a kiosk image on [GitHub Releases](https://github.com/Boarlab/puffer/releases); [`distribution/kiosk`](distribution/kiosk/README.md) explains how to set it up.

## Build

Puffer is a Flutter app. `environment.flutter` in `pubspec.yaml` sets the Flutter version.

```sh
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter test
flutter run
```

The Linux and Windows builds play audio through media_kit. Linux needs the development packages of libsecret and mpv (`libsecret-devel` and `mpv-devel` on Fedora); the Windows build fetches mpv itself and needs Visual Studio 2022 with the C++ workload. iOS and macOS builds need a Mac with Xcode.

To build the Android APKs:

```sh
flutter build apk --release --split-per-abi
```

## License

Puffer is free software under the [GNU General Public License v3.0 or later](LICENSE).

The logo and app icons are in [`assets/brand`](assets/brand). The fonts are Noto Sans and Inter Tight, both under the SIL Open Font License 1.1 ([`assets/fonts`](assets/fonts)).
