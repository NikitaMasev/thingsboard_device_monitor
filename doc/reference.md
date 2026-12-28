# Configuration and telemetry

[Русский](reference.ru.md) · [Quick start](../README.md#english) · [Dashboard setup](thingsboard.md)

## Configuration

| MonitorConfig field | Meaning |
| --- | --- |
| `server` | ThingsBoard HTTPS origin with optional port, no path or embedded credentials |
| `prefix` | Stable device name prefix, 1–32 ASCII letters, digits, underscores or hyphens |
| `provisionKey`, `provisionSecret` | Device profile credentials for automatic provisioning |
| `interval` | Heartbeat delivery period, default 60 s |
| `apiCheckInterval`, `internetCheckInterval` | Independent probe periods, each 60 s by default |
| `apiProbe` | Optional HTTPS address checked with an unauthenticated HEAD |
| `internetProbe` | Optional default external HTTPS address |
| `maxTelemetryBytes` | UTF-8 request limit, default 65,536 bytes including custom metrics |
| `allowLocalHttp` | Defaults to false. Only use in a trusted lab with localhost or private IPv4 |

## Remote settings

On the device, open **Attributes → Shared attributes**. Create each field separately, using Integer for the periods and JSON for the address list. The local defaults apply until a valid override arrives.

```json
{
  "heartbeatIntervalSec": 60,
  "apiCheckIntervalSec": 60,
  "internetCheckIntervalSec": 60,
  "internetUrls": ["https://connectivitycheck.gstatic.com/generate_204"]
}
```

Periods can be 5–86,400 whole seconds. External targets must be public HTTPS domain names on port 443, with no user info, query or fragment. Set up to eight URLs. An empty array disables external checks. Removing a key restores the local default. The backend address stays in the app.

The monitor reads settings at startup, on resume and approximately once a minute while active. Invalid fields keep their last valid values. If a read fails, the current schedule stays in memory. A heartbeat carries the latest results, so faster checks can replace intermediate samples.

## What reaches ThingsBoard

| Keys | Types | Meaning |
| --- | --- | --- |
| `model`, `androidVersion`, `androidSdk` | String, String, int | Android client attributes |
| `appVersion`, `appBuild`, `simulated` | String, String, bool | App attributes, simulated is false |
| `heartbeat` | int | Sequence in this monitor instance |
| `networkType`, `vpn`, `batteryPercent` | String, bool, int | Network, VPN flag and charge if available |
| `apiStatus`, `internetStatus` | String | Latest check outcomes |
| `apiHttpStatus`, `internetHttpStatus` | int | HTTP codes |
| `apiLatencyMs`, `internetLatencyMs` | int | Response times in milliseconds |
| `apiCheckedAt`, `internetCheckedAt` | int | Unix milliseconds of the original observation |
| `internetResults` | String | JSON array with url, status, httpStatus and latencyMs |

A missing HTTP code or duration is `-1`. Any HTTP response from the backend, including 403 or 503, counts as a successful connection. A proxy may have answered. This does not establish that an authenticated operation works. External checks require 2xx, or exactly 204 for `/generate_204`. Redirects are never followed. With multiple URLs, the first failure in list order determines the overall status. If all succeed, the first result is used.

| Status | Meaning |
| --- | --- |
| `OK` | Backend replied or external check passed |
| `DISABLED` | No target configured |
| `HTTP_ERROR`, `REDIRECT` | External error or redirect |
| `UNEXPECTED_RESPONSE` | Other 2xx instead of 204 |
| `ADDRESS_BLOCKED` | No allowed public IP, including some Fake IP setups |
| `DNS_ERROR`, `TLS_ERROR`, `TIMEOUT`, `NETWORK_ERROR` | DNS, TLS, timeout or transport failure |

## Events, failures and security

- `metrics` accepts synchronous or asynchronous JSON-compatible fields. Built-in keys win. After two seconds or a serialization failure the monitor falls back to baseline fields. A payload that exceeds the limit or receives HTTP 413 is retried once without custom fields when possible.
- `onEvent` reports events such as `registered`, `sent`, `metricsUnavailable` and `rateLimited`. `onFailure` reports the operation, event, optional HTTP code and retry delay. A successful upload can contain a failed probe. Neither callback returns raw requests, tokens or measurements.
- A random name and access token are saved to secure storage before provisioning. Retries reuse that identity. Changing the server origin, prefix or provisioning key selects a different storage entry. Clearing app data can create a new device. No hardware ID is used.
- Storage operations time out after five seconds. Pending writes are serialized. A corrupt identity is preserved. ThingsBoard 401/403 responses delay retries and do not replace a confirmed identity. HTTP 429 honors `Retry-After`. Repeated failures back off.
- Build-time values can be extracted from an APK. Use a dedicated test profile, restrict enrollment and rotate credentials if exposed. Provisioning is not app attestation. Never send secrets in metrics or URLs. A heartbeat can include external URLs in `internetResults`.
- Only Android foreground operation is supported. Consider what your users have consented to share before enabling monitoring.
