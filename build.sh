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

cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>LaunchpadCueBridge</string>
    <key>CFBundleIdentifier</key>
    <string>local.launchpad-cue-bridge</string>
    <key>CFBundleName</key>
    <string>Launchpad Cue Bridge</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleVersion</key>
    <string>11</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
PLIST
cp "$project_dir/Launchpad Cue Bridge.midi.csv" "$project_dir/read-cue-colors.py" "$app_dir/Contents/Resources/"
/usr/bin/codesign --force --sign - "$app_dir"
