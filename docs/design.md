# Design

## Why not Myrlyn

It has no support for transactional systems: it always works on `/` and
without root it only looks. Its engine and its interface (no controller)
would both have to be replaced.

## Decisions

| Question | Decision | Why |
|---|---|---|
| Install and remove at once | `pkg install --name -- a -b` | One snapshot. `~b` is silently ignored by zypper. Without `--name` zypper may install another package that provides that name |
| Which system is read | The default snapshot, `zypper --root /.snapshots/N/snapshot` | It is what the new snapshot is built on, and zypper refuses to work on `/` of a transactional system |
| Read-only snapshot | Own lock (`ZYPP_LOCKFILE_ROOT`) and own solver cache; downloads shared with the system | The solver cache holds the installed packages of *that* snapshot |
| zypper needs a writable /var in that root | A private tmpfs over `/var` of the snapshot, in a mount namespace only zypper is in | It creates `var/cache/zypp` even when told to use other folders, and a snapshot's `/var` is empty and read-only |
| Summary | `--dry-run --xmlout`, computed again by the root helper before applying | What is confirmed is what is done |
| Another operation running | The helper checks transactional-update's lock **before** calling ocelado-update | ocelado-update merges the system extensions back even when transactional-update refuses to start; in the middle of a background update that would spoil it |
| Repository keys | Full fingerprint shown; the key is downloaded again over https and imported only if it matches, with `ocelado-update run rpm --import` | Trusted keys live in the snapshot |
| Passwords | Reading: none. Changing: `auth_admin_keep` | |
| Flathub | Exact AppStream or desktop id the package provides | A similar name could be another app |

## Known limits

- Between checking the lock and transactional-update taking it there is a
  short moment in which a background update could start.
- "Not now" on an unknown key leaves the repository enabled: its packages do
  not show up, and `zypper dup` may refuse to run until the key is trusted or
  the repository removed.
- "Installed by you" depends on zypper's own record
  (`/var/lib/zypp/AutoInstalled`); on a system installed from an image it may
  list packages that came with it.

## To try on a real machine

- Everything that involves btrfs, snapper and the real transactional-update:
  apply, a second apply before rebooting, discard, rollback, the hidden
  hourly snapshots.
- Starting an operation while the background update runs, and the reverse.
- The password dialog with a controller, and the controller itself (Steam
  Deck and AOKZOE A1X), including the on-screen keyboard for the search.
- Trusting a key, losing the network half way, a full disk.
- Speed of the search and the dry run with the real repositories.
