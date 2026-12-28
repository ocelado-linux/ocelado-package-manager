//! Which packages the system cannot do without.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Level {
    #[default]
    None,
    /// Ocelado loses something important: asks for confirmation.
    Confirm,
    /// The system would not boot or could not be updated: never removed.
    Blocked,
}

/// Needed to boot, to log in as administrator or to update and go back.
const BLOCKED: &[&str] = &[
    // kernel, initrd and boot loader
    "kernel-default", "kernel-default-base", "dracut", "suse-module-tools", "kmod", "shim", "efibootmgr", "mokutil",
    "sdbootutil", "systemd-boot", "uefi_mbr", "cryptsetup", "device-mapper", "lvm2", "btrfsprogs", "e2fsprogs", "dosfstools",
    // base system
    "filesystem", "glibc", "bash", "bash-sh", "coreutils", "coreutils-systemd", "util-linux", "util-linux-systemd", "systemd", "udev",
    "dbus-1", "dbus-broker", "aaa_base", "pam", "pam-config", "shadow", "login_defs", "permissions", "sed", "grep", "gawk",
    "findutils", "tar", "gzip", "zstd", "xz", "which", "openssl",
    "polkit", "pkexec", "sudo", "selinux-policy", "selinux-policy-targeted", "policycoreutils",
    // packages, snapshots and updates
    "transactional-update", "transactional-update-zypp-config", "tukit", "snapper", "snapper-zypp-plugin", "rpm", "rpm-config-SUSE",
    "zypper", "libzypp", "curl", "gpg2", "ca-certificates", "ca-certificates-mozilla", "openSUSE-build-key", "microos-tools",
    "health-checker", "NetworkManager", "ocelado-release",
    // the pattern that keeps all of this installed
    "patterns-ogc-handheld-base-core",
];

const BLOCKED_PREFIXES: &[&str] = &["grub2", "libtukit", "libsnapper", "libsolv", "openSUSE-release", "openSUSE-repos", "Tumbleweed-release"];

const CONFIRM: &[&str] = &[
    "sddm", "sddm-qt6", "steam", "flatpak", "Mesa", "Mesa-dri", "libvulkan_radeon", "libvulkan_intel", "xwayland",
    "polkit-kde-agent-6", "polkit-default-privs", "xdg-desktop-portal", "xdg-desktop-portal-kde6", "dolphin", "konsole", "pipewire", "pipewire-alsa", "pipewire-pulseaudio",
    "wireplumber", "bluez",
    "power-profiles-daemon", "wpa_supplicant", "iwd", "deckifier",
];

const CONFIRM_PREFIXES: &[&str] = &["ocelado-", "patterns-", "plasma6-", "kwin6", "kernel-firmware", "deckifier-", "gamescope", "jupiter-"];

/// Ocelado Package can be removed like any other app.
const FREE: &[&str] = &["ocelado-package"];

pub fn level(name: &str) -> Level {
    let starts = |list: &[&str]| list.iter().any(|p| name.starts_with(p));
    // Translations, sources and headers of these are never essential
    let accessory = ["-lang", "-devel", "-doc", "-debuginfo", "-debugsource"].iter().any(|s| name.ends_with(s));
    if FREE.contains(&name) || accessory {
        Level::None
    } else if BLOCKED.contains(&name) || starts(BLOCKED_PREFIXES) {
        Level::Blocked
    } else if CONFIRM.contains(&name) || starts(CONFIRM_PREFIXES) {
        Level::Confirm
    } else {
        Level::None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn levels() {
        for n in ["kernel-default", "transactional-update", "ocelado-release", "grub2-x86_64-efi", "grub2", "shim", "systemd", "zypper", "libtukit6", "patterns-ogc-handheld-base-core"] {
            assert_eq!(level(n), Level::Blocked, "{n}");
        }
        for n in ["plasma6-desktop", "patterns-ogc-handheld-desktop", "ocelado-hello", "kwin6", "kernel-firmware-amdgpu", "sddm-qt6"] {
            assert_eq!(level(n), Level::Confirm, "{n}");
        }
        for n in ["kdenlive", "ocelado-package", "systemd-lang", "kernel-default-devel", "kwin6-lang", "vlc", "steamtinkerlaunch", "pipewire-libjack", "kernel-macros"] {
            assert_eq!(level(n), Level::None, "{n}");
        }
    }
}
