# nixnix host — placeholder

`hosts/nixnix/` is a scaffold for the second machine. Nothing here is final:
`hardware-configuration.nix` throws on purpose, so `nixnix` **cannot evaluate or
switch** until it is replaced. `ds --host nixnix build` fails the same way.

## Checklist

1. Replace `hardware-configuration.nix` with the real file from
   `nixnix:/etc/nixos/hardware-configuration.nix` (delete the `throw`).
2. Verify `system.stateVersion` and `time.timeZone` in `configuration.nix`.
3. Confirm the CPU vendor; add `boot.kernelModules = [ "kvm-amd" ]` if AMD.
4. Resolve `firebot`, `kwelix`, and `minimal` from `nix profile list` on
   nixnix; add their installable strings to `profile/hosts/nixnix.nix` (or drop
   them). Bare names there get the `nixpkgs/nixos-unstable` prefix; write a
   literal `nixpkgs#name` only when you mean the system 26.05 registry. That
   manifest also sets `prune = true`, so undeclared managed elements are
   removed on sync.
5. Ensure local checkouts exist for `punktfunk`, `kineticwe`,
   `kwepaperpicker`, `gyro4u`, and `umbriel-settings` (the flake inputs are
   absolute `path:`/`git+file://` URLs).
6. Check `~/.local/state/kineticwe` markers on nixnix and adjust the booleans in
   `modules/kineticwe.nix` if the install mode differs.
7. Flatpaks are installed manually; there is no declarative list at this nixpkgs
   pin.
8. Build/switch: from nixtop `ds --host nixnix build`; on nixnix `ds build`,
   `ds dry`, `ds switch`. Track the new files first (`git -C ~/donnix add -A`) —
   the system flake only sees git-tracked files.
9. `nix flake check` intentionally fails until the hardware placeholder is
   replaced.

`packages.txt` is a reference-only record of the dcli list, not synced.
