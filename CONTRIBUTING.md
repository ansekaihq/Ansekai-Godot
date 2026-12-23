# Contributing to Ansekai-Godot

Turkish: [CONTRIBUTING.tr.md](CONTRIBUTING.tr.md). Thank you for helping.

This repo is the Godot plugin (GDExtension) of Ansekai, built on the native SDK, with a demo project (Cube Party).

Sign the CLA of Ansekai in your first pull request, see [CLA.md](https://github.com/ansekaihq/Ansekai/blob/main/CLA.md).

## Setup

CMake, Ninja, a C++ compiler, Git and Python 3 (Xcode on a Mac, Visual Studio 2022 with C++ on Windows). godot-cpp and the native SDK come by themselves: from `../native` when this repo sits in `SDKs/godot` of Ansekai, from `ANSEKAI_NATIVE_DIR`, or from GitHub.

## Build

```sh
./build-macos.sh                                  # macOS
for target in template_debug template_release; do # Linux
  cmake -S . -B build/$target -G Ninja -DCMAKE_BUILD_TYPE=Release -DGODOTCPP_TARGET=$target
  cmake --build build/$target
done
```
The libraries land in `demo/addons/ansekai/bin`. Windows commands are in the README.

## Test

`godot --headless --path demo --script res://test/local.gd` checks the scripts of the plugin without a server and prints `ok` (run `--import` once before). `demo/test/e2e.gd` runs the plugin against a real server without a screen; the end to end tests of the main Ansekai repo run it when `ANSEKAI_E2E_GODOT` names a Godot binary. Open `demo/` in Godot to play Cube Party by hand with two windows. CI is `.github/workflows/build.yml` (builds every platform, a `v*` tag makes a release).

## Code style

C++17 against godot-cpp (see `CMakeLists.txt`), GDScript in the demo. The C++ keeps the names of the project (`PascalCase` types, `snake_case` functions, members with a trailing `_`) except where Godot needs its own (`_bind_methods`, `snake_case` method names exposed to GDScript). Comments are plain English sentences that say why.

## How to add a feature

Wrap the new native call as a method or signal in `src/`, register it in the extension, and use it in `demo/` if it deserves a showcase. Never put logic here that belongs in the native SDK.

## Commit messages

`type: what was done`, past tense, lower case, like the other Ansekai repos. Write the message in English. Commit your change in small steps, one idea in each commit.

## Pull request checklist

- [ ] It builds and the tests above pass (add a test for new behavior or a fix).
- [ ] The style rules above are followed, headers and files include only what they need.
- [ ] A line is added under `Unreleased` in the changelog.
- [ ] The guide page of the module you changed is updated (see below).
- [ ] No version number changed, no tag made.
- [ ] Security impact was thought through, see the [THREAT_MODEL.md](https://github.com/ansekaihq/Ansekai/blob/main/THREAT_MODEL.md) (in the Ansekai repo; when this repo sits in `SDKs/`, it is `../../THREAT_MODEL.md`).
- [ ] The commit messages follow the style above.

## Changelog

Every change adds one line under `## Unreleased` at the top of `CHANGELOG.md` (create that heading above the newest version if it is missing). Write it for a user: what changed and what they do about it, like `- Sync: a ball glued to the feet on the floor goes back to the server.` Start with the area (`Security:`, `Sync:`, `Docs:`...).

**Never bump a version or make a tag yourself.** Versions are raised by the maintainer, who merges the Unreleased lines into a new version section. Do not edit version numbers in `package.json`, `CMakeLists.txt` or similar files.

## The guide and how to update it

The reading guide of this repo is in `guide/`: an entry page ([guide/README.md](guide/README.md)), one folder per module under `guide/en/<module>/` with a Turkish twin under `guide/tr/<module>/`, and an `ARCHITECTURE.md` / `ARCHITECTURE.tr.md` next to the source of each module. When you change a module, change its guide page and its architecture file in the same pull request, in both languages if you can (say so in the pull request if you write only one). Keep the plain style: what it is, who uses it, where to look, what bites. Check that every relative link still points at a file.

## Security

The threat model is in [THREAT_MODEL.md](https://github.com/ansekaihq/Ansekai/blob/main/THREAT_MODEL.md) (in the Ansekai repo; when this repo sits in `SDKs/`, it is `../../THREAT_MODEL.md`). Report a security problem privately to the email in `SECURITY.md` of the Ansekai repo, not in a public issue.
