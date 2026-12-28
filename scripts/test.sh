#!/bin/zsh
# Runs tests with only the Command Line Tools installed. Usage: scripts/test.sh [--scratch-path X] [--filter Y]
cd "${0:A:h}/.."
D=/Library/Developer/CommandLineTools/Library/Developer
F=$D/Frameworks
if [[ "$(xcode-select -p)" == *CommandLineTools* ]]; then
  exec swift test -Xswiftc -F$F -Xlinker -F$F -Xlinker -rpath -Xlinker $F -Xlinker -rpath -Xlinker $D/usr/lib "$@"
fi
exec swift test "$@"
