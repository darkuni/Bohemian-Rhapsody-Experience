#!/bin/sh
cd "$(dirname "$0")"
chmod +x BoRhapVR.arm64 2>/dev/null
exec ./BoRhapVR.arm64 --rendering-method mobile "$@" -- --trivia=random > log.txt 2>&1
