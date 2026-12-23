# Security Policy

## Supported versions

Only the latest release receives security fixes.

## Reporting a vulnerability

Please do not open a public issue for a security problem.

Use GitHub's private vulnerability reporting on this repository
(Security tab → "Report a vulnerability"). Include:

- The HeatGuard version (from the menu or `Info.plist`).
- macOS version and chip (Apple Silicon or Intel).
- Steps to reproduce, and what you expected to happen.

Reports are acknowledged as soon as practical. Fixes are released as a new
version, and the advisory credits you unless you ask otherwise.

## Scope and known risks

HeatGuard can run `pmset -a disablesleep` through an optional sudoers rule
(`/etc/sudoers.d/heat-guard-off`). The rule allows only the exact commands
`pmset -a disablesleep 1` and `pmset -a disablesleep 0` without a password.
Any program running as your user can use that rule, so review it before you
install it. Remove it at any time with `sudo bash scripts/uninstall.sh`.

The app is ad-hoc signed and not notarized, so macOS warns on first launch.
Build it yourself from source if you want to verify what runs.
