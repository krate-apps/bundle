<!-- KRATE-README-HEADER:START -->
<p align="center">
  <a href="https://github.com/runkrate">
    <img src="https://raw.githubusercontent.com/runkrate/.github/main/assets/logo/logo.png" alt="KRATE" width="128" />
  </a>
</p>

<p align="center">
  <a href="https://github.com/runkrate/krate/stargazers"><img src="https://img.shields.io/github/stars/runkrate/krate?style=flat-square&logo=github" alt="GitHub stars" /></a>
  <a href="https://github.com/runkrate/krate/releases"><img src="https://img.shields.io/github/v/release/runkrate/krate?style=flat-square&label=version" alt="Current version" /></a>
  <a href="https://github.com/runkrate/krate/blob/main/LICENSE"><img src="https://img.shields.io/github/license/runkrate/krate?style=flat-square" alt="License" /></a>
</p>

<p align="center">
  <a href="https://runkrate.com"><img src="https://img.shields.io/badge/Website-runkrate.com-0A66C2?style=flat-square" alt="Website" /></a>
  <a href="https://runkrate.com/docs"><img src="https://img.shields.io/badge/Docs-runkrate.com%2Fdocs-111827?style=flat-square" alt="Docs" /></a>
  <a href="https://github.com/runkrate/hub/issues"><img src="https://img.shields.io/github/issues-search/runkrate/hub?query=is%3Aopen&style=flat-square&label=issues%2FPRs" alt="Open issues and pull requests" /></a>
</p>
<!-- KRATE-README-HEADER:END -->

# Apps bundle

Shared **published distribution mirror** of KRATE applications. The `krate` package, `zen`, and HarmonyUI consume this tree. It is **not** an installer and is updated only by automation. Do not push here by hand.

## This repository

Apps sit at the repository root (`<app_id>/`). There is no `core/` or `community/` folder on this mirror. The packaging pipeline splits the clone:

- community app ids → `share/applications/community/`
- remaining ids → `share/applications/core/`

`CATALOG.json` `type` is `core`, `community`, or `custom`. Custom apps are **not** published here; they live on the host under `share/applications/custom/`.

| Source | Lane | Handlers on this mirror |
| --- | --- | --- |
| [`krate-apps/sources`](https://github.com/krate-apps/sources) | **Core** | Plaintext, or `KRATEH3` when listed in `encrypted-apps.txt` |
| [`krate-apps/community`](https://github.com/krate-apps/community) | **Community** | Always plaintext |

A push to branch `X` on either source publishes that lane’s apps to branch `X` here. Each publisher only adds, updates, or removes the apps it owns.

Vendor `.deb` files used at install time come from [`krate-apps/snapshots`](https://github.com/krate-apps/snapshots) (`BINARIES_CATALOG.json`), not from this repository.

## Core vs community

| | Core (`sources` → here) | Community (`community` → here) |
| --- | --- | --- |
| Support | Supported and maintained by KRATE | Contributed; cadence varies |
| Expectation | Preferred defaults for production hosts | Optional extras |
| Handlers | May be encrypted (`KRATEH3`) | Plaintext |

To change a Core app, open a pull request on `sources`. To change a community app, open a pull request on `community`.

## Install KRATE

Do **not** clone this repository to install KRATE. Follow the [`runkrate/krate` README](https://github.com/runkrate/krate#installation).

On a host, install apps with `zen software add <username> <app_id>` or from HarmonyUI.

[Documentation](https://runkrate.com/docs) · [Releases](https://github.com/runkrate/krate/releases)

## Useful links

- [Documentation](https://runkrate.com/docs)
- [Report a bug or suggest a feature](https://github.com/runkrate/hub/issues)
- [Contributing guide](https://github.com/runkrate/docs/blob/main/CONTRIBUTING.md)
