# Checks and releases

## Review a change

[CI](https://github.com/NikitaMasev/thingsboard_device_monitor/actions/workflows/ci.yml) runs for pushes to main, pull requests, manual runs and release checks. It tests the minimum supported Flutter version and the latest stable channel independently. Keep the minimum in sync with `environment.flutter` in the root `pubspec.yaml`. Formatting uses the stable SDK.

Each Flutter job reports library line coverage in its job summary. Download the corresponding `coverage-flutter-*` artifact within 14 days to inspect `lcov.info`. Example and JavaScript tests run separately and do not count toward library coverage. A missing or empty report fails the job. There is no minimum percentage.

## Preview release notes locally

The release tool is a standalone Dart package. Run these commands from the repository root with Dart 3.12 or later.

```sh
cd tool
dart pub get
dart test
dart run prepare_release.dart
```

The script reads the repository's root `pubspec.yaml` and `CHANGELOG.md` and prints a preview. It does not publish anything. The release preparation job uses only Dart. CI runs the tool tests on both Dart versions bundled with the Flutter matrix, separately from library coverage.

## Rehearse a release

In [Publish to pub.dev](https://github.com/NikitaMasev/thingsboard_device_monitor/actions/workflows/publish.yml), select **Run workflow** on main. Manual runs use the Dart publishing workflow's `test-run` option to validate and inspect the archive. The run summary previews the GitHub Release notes. Manual runs neither upload to pub.dev nor create a GitHub Release. Do not push a test version tag.

## Publish a version

1. Update the package version in the root `pubspec.yaml` and add a single `## X.Y.Z` heading in `CHANGELOG.md` with the exact version, without a leading `v`. Write the release notes below it. The next level-two heading ends the entry. Missing, empty or duplicate entries stop the workflow before publication. Commit, push and check CI.
2. On the intended commit, create and push an annotated tag. Replace `X.Y.Z` with that exact version.

   ```sh
   git tag -a vX.Y.Z -m "Release X.Y.Z"
   git push origin vX.Y.Z
   ```

3. The tag starts the release workflow. The version check and all CI jobs must pass before publishing. Check the [package page](https://pub.dev/packages/thingsboard_device_monitor) before retrying a failed run. An uploaded version cannot be replaced.
4. After pub.dev succeeds, the workflow creates a [GitHub Release](https://github.com/NikitaMasev/thingsboard_device_monitor/releases) for the existing tag using the previewed notes. Pre-release versions are marked as such. If only this step fails, choose **Re-run failed jobs** to avoid uploading the package again. Existing releases are left unchanged.

The pub.dev package's automated publishing settings must trust `NikitaMasev/thingsboard_device_monitor` with tag pattern `v{{version}}`. GitHub provides short-lived OIDC credentials. Do not store a Google login or pub token in repository secrets. See [Dart's automated publishing guide](https://dart.dev/tools/pub/automated-publishing).
