// Run from any directory with Node.js. The artifacts contain no server URLs.
import { readFileSync, writeFileSync } from 'node:fs';

const read = file => readFileSync(new URL(file, import.meta.url), 'utf8').replace(/\r\n/g, '\n');
const save = (file, value) =>
  writeFileSync(new URL(file, import.meta.url), JSON.stringify(value, null, 2) + '\n');

const profile = 'Mobile Monitor';
const fqn = 'mobile_monitor_fleet_v1';
const title = 'Device Monitor';
const defaults = {
  showTitle: false, title, padding: '0px', margin: '0px', borderRadius: '0px',
  backgroundColor: '#f4f7fb', color: '#182b42', dropShadow: false,
  enableFullscreen: false, enableDataExport: false, showLegend: false,
  useDashboardTimewindow: true, settings: {view: 'fleet'}, actions: {}
};
const descriptor = {
  type: 'latest', sizeX: 24, sizeY: 16,
  templateHtml: '<div class="dm-root"></div>',
  templateCss: read('src/style.css'),
  controllerScript: read('src/controller.js'),
  resources: [], defaultConfig: JSON.stringify(defaults)
};
save('widget.json', {
  widgetsBundle: {title, alias: 'mobile_monitor_fleet', description: 'Android foreground monitoring'},
  widgetTypes: [{
    fqn, name: title, description: 'Fleet and installation history',
    deprecated: false, scada: false, descriptor, tags: ['android', 'monitoring'], resources: []
  }]
});

const keys = {
  attribute: ['model', 'androidVersion', 'androidSdk', 'appVersion', 'appBuild',
    'inactivityTimeout', 'heartbeatIntervalSec', 'apiCheckIntervalSec',
    'internetCheckIntervalSec', 'internetUrls'],
  timeseries: ['heartbeat', 'networkType', 'vpn', 'batteryPercent',
    'apiLatencyMs', 'apiStatus', 'apiHttpStatus', 'apiCheckedAt',
    'internetStatus', 'internetHttpStatus', 'internetLatencyMs',
    'internetCheckedAt', 'internetResults']
};
const settings = {
  stateControllerId: 'entity', hideToolbar: true, showTitle: false,
  showDashboardTimewindow: false, showDashboardLogo: false,
  showFilters: false, showDashboardsSelect: false, showEntitiesSelect: false
};
const configuration = {
  widgets: {}, states: {}, entityAliases: {}, filters: {}, settings,
  timewindow: {
    selectedTab: 0, realtime: {interval: 1000, timewindowMs: 60000},
    aggregation: {type: 'AVG', limit: 25000},
    history: {historyType: 0, interval: 1000, timewindowMs: 60000}
  }
};
// Stable local layout identifiers. No tenant, customer, profile or device IDs.
for (const [view, slot] of [['fleet', 1], ['device', 2]]) {
  const fleet = view === 'fleet';
  const id = '7c2dcb2c-aa45-42f3-9443-50300f3c771' + slot;
  const entityAliasId = '0b2548f0-9ef7-4819-9861-d1ed56f6c99' + slot;
  const dataKeys = Object.entries(keys)
    .flatMap(([type, names]) => names.map(name => ({type, name, label: name})))
    .map((key, index) => ({...key, settings: {}, color: '#007f70', _hash: (index + 1) / 32}));
  configuration.entityAliases[entityAliasId] = {
    id: entityAliasId, alias: fleet ? 'App installations' : 'Selected installation',
    filter: fleet
      ? {type: 'deviceType', resolveMultiple: true, deviceTypes: [profile], deviceNameFilter: ''}
      : {type: 'stateEntity', resolveMultiple: false, stateEntityParamName: null, defaultStateEntity: null}
  };
  const grid = {sizeX: 24, sizeY: 16, row: 0, col: 0, mobileOrder: 1, mobileHeight: 16, resizable: true};
  configuration.widgets[id] = {
    id, typeFullFqn: 'tenant.' + fqn, type: 'latest', ...grid,
    config: {...defaults, settings: {view}, datasources: [{type: 'entity', name: null, entityAliasId, dataKeys}]}
  };
  configuration.states[fleet ? 'default' : 'device'] = {
    name: fleet ? title : '${entityName}', root: fleet,
    layouts: {main: {widgets: {[id]: grid}, gridSettings: {
      columns: 24, margin: 0, outerMargin: false, layoutType: 'default',
      backgroundColor: '#f4f7fb', autoFillHeight: true, mobileAutoFillHeight: true,
      mobileRowHeight: 64, backgroundSizeMode: '100%'
    }}}
  };
}
save('dashboard.json', {title, configuration});
