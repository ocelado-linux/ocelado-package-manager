#!/bin/bash
# End to end test of the root helpers with the real zypper and the real
# ocelado-update, on throwaway snapshots (plain folders) and repositories.
# Only transactional-update, btrfs, findmnt, snapper and systemd-sysext are
# stand-ins. Needs root, zypper, rpmbuild, createrepo_c and gpg.
#
#   tests/zypper.sh /path/to/ocelado-update
set -uo pipefail
cd "$(dirname "$0")/.."
here="$PWD"
update="$(realpath "${1:?path to ocelado-update}")"
cargo build -q -p ozyp-helper --features testing || exit 1
bin="$PWD/target/debug"
work="$(mktemp -d /var/tmp/ozyp-test.XXXXXX)"
trap 'umount "$work/snapshots/41/snapshot" 2>/dev/null; rm -rf "$work"' EXIT
cd "$work"
mkdir -p repo specs bin snapshots/41 run cache raw state
install -m 0755 "$update" ocelado-update; update="$work/ocelado-update"
fails=0
ok() { echo "ok    $1"; }
ko() { echo "FAIL  $1"; [ $# -gt 1 ] && echo "$2" | head -c 1500 | sed 's/^/      /'; fails=$((fails + 1)); }
has() { case "$2" in *"$3"*) ok "$1" ;; *) ko "$1 (no «$3»)" "$2" ;; esac; }
is() { [ "$2" = "$3" ] && ok "$1" || ko "$1: $2 != $3"; }

