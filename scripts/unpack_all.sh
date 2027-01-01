#!/bin/sh
# Unpacks every archive in the folder data into the folder unpacked. The name of an archive starts with the ID of its
# game, for example mhk_2.en.dat or mhk_3.sar.
set -eu
cd "$(dirname "$0")/.."

for file in data/*; do
    name=$(basename "$file")
    [ "$name" = README.md ] && continue
    echo "Unpacking $file"
    go run ./cmd/restomod unpack "${name%%.*}" "$file" "unpacked/${name%.*}"
done
