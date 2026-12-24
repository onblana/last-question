#!/bin/zsh
set -eu
cd "${0:A:h}"

targets=("$(uname -m)")
if [[ "${1:-}" == --universal ]]; then
    targets=(arm64 x86_64)
    shift
fi
destination="${1:-$PWD/../Last Question.app}"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/last-question-build.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/Last Question.iconset"

# 현재 Mac에서는 아이콘 도구만 실행한다. 앱은 대상별로 컴파일한 뒤 서명한다.
minimum="$(plutil -extract LSMinimumSystemVersion raw Info.plist)"
binaries=()
for cpu in "${targets[@]}"; do
    echo "Last Question 빌드 중 ($cpu)"
    swiftc -swift-version 5 -module-name Last_Question -target "$cpu-apple-macosx$minimum" -O Sources/*.swift -o "$scratch/$cpu"
    binaries+=("$scratch/$cpu")
done
swiftc -swift-version 5 -O Icon.swift -o "$scratch/icon"
"$scratch/icon" "$scratch/Last Question.iconset" "$PWD/AppIcon.png"
iconutil -c icns "$scratch/Last Question.iconset" -o "$scratch/Last Question.icns"

mkdir -p "$destination/Contents/MacOS" "$destination/Contents/Resources"
binary="$destination/Contents/MacOS/Last Question"
if (( ${#binaries[@]} > 1 )); then
    lipo -create "${binaries[@]}" -output "$scratch/app"
else
    mv "$binaries[1]" "$scratch/app"
fi
mv -f "$scratch/app" "$binary"
cp "$scratch/Last Question.icns" Resources/*.png "$destination/Contents/Resources/"
cp Info.plist "$destination/Contents/Info.plist"
plutil -lint "$destination/Contents/Info.plist"
codesign --force --sign - "$destination"
codesign --verify --strict --all-architectures "$destination"
for cpu in "${targets[@]}"; do lipo "$binary" -verify_arch "$cpu"; done
echo "$destination"
