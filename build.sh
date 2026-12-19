#!/bin/zsh
set -eu

project_dir=${0:A:h}
app_dir="$project_dir/build/Launchpad Cue Bridge.app"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"

cd "$project_dir"
build_path="$project_dir/build/swiftpm"
xcrun swift build -c release --scratch-path "$build_path" --product LaunchpadCueBridge
bin_path=$(xcrun swift build -c release --scratch-path "$build_path" --show-bin-path)
cp "$bin_path/LaunchpadCueBridge" "$app_dir/Contents/MacOS/LaunchpadCueBridge"

cp "$project_dir/Resources/Info.plist" "$app_dir/Contents/Info.plist"
cp "$project_dir/Launchpad Cue Bridge.midi.csv" "$project_dir/read-cue-colors.py" "$app_dir/Contents/Resources/"
/usr/bin/codesign --force --sign - "$app_dir"
