import { randomUUID } from 'node:crypto';
import { appendFileSync, readFileSync } from 'node:fs';

const version = process.argv[2];
const changelog = readFileSync('CHANGELOG.md', 'utf8').replaceAll('\r\n', '\n');
const sections = changelog.split(/^##[ \t]+/m).slice(1);
const entries = sections.filter(section => section.split('\n', 1)[0].trim() === version);

if (entries.length !== 1) {
  throw new Error(`Expected exactly one "## ${version}" section in CHANGELOG.md`);
}

const notes = entries[0].split('\n').slice(1).join('\n').trim();
if (!notes) {
  throw new Error(`Empty changelog entry for ${version}`);
}

// Keep Markdown intact across jobs, including blank lines and shell characters.
const delimiter = randomUUID();
appendFileSync(process.env.GITHUB_OUTPUT, `notes<<${delimiter}\n${notes}\n${delimiter}\n`);
appendFileSync(process.env.GITHUB_STEP_SUMMARY, `## Release notes for v${version}\n\n${notes}\n`);
