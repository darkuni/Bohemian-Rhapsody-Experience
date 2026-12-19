#!/bin/sh
cd "$(dirname "$0")"
chmod +x BoRhapVR.arm64 2>/dev/null
exec ./BoRhapVR.arm64 --rendering-method mobile "$@" -- --trivia=all > log.txt 2>&1
