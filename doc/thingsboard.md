# ThingsBoard setup for Device Monitor

[Русский](thingsboard.ru.md) · [Package README](../README.md) · [Android example](../example/README.md)

This guide takes you from an empty tenant to the first live heartbeat. The dashboard was tested on ThingsBoard Community Edition 4.3.1.9. The screenshots use demo data. Importing the two JSON files creates the UI only. It does not create devices, accounts or credentials.

## 1. Prepare a profile

1. Sign in as a tenant administrator. Open **Profiles → Device profiles → + → Create new device profile** and create a profile named `Mobile Monitor`. Leave the default transport and the default rule chain for the first test.
2. In **Device provisioning**, select **Allow creating new devices**. Generate or enter a unique provisioning key and secret. Save the profile. Use a separate profile for each environment.
3. Copy the key and secret to the private build configuration in step 3. Everyone with the pair can request enrollment under this profile. Use a test tenant while evaluating the example. Keep tenant credentials out of the app.

The monitor selects a random installation name and requests a random access token. It persists both before calling `POST /api/v1/provision`, then reuses them after a restart. Clearing app storage may create a second installation. The name prefix does not control dashboard membership.

## 2. Import both files

Use the files from the same revision. Review the [widget source](../thingsboard/src/controller.js) first. It runs in the current user's browser and uses their ThingsBoard permissions. No extra widget server or external JavaScript library is required.

1. Open **Resources → Widgets library** (the **Widgets bundles** page). Choose **+ → Import widgets bundle** and load [widget.json](../thingsboard/widget.json). The bundle and its widget are both called **Device Monitor**.
2. Open **Dashboards → + → Import dashboard**. Load [dashboard.json](../thingsboard/dashboard.json), confirm and open **Device Monitor**.
3. If you named the profile differently, edit the dashboard and open **Entity aliases**. Change the device type in **App installations** to your profile and save the alias and dashboard. Select only the types you want to monitor together. Leave **Selected installation** set to the entity from the dashboard state. It opens the row you selected.

The bundle is tenant-scoped. Import it before the dashboard and into the same tenant. The files include local layout identifiers. There are no IDs to copy from another instance. If you already have a widget with the same identifier, back it up before replacing it.

## 3. Send a heartbeat

Use the full repository checkout for the Android project. In `example/`, copy [config.example.json](../example/config.example.json) to `config.local.json`. Set `TB_SERVER` to an HTTPS origin such as `https://thingsboard.example.org`, without `/api`. Set `TB_PROVISION_KEY` and `TB_PROVISION_SECRET`. Replace or remove the two optional probe URLs. Keep this file local.

```sh
flutter pub get
flutter run --dart-define-from-file=config.local.json
```

Tap **Start monitoring** and keep the app visible. Look for **Heartbeat delivered** in the [event log](images/android.png). In **Entities → Devices**, find the new `APP-…` installation. Check **Attributes → Client attributes** for the model and version and **Latest telemetry** for `heartbeat`. Refresh the dashboard if it was open before enrollment.

If using a separate device API origin, allow the provisioning POST plus the device's GET and POST to `/api/v1/{token}/attributes` and POST to `/api/v1/{token}/telemetry`. The dashboard uses the normal signed-in ThingsBoard UI and its REST and WebSocket connections. Keep device tokens out of proxy logs.

## 4. Read the dashboard

![Filtered fleet showing online, offline and failed checks](images/fleet.png)

The counters cover the whole resolved fleet. Select a counter to filter by status, type a device name, model or app version, or pick a network. The list shows up to 20 installations per page. Pagination limits rendered rows. The latest-value subscription still covers the alias. Split large fleets by profile if needed. **RU** switches the widget language in this browser.

- **Online** means the last `heartbeat` is newer than the offline threshold. The fallback is 300 seconds. The browser recalculates the age approximately every 15 seconds. At the threshold the row becomes offline. The dashboard uses the heartbeat timestamp, independently of the platform's activity flag.
- **Offline** can mean the app was paused, stopped, disconnected or unable to send. Tap **Stop monitoring** and wait for the threshold to test this. Starting again normally reuses the same row.
- **Failed checks** counts online installations with a failed backend or external check. A missing target is disabled. A received HTTP 403 or 503 shows backend reachability and its status code. The external check expects a successful response, specifically 204 for `/generate_204`.

