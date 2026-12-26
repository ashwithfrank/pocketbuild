# PocketBuild v1.0.0

## Setup
1. GitHub > Settings > Developer settings > OAuth Apps > New. Any homepage and callback URL.
   Tick **Enable Device Flow** and copy the Client ID.
2. Create the project, then copy the zip contents over it (replace files):

       flutter create --org com.aos --platforms android pocketbuild

3. Run:

       cd pocketbuild
       flutter pub get
       flutter run --dart-define=GITHUB_CLIENT_ID=your_id

   Release APK: `flutter build apk --release --dart-define=GITHUB_CLIENT_ID=your_id`

## Test
Use a public repo with pubspec.yaml at its root. The first build adds
`.github/workflows/pocketbuild.yml` to the default branch.
Allow "install unknown apps" when Android asks.

## Known limits
- Builds are debug APKs. If Android says the signature conflicts, uninstall the old app first.
- Leaving the build screen stops tracking (the build still runs on GitHub).
- If you delete or edit the workflow file, the app will not overwrite an existing one.
