const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const read = file => fs.readFileSync(path.join(__dirname, '..', file), 'utf8').replace(/\r\n/g, '\n');
const bundle = JSON.parse(read('widget.json'));
const { configuration } = JSON.parse(read('dashboard.json'));
const { descriptor, fqn } = bundle.widgetTypes[0];

function widget(data = []) {
  // Run the same script that ThingsBoard loads, without a DOM or a live server.
  const init = new Function('self', descriptor.controllerScript +
    '\nreturn {rows, backend, response, pageSlice, period, bins, annotate, writes, validUrl, escapeText};');
  return init({ctx: {data}});
}

test('the exported bundle matches its sources and both states use its type', () => {
  assert.equal(descriptor.controllerScript, read('src/controller.js'));
  assert.equal(descriptor.templateCss, read('src/style.css'));
  assert.deepEqual(descriptor.resources, []);
  const { states, widgets, entityAliases } = configuration;
  for (const [state, view] of [['default', 'fleet'], ['device', 'device']]) {
    const [id] = Object.keys(states[state].layouts.main.widgets);
    const item = widgets[id];
    assert.equal(item.typeFullFqn, 'tenant.' + fqn);
    assert.equal(item.config.settings.view, view);
    const [source] = item.config.datasources;
    const {filter} = entityAliases[source.entityAliasId];
    if (view === 'fleet') assert.deepEqual(filter.deviceTypes, ['Mobile Monitor']);
    else assert.equal(filter.type, 'stateEntity');
    const names = source.dataKeys.filter(k => k.type === 'timeseries').map(k => k.name);
    assert.equal(new Set(names).size, 13);
    assert.ok(names.includes('heartbeat'));
  }
});

test('one row per installation uses the heartbeat timestamp, never a newer attribute', () => {
  const datasource = {entityId: {id: 'device'}, entityName: 'Sample'};
  const now = Date.now();
  const data = [
    {datasource, dataKey: {name: 'model'}, data: [[now, 'Phone']]},
    {datasource, dataKey: {name: 'heartbeat'}, data: [[now-500000, 1], [now-400000, 2]]}
  ];
  const rows = widget(data).rows();
  assert.equal(rows.length, 1);
  assert.equal(rows[0].model, 'Phone');
  assert.equal(rows[0].last, now-400000);
  assert.equal(rows[0].online, false);
});

test('pagination clamps empty and out-of-range pages and never loses a row', () => {
  const {pageSlice} = widget();
  const fleet = Array.from({length: 1000}, (_, i) => i);
  assert.deepEqual(pageSlice([], 5), {pages: 1, index: 1, items: []});
  assert.equal(pageSlice(fleet, 0).index, 1);
  assert.equal(pageSlice(fleet, 51).index, 50);
  assert.equal(pageSlice(fleet.slice(0, 27), 2).items.length, 7);
  const pages = Array.from({length: 50}, (_, i) => pageSlice(fleet, i+1).items);
  assert.ok(pages.every(items => items.length === 20));
  assert.deepEqual(pages.flat(), fleet);
});

test('offline starts at the configured threshold and suppresses stale issues', () => {
  const {annotate} = widget();
  const event = {last: 123, internetStatus: 'TLS_ERROR'};
  assert.equal(annotate({...event}, 300122).issue, true);
  assert.equal(annotate({...event}, 300123).online, false);
  assert.equal(annotate({...event}, 300123).issue, false);
  assert.equal(annotate({...event, inactivityTimeout: 360000}, 300123).online, true);
  assert.equal(annotate({last: 0}, 123).online, false);
});

test('HTTP errors still demonstrate backend reachability and retain their status code', () => {
  const {backend, response, annotate} = widget();
  assert.equal(response(backend('HTTP_ERROR', 403), 403, 88), 'HTTP 403 · 88 ms');
  assert.equal(backend('REDIRECT', '302'), 'OK');
  assert.equal(backend('TLS_ERROR', -1), 'TLS_ERROR');
  assert.equal(annotate({last: 1, internetStatus: 'HTTP_ERROR', internetHttpStatus: 403}, 2).issue, true);
});

test('only completed intervals count, including multiple heartbeats in one slot', () => {
  const {bins, period} = widget();
  const day = 86400000;
  const slots = bins([60000, 61000, day+1], day+30000, 60000);
  assert.equal(slots.length, 1440);
  assert.deepEqual(slots[0], {start: 0, count: 0, known: false});
  assert.deepEqual(slots[1], {start: 60000, count: 2, known: true});
  assert.deepEqual(slots[2], {start: 120000, count: 0, known: true});
  assert.equal(slots.at(-1).count, 0);
  assert.equal(bins([1], day*2, 5000).length, 17280);
  assert.equal(bins([1], day*2, 120000)[0].known, true);
  assert.equal(bins([], day, 86400000).length, 1);
  assert.equal(period('120'), 120);
  for (const value of [undefined, 0, 4, 5.1, 86401]) assert.equal(period(value), 60);
});

test('only requested fields are written and only the server timeout uses milliseconds', () => {
  const {writes} = widget();
  assert.deepEqual(writes({}), []);
  assert.deepEqual(writes({heartbeatIntervalSec: 60, internetUrls: [], inactivityTimeout: 300}), [
    ['SHARED_SCOPE', {heartbeatIntervalSec: 60, internetUrls: []}],
    ['SERVER_SCOPE', {inactivityTimeout: 300000}]
  ]);
});

test('the settings form rejects credentials, queries and literal addresses', () => {
  const {validUrl, escapeText} = widget();
  assert.equal(validUrl('https://example.org/status'), true);
  for (const value of ['http://example.org', 'https://127.0.0.1', 'https://a.local',
    'https://host.example:8080', 'https://user@example.org', 'https://example.org/?q=1',
    'https://example.org/#id', 'https://[::1]/']) {
    assert.equal(validUrl(value), false);
  }
  assert.equal(escapeText('<a "x">&'), '&lt;a &quot;x&quot;&gt;&amp;');
});
