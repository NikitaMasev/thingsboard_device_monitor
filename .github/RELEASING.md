# Checks and releases

## Review a change

[CI](https://github.com/NikitaMasev/thingsboard_device_monitor/actions/workflows/ci.yml) runs for pushes to main, pull requests, manual runs and release checks. It tests the minimum supported Flutter version and the latest stable channel independently. Keep the minimum in sync with `environment.flutter` in the root `pubspec.yaml`. Formatting uses the stable SDK.

Each Flutter job reports library line coverage in its job summary. Download the corresponding `coverage-flutter-*` artifact within 14 days to inspect `lcov.info`. Example and JavaScript tests run separately and do not count toward library coverage. A missing or empty report fails the job. There is no minimum percentage.

## Rehearse a release

In [Publish to pub.dev](https://github.com/NikitaMasev/thingsboard_device_monitor/actions/workflows/publish.yml), select **Run workflow** on main. Manual runs use the Dart publishing workflow's `test-run` option to validate and inspect the archive. They never upload a package to pub.dev. Do not push a test version tag.

## Publish a version

1. Update the package version in the root `pubspec.yaml` and add a matching entry to `CHANGELOG.md`. Commit, push and check CI.
2. On the intended commit, create and push an annotated tag. Replace `X.Y.Z` with that exact version.

   ```sh
   git tag -a vX.Y.Z -m "Release X.Y.Z"
   git push origin vX.Y.Z
   ```

3. The tag starts the release workflow. The version check and all CI jobs must pass before publishing. Check the [package page](https://pub.dev/packages/thingsboard_device_monitor) before retrying a failed run. An uploaded version cannot be replaced.

The pub.dev package's automated publishing settings must trust `NikitaMasev/thingsboard_device_monitor` with tag pattern `v{{version}}`. GitHub provides short-lived OIDC credentials. Do not store a Google login or pub token in repository secrets. See [Dart's automated publishing guide](https://dart.dev/tools/pub/automated-publishing).
