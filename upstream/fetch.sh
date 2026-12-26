#!/bin/bash
# Download pinned upstream references without installing or running them.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
test "$#" = 1 || { echo "Usage: bash upstream/fetch.sh /path/to/new-source-directory"; exit 2; }
destination=$1
mkdir -- "$destination"
while IFS=$'\t' read -r name url commit; do
    target="$destination/$name"
    git init -q "$target"
    git -C "$target" fetch -q --depth 1 "$url" "$commit"
    git -C "$target" checkout -q --detach FETCH_HEAD
    test "$(git -C "$target" rev-parse HEAD)" = "$commit"
    printf 'Fetched %s at %s\n' "$name" "$commit"
done < "$here/sources.tsv"
