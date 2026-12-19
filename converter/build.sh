#!/bin/bash
# Builds the converter as one static program per system. Run on Ubuntu 24.04 with:
#   apt install build-essential nasm mingw-w64 gcc-aarch64-linux-gnu g++-aarch64-linux-gnu   (and Go 1.24+)
# usage: ./build.sh [native|x86_64-w64-mingw32|aarch64-linux-gnu ...]   (default: all three)
# On a Mac (Xcode tools and Go): ./build.sh mac-arm64 mac-x86_64
set -e
cd "$(dirname "$0")"; HERE=$PWD; W=$HERE/build; S=$W/src; mkdir -p $S
get() { [ -d $S/$1 ] && return; mkdir -p $S/$1; curl -sSL "$2" | tar xz -C $S/$1 --strip-components=1; }
get ogg https://github.com/xiph/ogg/releases/download/v1.3.5/libogg-1.3.5.tar.gz
get vorbis https://github.com/xiph/vorbis/releases/download/v1.3.7/libvorbis-1.3.7.tar.gz
get theora http://archive.ubuntu.com/ubuntu/pool/main/libt/libtheora/libtheora_1.2.0+dfsg.orig.tar.gz
[ -d $S/ffmpeg ] || git clone -q --depth 1 --branch n7.1.1 https://github.com/FFmpeg/FFmpeg $S/ffmpeg
sed -i.bak "s/-force_cpusubtype_ALL//g" $S/vorbis/configure   # current Apple compilers reject it
BASE="-O3 -ffunction-sections -fdata-sections"
for T in ${@:-native x86_64-w64-mingw32 aarch64-linux-gnu}; do
  P=$W/$T; H=""; export CFLAGS="$BASE"; unset CC
  case $T in native) ;; mac-*) M=${T#mac-}; export CC="clang -arch $M" CFLAGS="$BASE -mmacosx-version-min=11.0"; H="--host=${M/arm64/aarch64}-apple-darwin";; *) H="--host=$T";; esac
  if [ ! -f $P/lib/libavcodec.a ]; then
    for l in ogg vorbis theora; do
      mkdir -p $W/o/$T/$l; cd $W/o/$T/$l; E=""
      [ $l = vorbis ] && E="--disable-oggtest"
      [ $l = theora ] && E="--disable-examples --disable-spec --disable-doc --disable-oggtest --disable-vorbistest"
      [ $l = theora ] && case $T in *mingw32|mac-*) E="$E --disable-asm";; esac   # its x86 assembly breaks on Win64
      $S/$l/configure $H --prefix=$P --disable-shared --enable-static --with-ogg=$P $E >cfg.log
      if [ $l = theora ]; then make -C lib -j4 install >mk.log; make -C include install >>mk.log; else make -j4 install >mk.log; fi
    done
    mkdir -p $W/o/$T/ffmpeg; cd $W/o/$T/ffmpeg
    case $T in native) A="";; mac-*) A="--arch=$M --target-os=darwin --enable-cross-compile --disable-x86asm";; *mingw32) A="--arch=x86_64 --target-os=mingw32 --enable-cross-compile --cross-prefix=$T- --disable-pthreads --enable-w32threads";; *) A="--arch=aarch64 --target-os=linux --enable-cross-compile --cross-prefix=$T-";; esac
    $S/ffmpeg/configure $A ${CC:+--cc="$CC"} --prefix=$P --enable-static --disable-shared --disable-everything --disable-programs --disable-doc --disable-autodetect --disable-network --disable-avdevice --disable-avfilter --disable-swscale --disable-swresample --disable-postproc --disable-debug --enable-decoder=h264 --enable-parser=h264 --enable-demuxer=mov >cfg.log
    make -j4 install >mk.log 2>&1
  fi
  cd $HERE; X=""; L="-static -Wl,--gc-sections"; DEP=""
  case $T in native) OS=linux AR=amd64 C=gcc CX=g++ O=bhe-converter.x86_64;; mac-*) OS=darwin AR=${M/x86_64/amd64} C="$CC" CX="clang++ -arch $M" O=bhe-converter.$T L="" DEP=-mmacosx-version-min=11.0;; *mingw32) OS=windows AR=amd64 C=$T-gcc-posix CX=$T-g++-posix O=bhe-converter.exe X="-lbcrypt -lole32 -luser32";; *) OS=linux AR=arm64 C=$T-gcc CX=$T-g++ O=bhe-converter.arm64;; esac
  CGO_ENABLED=1 CC="$C" CXX="$CX" GOOS=$OS GOARCH=$AR CGO_CFLAGS="-I$P/include $DEP" CGO_CXXFLAGS="-I$P/include $DEP" CGO_LDFLAGS="-L$P/lib $DEP" go build -trimpath -ldflags "-s -w -X main.version=${VERSION:-dev} -linkmode external -extldflags '$L $X'" -o $W/$O .
  ls -la $W/$O
done
