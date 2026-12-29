import 'package:flutter_test/flutter_test.dart';

import '../prepare_release.dart';

void main() {
  const pubspec = 'name: example\nversion: "0.2.0" # next release';
  const changelog = '## 0.2.0\n\n- Fixed a bug.\n';

  test('matches the exact tag and previews the selected version', () {
    final release = prepareRelease(
      pubspec: pubspec,
      changelog: changelog,
      event: 'push',
      ref: 'refs/tags/v0.2.0',
    );

    expect(release.summary, '## Release notes for v0.2.0\n\n- Fixed a bug.\n');
    expect(release.outputs, startsWith('prerelease=false\n'));
  });

  for (final ref in [
    null,
    'refs/heads/main',
    'refs/tags/0.2.0',
    'refs/tags/v0.2.1',
    'refs/tags/v0.2.0-beta.1',
  ]) {
    test('rejects a push with ref $ref', () {
      expect(
        () => prepareRelease(
          pubspec: pubspec,
          changelog: changelog,
          event: 'push',
          ref: ref,
        ),
        throwsFormatException,
      );
    });
  }

  test('manual runs preview the package version from a branch', () {
    final release = prepareRelease(
      pubspec: pubspec,
      changelog: changelog,
      event: 'workflow_dispatch',
      ref: 'refs/heads/main',
    );

    expect(release.notes, '- Fixed a bug.');
  });

  for (final (version, prerelease) in [
    ('0.2.0-rc.1+build.9', true),
    ('0.2.0+build-9', false),
  ]) {
    test('determines prerelease status for $version', () {
      final release = prepareRelease(
        pubspec: 'version: $version',
        changelog: '## $version\n- Update',
        event: 'push',
        ref: 'refs/tags/v$version',
      );

      expect(release.outputs, startsWith('prerelease=$prerelease\n'));
    });
  }

  test('keeps multiline Markdown and only the exact section on Windows', () {
    const notes =
        '### Added\n\n- **New** feature\n  with `\$HOME`\n\n'
        '### Fixed\n\n- [Issue](https://example.com)';
    const text =
        '# Changelog\n\n## 0.2.01\nOther\n\n'
        '## 0.2.0\n\n$notes\n\n## 0.1.0\nOlder';
    final release = prepareRelease(
      pubspec: pubspec,
      changelog: text.replaceAll('\n', '\r\n'),
    );

    expect(release.notes, notes);
  });

  test('GitHub output keeps delimiter-like lines inside the notes', () {
    const notes =
        'END_RELEASE_NOTES_0\nEND_RELEASE_NOTES_1\n'
        'prerelease=true';
    final release = prepareRelease(
      pubspec: pubspec,
      changelog: '## 0.2.0\n$notes',
    );
    final lines = release.outputs.trimRight().split('\n');
    expect(lines[1], startsWith('notes<<'));
    final delimiter = lines[1].substring('notes<<'.length);
    expect(lines.last, delimiter);
    expect(notes.split('\n'), isNot(contains(delimiter)));
    expect(lines.sublist(2, lines.length - 1).join('\n'), notes);
  });

  for (final invalid in [
    'name: example',
    'version: 42',
    'version: invalid',
    'version: [',
  ]) {
    test('rejects invalid pubspec "$invalid"', () {
      expect(
        () => prepareRelease(pubspec: invalid, changelog: changelog),
        throwsFormatException,
      );
    });
  }

  for (final (problem, text) in [
    ('missing', '## 0.2.0-beta\nOther'),
    ('empty', '## 0.2.0\n  \n## 0.1.0\nOlder'),
    ('duplicate', '$changelog\n$changelog'),
  ]) {
    test('rejects changelog entry ($problem)', () {
      expect(
        () => prepareRelease(pubspec: pubspec, changelog: text),
        throwsFormatException,
      );
    });
  }
}
