# Releasing and getting into Vitreus

This add-on lives in its own repository (`XimoCP/pleamar-themes`). Vitreus
does **not** track this repository's `main` branch. It bundles a pinned
release: `addons/bundled.toml` in `natepayn3/Vitreus` names the tag and the
full commit it copies into `addons/pleamar-themes/` with
`bin/vitreus-sync-addons sync`.

So pushing to `main` changes nothing for Vitreus users. Only a release
moves the pin.

## The flow

1. **Work on `main`.** Develop and fix here. Nothing reaches users yet.
2. **Run the tests** (the same ones CI runs):

   ```sh
   lua5.4 tests/test_engine.lua
   lua5.4 tests/test_addon.lua
   lua5.4 tests/test_addon_takeover.lua
   python3 tests/test_watch.py
   python3 tests/test_nimbra_merge.py
   python3 tests/test_prompt.py
   lua5.4 tools/build_templates.lua
   git diff --exit-code templates.luau   # generated file must be up to date
   ```

3. **Cut a release.** Bump `version` in `addon.toml` (minor for new apps or
   behaviour, patch for fixes only), commit as `chore: release vX.Y.Z`,
   then tag and publish:

   ```sh
   git tag vX.Y.Z
   git push --tags
   gh release create vX.Y.Z --title "Pleamar Themes X.Y.Z" --notes "..."
   ```

   The tag must point at the commit with the bumped `addon.toml`; the bump
   job in Vitreus reads the newest release tag, not `main`.
4. **Wait for the weekly bump.** Vitreus's
   `.github/workflows/addons-bump.yml` runs every Monday at 06:00 UTC. It
   moves the pin to the newest release tag and opens a PR titled
   "Bump bundled add-ons". It never merges on its own.
5. **The maintainer merges that PR.** Only then is the new version in
   Vitreus `main`, and users get it when they update Vitreus.

## Rules learned the hard way

- Never expect `main` to be picked up: if there is no release tag, the
  weekly bump finds nothing and opens no PR.
- `version` in `addon.toml` and the tag must match. The bundled copy is
  fetched by full commit SHA, so a moved tag does not retroactively
  change what was pinned.
- A release that is not worth a minor bump can still be a patch; what
  matters is that it is a release, not the size of the change.
- If the weekly bump PR is missing after a release, check that the tag
  exists on the remote and that `gh release` published it. Asking the
  maintainer to run `addons-bump.yml` manually (`workflow_dispatch`) is
  legitimate.
