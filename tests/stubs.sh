# Stand-ins for what the tests cannot have (btrfs, snapper, systemd-sysext
# and transactional-update) and the variables that point the helpers, built
# with the feature "testing", to them. Sourced by zypper.sh and demo.sh.
#   stubs WORK FIRST_ROOT      expects $update and WORK/ids
stubs() {
local work="$1" first="$2"
cat > bin/btrfs <<S
#!/bin/sh
echo "ID 1 gen 1 top level 1 path @/.snapshots/\$(cut -d, -f2 $work/ids)/snapshot"
S
cat > bin/findmnt <<S
#!/bin/sh
case "\$*" in *FSROOT*) echo "/@/.snapshots/\$(cut -d, -f1 $work/ids)/snapshot" ;; *) exit 1 ;; esac
S
printf '#!/bin/sh\necho "sysext $*" >> %s/calls\n' "$work" > bin/systemd-sysext
cat > bin/transactional-update <<S
#!/bin/bash
echo "tu \$*" >> $work/calls
IFS=, read -r booted default < $work/ids
base=\$booted
while [ \$# -gt 0 ]; do case "\$1" in
  --non-interactive) shift ;; --continue) base=\$default; shift ;;
  rollback) echo "\$booted,\$2" > $work/ids; exit 0 ;;
  pkg) shift 2; break ;; *) exit 9 ;; esac; done
new=\$((default + 1)); mkdir -p $work/snapshots/\$new
cp -a $work/snapshots/\$base/snapshot $work/snapshots/\$new/
root=$work/snapshots/\$new/snapshot
zypper --root \$root --no-gpg-checks --quiet refresh >/dev/null 2>&1
[ -n "\$OCELADO_PACKAGE_SLOW" ] && sleep "\$OCELADO_PACKAGE_SLOW"
zypper --root \$root --no-gpg-checks install -y --auto-agree-with-product-licenses --allow-unsigned-rpm "\$@" 2>&1 || { rm -rf $work/snapshots/\$new; exit 1; }
[ -e $work/discard ] && { echo "Discarding snapshot \$new."; exit 0; }
echo "New default snapshot is #\$new (/.snapshots/\$new/snapshot)."
echo "\$booted,\$new" > $work/ids
S
cat > bin/snapper <<S
#!/bin/bash
IFS=, read -r b d < $work/ids
echo '{"root":['; sep=
for n in \$(ls $work/snapshots); do
  echo "\$sep{\"number\":\$n,\"active\":\$([ \$n = \$b ] && echo true || echo false),\"default\":\$([ \$n = \$d ] && echo true || echo false),\"date\":\"2026-12-\$((n - 16)) 10:14:00\",\"description\":\"Snapshot Update of #1\",\"cleanup\":\"number\",\"userdata\":null}"; sep=,
done
echo ',{"number":900,"active":false,"default":false,"date":"d","description":"timeline","cleanup":"timeline","userdata":null}]}'
S
chmod +x bin/*
export OCELADO_PACKAGE_UPDATE="$update" OCELADO_PACKAGE_TU="$work/bin/transactional-update" OCELADO_PACKAGE_SNAPPER="$work/bin/snapper" \
    OCELADO_PACKAGE_SNAPSHOTS="$work/snapshots" OCELADO_PACKAGE_LOCK="$work/run/tu.pid" OCELADO_PACKAGE_RAW="$work/raw" OCELADO_PACKAGE_CACHE="$work/cache" \
    OCELADO_PACKAGE_STATE="$work/state" OCELADO_PACKAGE_RUN="$work/run" OCELADO_PACKAGE_IDS="$work/ids" OCELADO_PACKAGE_AUTO="$first/var/lib/zypp/AutoInstalled" \
    OCELADO_PACKAGE_PATH="$work/bin:/usr/sbin:/usr/bin:/sbin:/bin" OCELADO_PACKAGE_NOGPG=1
}
