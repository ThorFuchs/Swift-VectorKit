# Releasing

Swift-VectorKit has two release artifacts: the Swift package (a version tag,
such as `0.1.0`) and the prebuilt Rust bridge (a release named `bridge-v…`,
whose asset `Package.swift` references by URL and checksum).

## Bridge

1. Update the Rust code or dependencies, then run
   `Scripts/license-inventory.py --write` and review `THIRD-PARTY.md`.
   For a krilla update, replace `Licenses/Source/krilla` and
   `Licenses/Upstream/krilla` with the new version's archive and notices.
2. Merge the change to `main` and wait for CI to pass there.
3. On a Mac with Xcode and the GitHub CLI, on an up-to-date `main`, run

       Scripts/publish-bridge-release.sh bridge-vX.Y.Z

   It creates the release at `main`, runs the **Release bridge** workflow,
   which builds every Apple target, tests the asset and uploads it, checks the
   uploaded asset's checksum, points `Package.swift` at it with
   `Scripts/set-bridge-release.py`, verifies that a clean checkout without
   `Artifacts/` downloads the asset and builds, and opens a pull request.
4. Merge that pull request.

To do the same by hand: create the release `bridge-vX.Y.Z` at `main`, run the
**Release bridge** workflow with `release: bridge-vX.Y.Z`, then run
`Scripts/set-bridge-release.py bridge-vX.Y.Z <checksum>` with the checksum from
the workflow summary, and verify `swift build` in a clean checkout.

## Package

1. Make sure CI passes on `main`, and the README requirements match the evidence.
2. Set the version and date in `CHANGELOG.md` and `CITATION.cff`.
3. Create an annotated version tag and a GitHub release with the changelog
   entry. The Swift Package Index rebuilds the documentation for the new tag.