Select an installation to open its details. Times are local to the browser. The backend and internet timestamps show when the checks ran. A heartbeat can carry a previous observation.

![Installation with 24 hours of heartbeats and a latency chart](images/device.png)

The strip counts completed intervals, using `heartbeatIntervalSec` or 60 seconds when the shared attribute is absent. If your app uses another local interval, set the shared value to match. A one-minute interval yields 1,440 slots grouped into 144 marks of ten minutes each. Hover to see the range and the number received. Green means every known slot has a heartbeat, amber means partial coverage, red means missed and gray means no history. Multiple deliveries in one slot count once. The current unfinished slot is excluded.

Changing the interval reinterprets the history using the new value. Delayed arrivals can also leave gaps. The strip estimates continuity. The chart below shows up to 30 distinct backend observations from the latest 600 samples in the last day. Hover or select a bar for the time, network, HTTP code and latency.

## 5. Adjust the schedule

Open **Settings** on a single installation. To edit a group, filter the fleet first and choose **Group settings**. Check the count carefully. All matching rows across all pages are included.

![Settings for one device with a 90-second backend interval](images/settings.png)

| Field | ThingsBoard key | Scope and unit |
| --- | --- | --- |
| Heartbeat | `heartbeatIntervalSec` | Shared, integer seconds |
| Backend | `apiCheckIntervalSec` | Shared, integer seconds |
| Internet | `internetCheckIntervalSec` | Shared, integer seconds |
| External HTTPS URLs | `internetUrls` | Shared, JSON array of strings |
| Offline after | `inactivityTimeout` | Server, integer **milliseconds** |

The form uses whole seconds from 5 through 86,400. It converts the offline threshold to milliseconds. Choose a threshold comfortably longer than the heartbeat period. The server attribute can also affect ThingsBoard's own inactivity tracking. The app reads only the four shared keys.

- Enter one public HTTPS URL per line, up to eight, with no login, query or fragment. Use DNS names on port 443. Enter `[]` to disable these checks. The backend address comes from the app.
- A blank field leaves a value unchanged. Select **Review**, verify the changes and select **Apply to …**. Devices are updated sequentially. There is no automatic rollback on partial failure. Verify affected attributes before retrying.
- To restore a local default, delete the override under **Entities → Devices → Attributes → Shared attributes**. Use **Server attributes** for the offline threshold. A blank form field may mean no override exists.
- The active app reads shared settings on startup, on resume and approximately once a minute. To verify the change, set the heartbeat to 15 seconds on a test device, leave the app open and check successive timestamps. Restore the original interval afterwards.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| Empty fleet | Confirm the tenant, profile name, client attributes and first heartbeat. Reload after changing aliases. |
| Widget missing | Import the bundle in the target tenant first. Check that the dashboard references `tenant.mobile_monitor_fleet_v1`. |
| No history or settings | Verify user permissions to read telemetry and attributes. Editing requires write access. Check retention and the server and browser clocks. |
| External check shows `ADDRESS_BLOCKED` | DNS only returned addresses rejected by the public-address filter. Some VPN and Fake IP configurations return addresses in `198.18.0.0/15`. Check the device's DNS result. Backend and heartbeat requests can still succeed. |
| Registration or delivery fails | Check the origin, TLS chain and profile provisioning mode. Use the event log to distinguish rejection, timeouts and rate limits. Avoid logging tokens or full request URLs. |

## Maintain the files

The JSON files are ready to import. To customize them, edit [the generator](../thingsboard/build.mjs), [controller](../thingsboard/src/controller.js) or [styles](../thingsboard/src/style.css) in the repository. Run these commands from its root using Node.js 20 or later. No npm dependencies are required.

```sh
node thingsboard/build.mjs
node --test thingsboard/test/dashboard.test.cjs
```

See ThingsBoard's [device provisioning](https://thingsboard.io/docs/user-guide/device-provisioning/), [widgets](https://thingsboard.io/docs/user-guide/widgets/) and [dashboards](https://thingsboard.io/docs/user-guide/dashboards/) guides.
