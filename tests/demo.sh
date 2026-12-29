#!/bin/bash
# Runs the interface against throwaway snapshots with made-up packages: the
# real app, helpers, zypper and ocelado-update; nothing touches the system.
# Needs the same as zypper.sh.
#
#   tests/demo.sh /path/to/ocelado-update [ozyp options]
#   DEMO_DIR=/var/tmp/x keeps the sandbox between runs
set -uo pipefail
cd "$(dirname "$0")/.."
here="$PWD"
update="$(realpath "${1:?path to ocelado-update}")"; shift
cargo build -q -p ozyp-helper --features testing || exit 1
QMAKE="${QMAKE:-qmake6}" cargo build -q || exit 1
work="${DEMO_DIR:-$(mktemp -d /var/tmp/ozyp-demo.XXXXXX)}"
[ -n "${DEMO_DIR:-}" ] || trap 'rm -rf "$work"' EXIT
mkdir -p "$work"; cd "$work"
install -m 0755 "$update" ocelado-update; update="$work/ocelado-update"
first="$work/snapshots/41/snapshot"
if [ ! -e ids ]; then
    mkdir -p oss games ocelado specs bin run cache raw state "$first"
    mk() { # repo name version summary, header lines...
        local r="$1" n="$2" v="$3" s="$4"; shift 4
        { printf 'Name: %s\nVersion: %s\nRelease: 1.1\nSummary: %s\nLicense: MIT\nBuildArch: noarch\n' "$n" "$v" "$s"
          [ $# -gt 0 ] && printf '%s\n' "$@"
          printf '%%description\n%s. This text comes from the package itself and explains what it is for in a couple of lines.\n%%files\n' "$s"; } > "specs/$n.spec"
        rpmbuild -bb --quiet --define "_rpmdir $PWD/$r" --define "_topdir $PWD/build" "specs/$n.spec" >/dev/null 2>&1
    }
    mk oss kdenlive 25.12.0 "Non-linear video editor" "Requires: mlt" "Requires: frei0r-plugins" "Requires: libplacebo >= 7.351" "Provides: metainfo(org.kde.kdenlive.appdata.xml)"
    mk oss kdenlive-lang 25.12.0 "Translations for the kdenlive video editor" "Requires: kdenlive"
    mk oss shotcut 25.10.31 "Video and audio editor and creator" "Requires: mlt" "Provides: metainfo(org.shotcut.Shotcut.metainfo.xml)"
    mk oss mlt 7.34.1 "Multimedia framework for video editing" "Requires: libmovit8" "Requires: librtaudio7" "Requires: librubberband3"
    for l in libmovit8 librtaudio7 librubberband3 libvidstab1_2 libebur128-1; do mk oss $l 1.7.1 "Shared library"; done
    mk oss frei0r-plugins 2.5.0 "Collection of video effect plugins" "Requires: libvidstab1_2" "Requires: libebur128-1"
    mk oss mpv 0.40.0 "Advanced general-purpose multimedia and video player" "Requires: libplacebo >= 7.351"
    mk oss vlc 3.0.21 "Graphical media and video player"
    mk oss ffmpeg-8 8.0.1 "Set of libraries for working with video and audio"
    mk oss htop 3.4.1 "An interactive text-mode process viewer"
    mk oss pipewire-libjack 1.5.0 "PipeWire libjack replacement libraries"
    mk oss jack 1.9.22 "Jack audio connection kit" "Conflicts: pipewire-libjack"
    mk oss plasma6-workspace 6.5.4 "The KDE Plasma workspace"
    mk oss plasma6-desktop 6.5.4 "The KDE Plasma desktop" "Requires: plasma6-workspace"
    mk oss kernel-default 6.18.2 "The standard kernel"
    mk oss kernel-firmware-amdgpu 20251220 "Kernel firmware files for AMD graphics" "Requires: kernel-default"
    mk oss transactional-update 6.0.3 "Transactional updates with btrfs and snapshots"
    mk games videogame-tools 1.2 "Tools to capture video in games"
    mk ocelado ocelado-hello 0.2.1 "Welcome app for Ocelado Linux"
    mk ocelado patterns-ogc-handheld-desktop 1.0 "Ocelado Linux desktop" "Requires: plasma6-desktop"
    mkdir old; mk old libplacebo 7.349 "GPU video rendering library"; createrepo_c -q old
    zypper --root "$first" ar "dir://$work/old" old >/dev/null
    for r in "oss openSUSE" "games Games" "ocelado Ocelado"; do
        set -- $r "$@"; createrepo_c -q "$1"; zypper --root "$first" ar -n "$2" "dir://$work/$1" "$1" >/dev/null; shift 2
    done
    zypper --root "$first" --no-gpg-checks -n in --allow-unsigned-rpm --no-recommends libplacebo vlc ffmpeg-8 htop pipewire-libjack kernel-firmware-amdgpu \
        transactional-update ocelado-hello patterns-ogc-handheld-desktop >/dev/null 2>&1
    zypper --root "$first" rr old >/dev/null
    mk oss libplacebo 7.351 "GPU video rendering library"; createrepo_c -q oss
    mv "$first/var/lib/zypp/AutoInstalled" auto; rm -rf "$first"/var/*
    echo 41,41 > ids
fi
. "$here/tests/stubs.sh"
stubs "$work" "$first"
# no polkit here: run it directly, as pkexec would, without most variables
printf '#!/bin/bash\n[ -n "${DEMO_PKEXEC:-}" ] && exit "$DEMO_PKEXEC"\nexec "$@"\n' > bin/pkexec
printf '#!/bin/sh\ncase "$1" in remote-ls) echo org.kde.kdenlive; echo org.shotcut.Shotcut;; info) exit 1;; *) sleep 1;; esac\n' > bin/flatpak
chmod +x bin/pkexec bin/flatpak
make -s -C "$here" qm
export PATH="$work/bin:$PATH" OZYP_LIBEXEC="$here/target/debug" OZYP_TRANSLATIONS="$here/target/translations"
"$here/target/debug/ozyp" "$@"
