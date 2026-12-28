# Changelog

## 0.1.0

- Provision Android installations over HTTP(S) using a ThingsBoard device
  profile. Store each access token in Android secure storage.
- Send foreground heartbeats, device attributes, network type, VPN state,
  battery level and optional application metrics.
- Check backend reachability and external HTTPS responses independently.
- Read per-device schedules and external URLs from shared attributes.
- Report sanitized failures and limit retries and telemetry size.
- Include a Flutter example and a portable ThingsBoard dashboard.
