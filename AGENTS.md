# MyVault macOS release workflow

- Keep exactly one installed copy at `/Applications/MyVault.app`. Never create a version-suffixed installation. If MyVault is running, wait for the user to finish editing and quit. Do not force quit it.
- Run `bash build.sh` before tests. Use `bash package.sh` for release archives and `bash install.sh` for a requested local install. Do not extract apps in the source tree, Release, Downloads or a separate worktree. Keep previous builds as ZIP archives only.
- For GUI experiments, use synthetic data, an isolated support directory, a distinct bundle identifier and a temporary directory beneath `build/.myvault.noindex/`. Quit the lab app, unregister only that lab bundle and remove the temporary files even on failure. Do not reset global Launch Services or Spotlight.
- Run `bash check-apps.sh` after packaging and installation. Keep README.md and README.zh-CN.md, diagrams and packaged documentation aligned.
