#!/bin/zsh
set -eu
cd "${0:A:h}"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/last-question-tests.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
minimum="$(plutil -extract LSMinimumSystemVersion raw Info.plist)"
flags=(-swift-version 5 -target "$(uname -m)-apple-macosx$minimum")
swiftc "${flags[@]}" -typecheck Sources/*.swift
swiftc "${flags[@]}" Sources/{Attachment,Model,ChatImage,ClaudeUsage,Command,Library,Transcript,Markdown,Store,Village}.swift Tests/main.swift -o "$scratch/tests"
if xcrun --find swift-format >/dev/null 2>&1; then
    xcrun swift-format lint --recursive --strict .
else
    echo "swift-format을 찾지 못해 코드 스타일 검사를 건너뜁니다." >&2
fi
"$scratch/tests"
