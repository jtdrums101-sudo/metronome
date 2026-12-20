#!/bin/sh
# Quick build + test without CMake (macOS). Windows/Android use CMakeLists.txt.
set -e
cd "$(dirname "$0")"
mkdir -p out
FLAGS="-std=c++17 -O2 -Wall -Wextra -Iinclude"
SRC="src/engine.cpp src/sounds.cpp src/wav.cpp src/flac.cpp src/tuner.cpp src/analysis.cpp src/analysis_api.cpp"
# miniaudio is compiled separately without warnings noise
clang++ -std=c++17 -O2 -Iinclude -fPIC -c src/audio_out.cpp -o out/audio_out.o
clang++ $FLAGS -shared -fPIC -o out/libmetronome_core.dylib $SRC out/audio_out.o
clang++ $FLAGS -o out/core_tests test/test_main.cpp test/test_analysis.cpp $SRC out/audio_out.o -framework CoreAudio -framework AudioToolbox -framework CoreFoundation
clang++ $FLAGS -o out/play_demo test/play_demo.cpp -Lout -lmetronome_core -Wl,-rpath,@executable_path
./out/core_tests
