#!/bin/zsh
set -eu
cd "${0:A:h}"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/last-question-package.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
kit="$scratch/LastQuestion"
project="$kit/LastQuestionSource"
mkdir -p "$project/Sources" "$project/Resources" "$project/Tests"

# 앱과 소스가 같은 버전이 되도록 내보낼 소스만 복사해 빌드한다.
cp -X .gitignore .swift-format AppIcon.png Icon.swift Info.plist README.md build.sh test.sh package.sh "$project/"
cp -X Sources/*.swift "$project/Sources/"
cp -X Resources/*.png "$project/Resources/"
cp -X Tests/*.swift "$project/Tests/"
cp -X START.txt LICENSE "$project/"
cp -X LICENSE "$kit/"
cp -X START.txt "$kit/START.txt"
zsh "$project/build.sh" --universal
ditto -c -k --norsrc --noextattr --noacl --keepParent "$kit" "$scratch/LastQuestion-Mac.zip"
unzip -tq "$scratch/LastQuestion-Mac.zip"
mv -f "$scratch/LastQuestion-Mac.zip" "$PWD/../LastQuestion-Mac.zip"
echo "$PWD/../LastQuestion-Mac.zip"
