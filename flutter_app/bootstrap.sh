#!/bin/sh
set -eu
cd "$(dirname "$0")"
# Generate platform hosts in a disposable folder, leaving the Dart sources intact.
scratch=$(mktemp -d)
flutter create --no-pub --platforms=android,ios --org com.neelpenmetsa.labs.classic --project-name finaltake "$scratch/host"
for platform in android ios; do
  if [ ! -d "$platform" ]; then cp -R "$scratch/host/$platform" .; fi
done
sed -i.bak 's/android:label="finaltake"/android:label="FinalTake Classic"/' android/app/src/main/AndroidManifest.xml
for dir in android/app/src/main/res/mipmap-*; do cp assets/logo.png "$dir/ic_launcher.png"; done
flutter pub get