mk() { # name, header lines...
    local n="$1"; shift
    { printf 'Name: %s\nVersion: 1\nRelease: 1\nSummary: The %s package\nLicense: MIT\nBuildArch: noarch\n' "$n" "$n"
      [ $# -gt 0 ] && printf '%s\n' "$@"
      printf '%%description\nAbout %s\n%%files\n' "$n"; } > "specs/$n.spec"
    rpmbuild -bb --quiet --define "_rpmdir $PWD/repo" --define "_topdir $PWD/build" "specs/$n.spec" >/dev/null 2>&1
}
mk base; mk appa "Requires: base"; mk appb "Requires: base" "Recommends: extra" "Provides: alias"
mk extra; mk libold; mk needsold "Requires: libold"; mk libnew "Conflicts: libold"; mk wantsnew "Requires: libnew"
mk kernel-default; mk bootapp "Requires: kernel-default"; mk plasma6-desktop
mk flat "Provides: application(org.example.Flat.desktop)" "Provides: metainfo(org.example.Flat.metainfo.xml)"
createrepo_c -q repo
first="$work/snapshots/41/snapshot"; mkdir -p "$first"
zypper --root "$first" ar "dir://$work/repo" prueba >/dev/null
zypper --root "$first" --no-gpg-checks -n in --allow-unsigned-rpm appa needsold bootapp plasma6-desktop >/dev/null 2>&1
echo 41,41 > ids
# Like a real snapshot: read-only, with nothing in /var
mv "$first/var/lib/zypp/AutoInstalled" auto; rm -rf "$first"/var/*
mount --bind "$first" "$first" && mount -o remount,ro,bind "$first" || exit 1

. "$here/tests/stubs.sh"
stubs "$work" "$first"
q() { "$bin/ozyp-query" "$@" 2>&1; }
h() { "$bin/ozyp-helper" "$@" 2>&1; }
id_of() { q simulate "$@" | jq -r .id; }

echo "# search"
out="$(q refresh)"; has "refresh without keys" "$out" '"keys":[]'
out="$(q search app)"
is "no error when all is well" "$(jq -c .error <<<"$out")" null; out="$(jq -c .found <<<"$out")"
is "search finds" "$(jq -r '[.[].name]|join(" ")' <<<"$out")" "appa appb bootapp"
is "installed is marked" "$(jq -r '.[]|select(.name=="appa").installed' <<<"$out")" true
is "summary and version" "$(jq -r '.[]|select(.name=="appb")|.summary+" "+.version+" "+.repo' <<<"$out")" "The appb package 1 prueba"
is "search without results" "$(q search zzzzz)" '{"found":[],"error":null}'
is "flathub ids" "$(q info flat | jq -r '.app_ids|join(" ")')" "org.example.Flat"
is "installed by the user" "$(q installed | jq -r '[.[]|select(.by_user).name]|join(" ")')" "appa bootapp needsold plasma6-desktop"

echo "# simulate"
before="$(rpm --dbpath "$first/root/.rpmdb" -qa | sort)"
out="$(q simulate --install appb --remove appa)"
is "install and remove" "$(jq -r '[.plan.changes[]|.kind+":"+.name]|join(" ")' <<<"$out")" "install:appb remove:appa"
is "simulating changes nothing" "$(rpm --dbpath "$first/root/.rpmdb" -qa | sort)" "$before"
out="$(q simulate --install wantsnew)"
is "conflict" "$(jq -c '[.result,(.problems[0].solutions|map(.supported))]' <<<"$out")" '["conflict",[true,true,false]]'
is "conflict solved from the cart" "$(q simulate --install wantsnew --remove libold needsold | jq -r .result)" plan
is "a name is not a capability" "$(q simulate --install alias | jq -c .)" '{"result":"not_found","names":["alias"]}'
is "already installed" "$(q simulate --install appa | jq -r .result)" nothing
is "kernel is blocked" "$(q simulate --remove bootapp kernel-default | jq -c .blocked)" '["kernel-default"]'
is "plasma asks" "$(q simulate --remove plasma6-desktop | jq -c .confirm)" '["plasma6-desktop"]'
q simulate --install --root / >/dev/null && ko "options are refused" || ok "options are refused"

echo "# apply"
: > calls
h apply --plan 0000000000000000 --install appb >/dev/null; is "another plan is refused" $? 42
h apply --plan "$(id_of --remove bootapp kernel-default)" --confirmed --remove bootapp kernel-default >/dev/null; is "kernel refused even if confirmed" $? 41
h apply --plan "$(id_of --remove plasma6-desktop)" --remove plasma6-desktop >/dev/null; is "plasma refused without confirming" $? 41
h apply --plan x --install wantsnew >/dev/null; is "conflict is refused" $? 45
echo $$ > run/tu.pid
h apply --plan "$(id_of --install appb)" --install appb >/dev/null; is "busy: background update" $? 40
is "busy in status" "$(q status | jq .busy)" true
: > run/tu.pid
plan="$(id_of --install appb)"
( flock 9; h apply --plan "$plan" --install appb 9>&- >/dev/null ) 9>/run/ocelado-update.lock; is "busy: another ocelado-update" $? 75
echo 99999999 > run/tu.pid; is "a stale lock is ignored" "$(q status | jq .busy)" false
is "nothing was run so far" "$(cat calls)" ""
out="$(h apply --plan "$(id_of --install appb --remove appa)" --install appb --remove appa)"; is "apply" $? 0
has "live log" "$out" "Installing: appb"
is "arguments that reach transactional-update" "$(cat calls)" "tu --non-interactive pkg install --no-recommends --name -- appb -appa"
is "pending" "$(q status | jq -c .)" '{"booted":41,"default":42,"pending":true,"busy":false}'

echo "# with changes waiting for a reboot"
is "installed compares both" "$(q installed | jq -r '[.[]|select(.state!="current")|.name+":"+.state]|join(" ")')" "appa:leaving appb:arriving"
is "search looks at the next one" "$(q search app | jq -r '[.found[]|select(.installed).name]|join(" ")')" "appb bootapp"
: > calls
h apply --plan "$(id_of --install extra)" --install extra >/dev/null; is "second apply" $? 0
has "builds on the pending one" "$(cat calls)" "tu --continue --non-interactive pkg install"
has "keeps the first changes" "$(rpm --dbpath "$work/snapshots/43/snapshot/root/.rpmdb" -qa | tr '\n' ' ')" "appb-1"
is "undo list, no timeline" "$(q snapshots | jq -c '[.[]|[.number,.origin,.installed,.removed]]')" '[[43,"packages",["extra"],[]],[42,"packages",["appb"],["appa"]],[41,"update",[],[]]]'
h rollback 900 >/dev/null; is "no rollback to timeline" $? 2
h rollback "41;id" >/dev/null; is "rollback wants a number" $? 2
h rollback 42 >/dev/null; is "rollback" "$(cat ids)" 41,42
h discard >/dev/null; is "discard" "$(cat ids)" 41,41
touch discard; h apply --plan "$(id_of --install extra)" --install extra >/dev/null; is "discarded snapshot is noticed" $? 44

echo "# unreadable repository"
umount "$first"; zypper --root "$first" rr prueba firmado >/dev/null 2>&1; zypper --root "$first" ar "dir://$work/gone" gone >/dev/null; rm -rf "$first"/var/*
out="$(q search app | jq -c '[.error.reason,(.error.detail|length>0),(.found|length)]')"; is "an unreadable repository is reported, and the installed packages shown" "$out" '["network",true,2]'
is "also when nothing matches" "$(q search zzzzz | jq -r .error.reason)" network
zypper --root "$first" rr gone >/dev/null; rm -rf "$first"/var/*
has "no repositories at all" "$(q search zzzzz | jq -r .error.detail)" "No repositories defined"
zypper --root "$first" ar "dir://$work/repo" prueba >/dev/null; mount --bind "$first" "$first"

echo "# keys"
unset OZYP_NOGPG
export GNUPGHOME="$work/gpg"; mkdir -m 700 "$GNUPGHOME"
gpg --batch --quiet --passphrase '' --quick-gen-key "Prueba <prueba@example.org>" rsa2048 sign never 2>/dev/null
fpr="$(gpg --with-colons --list-keys | awk -F: '/^fpr/{print $10; exit}')"
cp -r repo signed; gpg --batch --yes --armor --detach-sign signed/repodata/repomd.xml; gpg --armor --export > signed/repodata/repomd.xml.key
umount "$first"; zypper --root "$first" rr prueba >/dev/null
zypper --root "$first" ar "dir://$work/signed" firmado >/dev/null
rm -rf "$first"/var/*; mount --bind "$first" "$first" && mount -o remount,ro,bind "$first"
out="$(q refresh)"
is "unknown key is reported" "$(jq -r '.keys[0].fingerprint' <<<"$out")" "$fpr"
is "repository of the key" "$(jq -r '.keys[0].repo' <<<"$out")" firmado
[ "$fails" = 0 ] && echo "All passed" || { echo "$fails failed"; exit 1; }
