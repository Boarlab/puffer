# Flathub

The Flatpak ID is `io.github.boarlab.puffer`. This folder holds the files the app installs: the desktop entry, the AppStream metadata and the icon. The manifest installs them from the release tag.

## Requirements of Flathub

- Flathub builds the app from source without network access. A manifest that repackages the Linux bundles of a release is refused. flatpak-flutter (https://github.com/TheAppgineer/flatpak-flutter) turns a manifest with the Flutter SDK and the app as sources into one that lists every pub package as a source.
- The `sqlite3` package downloads a prebuilt library unless the `source: system` hook option tells it to use the SQLite of the runtime. Remove the prebuilt `libsqlite3.so` and its patch, which flatpak-flutter adds, from `generated/sources/pubspec.json`.
- The runtime has no libmpv, so the manifest builds libass, libplacebo and mpv before the app.
- Flathub refuses a manifest with AI-generated or AI-assisted content, and AI must not open or write the submission pull request. The submission discloses the AI-generated parts of the app. See https://docs.flathub.org/docs/for-app-authors/requirements#generative-ai-policy.

## Build and lint

```sh
flatpak remote-add --if-not-exists --user flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak install --user -y flathub org.flatpak.Builder
flatpak run --command=flathub-build org.flatpak.Builder --install io.github.boarlab.puffer.yml
flatpak run io.github.boarlab.puffer
flatpak run --command=flatpak-builder-lint org.flatpak.Builder manifest io.github.boarlab.puffer.yml
flatpak run --command=flatpak-builder-lint org.flatpak.Builder repo repo
```

## Submission

Fork https://github.com/flathub/flathub, branch from `new-pr`, add the manifest and its `generated/` folder, and open a pull request against `new-pr` titled "Add io.github.boarlab.puffer", as https://docs.flathub.org/docs/for-app-authors/submission describes.

## Each release

Once the app is on Flathub, the manifest lives in `flathub/io.github.boarlab.puffer`. Each release needs a new tag and new pub sources in the manifest, so run flatpak-flutter again. Each release also adds a `<release>` line to `io.github.boarlab.puffer.metainfo.xml`.
