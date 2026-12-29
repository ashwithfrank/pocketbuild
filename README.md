# PocketBuild

Edit and build Flutter apps from your Android phone. Builds run on GitHub Actions in your own account, so the phone needs no Flutter SDK.

**Current version:** 1.5.0

## Features
- Sign in with GitHub (device flow) and browse your repos
- Code editor: file browser, Dart highlighting, undo and redo, symbol keys, auto-saved drafts, commit and push
- Debug or release APK builds for your device, with live progress
- Signing key: create, back up and restore; release builds are signed with it
- Builds and downloads continue while you browse the app, with a status card
- New-project form: app name, package name, description, private or public
- Build history, logs, download progress and re-download
- Downloads, Settings and About screens
- Neo-brutalist UI with light, dark and system themes
- Repo list saved on the device and refreshed when it changes
- New project from a starter template
- Add, rename and delete files and folders
- Commit all drafts at once
- In-app viewer for images, video and audio

## Setup
1. GitHub > Settings > Developer settings > OAuth Apps > New OAuth App. Tick **Enable Device Flow** and copy the Client ID. No client secret is needed.
2. For a fresh clone without an `android` folder or its Gradle files, run:

       flutter create --org com.aos --platforms android --project-name pocketbuild .

   Then run `git status` and restore any project files it replaced.
3. Create `env.json` in the project root and add it to `.gitignore`:

       { "GITHUB_CLIENT_ID": "your_id" }

4. Run or build:

       flutter pub get
       flutter run --dart-define-from-file=env.json
       flutter build apk --release --dart-define-from-file=env.json

**Windows:** if Kotlin fails with "Could not close incremental caches", add `kotlin.incremental=false` to `android/gradle.properties`.

## Publishing an update
The app checks the latest release of `ashwithfrank/pocketbuild`. To use another repo, add `"UPDATE_REPO": "owner/name"` to `env.json`. The repo must be public.

1. Raise the version in `pubspec.yaml` and `appVersion` in `lib/update.dart`.
2. Build with `--release` and publish a GitHub release tagged like `v1.5.0`, with the APK attached.
3. Sign every release with the same key, or Android will refuse to update.

## Using it
1. Pick a repo that has `pubspec.yaml` at its root.
2. Edit files, then tap **Commit** to push all drafts to the default branch. Long-press an item to rename or delete it.
3. Tap **Build**, then **Build APK**, and download it from History.

## Good to know
- The first build adds `.github/workflows/pocketbuild.yml` to the default branch.
- The app requests `repo` and `workflow` access, which covers all your repos.
- APKs stay on GitHub for 5 days. Private repos use your Actions minutes and storage.
- Without a signing key, release builds use a cached test key. GitHub drops unused caches after about a week, which changes the key.
- The first build commits the `android` folder to your repo.
- PocketBuild replaces older versions of its workflow file, including hand edits.
-  On a signature conflict, uninstall the older app first (this erases its data).
- Creating, renaming and deleting commit immediately. Git keeps empty folders only through a `.gitkeep` file.
- New project names use lowercase letters, numbers and underscores.

## Releases
- **1.5.0:** update checker, redesigned settings, bold titles, animations, press effect, debug/release builds, new-project form, signing keys, background builds
- **1.4.0:** neo-brutalist UI, light/dark/system themes, bottom sheets, icon actions, saved repo list
- **1.3.0:** file management, new projects, commit all, media viewer, scroll fix
- **1.2.0:** code editor, bottom navigation, Downloads, Settings and About
- **1.1.0:** history, logs, download progress, leave warning, new icon
- **1.0.0:** sign in, build, download and install
