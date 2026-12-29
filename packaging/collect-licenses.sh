#!/bin/sh
# Licence texts of the Rust libraries that end up in the binaries, taken
# from the vendored sources. Only real dependencies for x86_64 Linux: the
# vendor folder also has crates for other systems and build tools.
#   usage: collect-licenses.sh OUTPUT_FILE     (from the source folder)
set -e
out="$1"
: > "$out"
missing=
# cargo vendor may put the version in the folder names (it does on OBS)
for apache in vendor/serde/LICENSE-APACHE vendor/serde-[0-9]*/LICENSE-APACHE; do
    [ -f "$apache" ] && break
done
[ -f "$apache" ] || { echo "no text of the Apache licence in vendor/" >&2; exit 1; }
cargo tree --workspace --offline --locked --edges normal,no-proc-macro --target x86_64-unknown-linux-gnu \
    --prefix none --format '{p}|{l}' | sed 's/ (\*)$//' | grep -v -e '(/' -e '^|*$' | sort -u > "$out.list"
while IFS='|' read -r package license; do
    name="${package%% *}"; version="${package#* v}"; version="${version%% *}"
    dir=
    for d in "vendor/$name-$version" "vendor/$name"; do
        if [ -f "$d/Cargo.toml" ] && grep -q "^version = \"$version\"" "$d/Cargo.toml"; then dir="$d"; break; fi
    done
    printf '\n======== %s %s (%s)\n' "$name" "$version" "$license" >> "$out"
    found=
    [ -n "$dir" ] && for f in "$dir"/LICEN[SC]E* "$dir"/COPYING* "$dir"/UNLICENSE* "$dir"/COPYRIGHT* "$dir"/LICENSES/*; do
        [ -f "$f" ] || continue
        printf '\n---- %s\n\n' "$(basename "$f")" >> "$out"
        cat "$f" >> "$out"
        found=1
    done
    # Some publish only the name of the licence: the Apache text is the
    # same for everyone
    if [ -z "$found" ]; then
        case "$license" in
            *Apache-2.0*) printf '\nNo licence file in the crate; used under Apache-2.0:\n\n' >> "$out"; cat "$apache" >> "$out" ;;
            *) missing="$missing $name" ;;
        esac
    fi
done < "$out.list"
rm -f "$out.list"
[ -z "$missing" ] || { echo "no licence text for:$missing" >&2; exit 1; }
