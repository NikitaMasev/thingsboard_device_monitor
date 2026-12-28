# Device Monitor example

Use an Android device or emulator (API 24+). Follow the [ThingsBoard setup guide](../docs/thingsboard.md) and copy `config.example.json` to `config.local.json`. Replace the origin and credentials. Replace or remove the optional HTTPS probe URLs. Keep this file private.

```sh
flutter pub get
flutter run --dart-define-from-file=config.local.json
```

Tap **Start monitoring**. The first run enrolls the installation. Subsequent runs reuse the stored identity. The event list confirms delivery. Open the dashboard to inspect metrics. **Stop monitoring** stops scheduling without deleting the device.

In a trusted debug lab only, use `http://127.0.0.1:8080` with `adb reverse tcp:8080 tcp:8080`. Use HTTPS for all other deployments. Never embed administrator credentials.
