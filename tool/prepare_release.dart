import 'dart:io';

import 'package:pub_semver/pub_semver.dart';
import 'package:yaml/yaml.dart';

void main() {
  final env = Platform.environment;
  final root = Platform.script.resolve('../');
  try {
    final release = prepareRelease(
      pubspec: File.fromUri(root.resolve('pubspec.yaml')).readAsStringSync(),
      changelog: File.fromUri(root.resolve('CHANGELOG.md')).readAsStringSync(),
      event: env['GITHUB_EVENT_NAME'],
      ref: env['GITHUB_REF'],
    );

    if (env['GITHUB_OUTPUT'] case final String output) {
      File(output).writeAsStringSync(release.outputs, mode: FileMode.append);
    }
    if (env['GITHUB_STEP_SUMMARY'] case final String summary) {
      File(summary).writeAsStringSync(release.summary, mode: FileMode.append);
    } else {
      stdout.write(release.summary);
    }
  } on FormatException catch (error) {
    stderr.writeln(error.message);
    exitCode = 1;
  } on FileSystemException catch (error) {
    stderr.writeln(error);
    exitCode = 1;
  }
}

Release prepareRelease({
  required final String pubspec,
  required final String changelog,
  final String? event,
  final String? ref,
}) {
  final Object? manifest = loadYaml(pubspec);
  if (manifest is! YamlMap || manifest['version'] is! String) {
    throw const FormatException('Expected a version string in pubspec.yaml');
  }

  final version = Version.parse(manifest['version'] as String);
  if (event == 'push' && ref != 'refs/tags/v$version') {
    throw FormatException('Expected tag v$version for this pubspec.yaml');
  }

  final sections = changelog
      .replaceAll('\r\n', '\n')
      .split(RegExp(r'^##[ \t]+', multiLine: true))
      .skip(1);
  final entries = sections
      .map((final section) => section.split('\n'))
      .where((final lines) => lines.first.trim() == version.toString())
      .toList();
  if (entries.length != 1) {
    throw FormatException(
      'Expected exactly one "## $version" section in CHANGELOG.md',
    );
  }

  final notes = entries.single.skip(1).join('\n').trim();
  if (notes.isEmpty) {
    throw FormatException('Empty changelog entry for $version');
  }
  return Release(version, notes);
}

final class Release {
  const Release(this.version, this.notes);

  final Version version;
  final String notes;

  String get summary => '## Release notes for v$version\n\n$notes\n';

  String get outputs {
    // A delimiter must never occur on a line of its own in the notes.
    final lines = notes.split('\n').toSet();
    var index = 0;
    while (lines.contains('END_RELEASE_NOTES_$index')) {
      index++;
    }
    final delimiter = 'END_RELEASE_NOTES_$index';
    return 'prerelease=${version.isPreRelease}\n'
        'notes<<$delimiter\n$notes\n$delimiter\n';
  }
}
