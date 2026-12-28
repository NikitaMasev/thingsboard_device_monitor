# thingsboard_device_monitor

[![CI](https://github.com/NikitaMasev/thingsboard_device_monitor/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/NikitaMasev/thingsboard_device_monitor/actions/workflows/ci.yml)

[English](#english) · [Русский](#russian) · [Example](example/lib/main.dart) · [Dashboard](doc/thingsboard.md)

<a id="english"></a>

## English

Monitor Android app installations from ThingsBoard. The Flutter package registers each installation, sends heartbeats while the app is in use, and reports network conditions, battery level and HTTPS reachability. This is an independent community package.

![Fleet with heartbeat freshness and HTTPS results](doc/images/fleet.png)

[Full ThingsBoard guide](doc/thingsboard.md) · [Device history](doc/images/device.png) · [Android example](doc/images/android.png)

### 1. Prepare ThingsBoard

Create a device profile named `Mobile Monitor`. Under **Device provisioning**, select **Allow creating new devices**. Save the profile key and secret. Use the same profile name for the supplied dashboard, or change its fleet alias. The app needs only the ThingsBoard origin and profile credentials. Keep administrator credentials out of the app.

### 2. Add the package

Requires Flutter 3.44+, Dart 3.12+ and Android API 24+. Run this command from your Flutter app directory to install the package from pub.dev.

```sh
flutter pub add thingsboard_device_monitor
```

To use the GitHub version instead, add the following dependency to `pubspec.yaml`. For reproducible builds, replace `main` with a tested commit SHA.

```yaml
dependencies:
  thingsboard_device_monitor:
    git:
      url: https://github.com/NikitaMasev/thingsboard_device_monitor.git
      ref: main
```

For a local checkout use `path: ../thingsboard_device_monitor` instead of the `git` block. If you edited `pubspec.yaml` manually, run `flutter pub get`. Add these permissions under `<manifest>` in `android/app/src/main/AndroidManifest.xml`.

```xml
<uses-permission android:name="android.permission.INTERNET" />
<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
```

### 3. Start one monitor

Create `config.local.json` in the app directory. Keep it out of source control. Supply your own HTTPS endpoints or omit the probes.

```json
{
  "TB_SERVER": "https://thingsboard.example.org",
  "TB_PROVISION_KEY": "YOUR_PROFILE_KEY",
  "TB_PROVISION_SECRET": "YOUR_PROFILE_SECRET",
  "API_PROBE": "https://api.example.org/",
  "INTERNET_PROBE": "https://connectivitycheck.gstatic.com/generate_204"
}
```

Run `flutter run --dart-define-from-file=config.local.json`. The following complete entry point starts one monitor, sends a custom metric and disposes it with the root widget.

```dart
import 'package:flutter/material.dart';
import 'package:thingsboard_device_monitor/thingsboard_device_monitor.dart';

void main() => runApp(const Demo());

class Demo extends StatefulWidget {
  const Demo({super.key});

  @override
  State<Demo> createState() => _DemoState();
}

class _DemoState extends State<Demo> {
  late final DeviceMonitor monitor;
  final uptime = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    const api = String.fromEnvironment('API_PROBE');
    const external = String.fromEnvironment('INTERNET_PROBE');
    monitor = DeviceMonitor(
      MonitorConfig(
        server: Uri.parse(const String.fromEnvironment('TB_SERVER')),
        prefix: 'APP',
        provisionKey: const String.fromEnvironment('TB_PROVISION_KEY'),
        provisionSecret: const String.fromEnvironment('TB_PROVISION_SECRET'),
        apiProbe: api.isEmpty ? null : Uri.parse(api),
        internetProbe: external.isEmpty ? null : Uri.parse(external),
      ),
      metrics: () => {'uptimeSeconds': uptime.elapsed.inSeconds},
      onEvent: (event) => debugPrint(event.name),
      onFailure: (failure) => debugPrint(
        '${failure.operation.name} · ${failure.event.name}',
      ),
    )..start();
  }

  @override
  void dispose() {
    monitor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const MaterialApp(
    home: Scaffold(body: Center(child: Text('Device Monitor'))),
  );
}
```

The monitor starts when Flutter is resumed. Pausing the app stops scheduling new work. Requests already sent can finish. On resume the monitor refreshes settings and requests one fresh heartbeat. It does not queue missed heartbeats. Offline means no recent heartbeat. It cannot distinguish an idle app from a disconnected device.

### 4. Try the example

The complete Android project is in the GitHub repository. To get the example and the two dashboard files together, clone the repository.

```sh
git clone https://github.com/NikitaMasev/thingsboard_device_monitor.git
```

Open `thingsboard_device_monitor/example/`, copy `config.example.json` to `config.local.json`, fill it in and run the commands below. Tap **Start monitoring**. The app shows delivery events and sanitized failures. Open the dashboard for the actual measurements.

```sh
flutter pub get
flutter run --dart-define-from-file=config.local.json
```

### 5. Import the dashboard

Import [widget.json](thingsboard/widget.json) as a **widgets bundle**, then [dashboard.json](thingsboard/dashboard.json) as a **dashboard**. Open **Device Monitor**, check the `Mobile Monitor` device type alias and select a device. Choose EN or RU in the toolbar. See [the illustrated guide](doc/thingsboard.md) for permissions, configuration and troubleshooting.

### 6. Adjust the schedule

Open **Settings** on the device dashboard, or set each key under **Attributes → Shared attributes**. Periods are integer seconds. Use a JSON array for the URL list. For example, these settings run all three tasks once a minute.

```json
{
  "heartbeatIntervalSec": 60,
  "apiCheckIntervalSec": 60,
  "internetCheckIntervalSec": 60,
  "internetUrls": ["https://connectivitycheck.gstatic.com/generate_204"]
}
```

The app reads settings at startup, on resume and approximately once a minute while active. Set `internetUrls` to `[]` to disable external checks. Removing a key restores the local default. Backend HTTP 403 means the server replied. The HTTP code is reported separately.

Provisioning credentials can be extracted from an APK. Restrict enrollment, use a separate test profile and avoid secrets in URLs or metrics.

[Configuration and telemetry](doc/reference.md) · [Events, failures and security](doc/reference.md#events-failures-and-security)

[MIT license](LICENSE) · [Release notes](CHANGELOG.md)

---

<a id="russian"></a>

## Русский

Пакет для мониторинга установок Android-приложений через ThingsBoard. Он регистрирует установку, отправляет пинги во время работы приложения, проверяет доступность адресов и сообщает о сети и заряде. Это независимый проект сообщества.

![Карточка устройства с историей пингов](doc/images/device-ru.png)

[Настройка ThingsBoard](doc/thingsboard.ru.md) · [Список устройств](doc/images/fleet-ru.png) · [Пример Android](doc/images/android.png)

### 1. Подготовьте ThingsBoard

Создайте профиль устройств `Mobile Monitor`. В разделе **Device provisioning** выберите **Allow creating new devices**. Сохраните ключ и секрет профиля. Используйте это же имя в фильтре дашборда. Для регистрации приложению нужны адрес ThingsBoard и реквизиты профиля. Не добавляйте в приложение учётные данные администратора.

### 2. Подключите зависимость

Нужны Flutter 3.44+, Dart 3.12+ и Android API 24+. Установите пакет с pub.dev из каталога Flutter-приложения.

```sh
flutter pub add thingsboard_device_monitor
```

Для установки из GitHub добавьте в `pubspec.yaml` зависимость. Вместо `main` можно закрепить SHA проверенного коммита.

```yaml
dependencies:
  thingsboard_device_monitor:
    git:
      url: https://github.com/NikitaMasev/thingsboard_device_monitor.git
      ref: main
```

Для локальной копии замените блок `git` на `path: ../thingsboard_device_monitor`. Если меняли `pubspec.yaml` вручную, выполните `flutter pub get`. Добавьте разрешения в `android/app/src/main/AndroidManifest.xml` внутри `<manifest>`.

```xml
<uses-permission android:name="android.permission.INTERNET" />
<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
```

### 3. Запустите монитор

Создайте в каталоге приложения `config.local.json` и исключите его из Git. Укажите свои HTTPS-адреса. Если проверки не нужны, удалите поля `API_PROBE` и `INTERNET_PROBE`.

```json
{
  "TB_SERVER": "https://thingsboard.example.org",
  "TB_PROVISION_KEY": "YOUR_PROFILE_KEY",
  "TB_PROVISION_SECRET": "YOUR_PROFILE_SECRET",
  "API_PROBE": "https://api.example.org/",
  "INTERNET_PROBE": "https://connectivitycheck.gstatic.com/generate_204"
}
```

В `main.dart` создайте один `DeviceMonitor` и вызовите `dispose()` при закрытии. Запуск с дополнительной метрикой `uptimeSeconds` выполняется командой `flutter run --dart-define-from-file=config.local.json`.

```dart
import 'package:flutter/material.dart';
import 'package:thingsboard_device_monitor/thingsboard_device_monitor.dart';

void main() => runApp(const Demo());

class Demo extends StatefulWidget {
  const Demo({super.key});

  @override
  State<Demo> createState() => _DemoState();
}

class _DemoState extends State<Demo> {
  late final DeviceMonitor monitor;
  final uptime = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    const api = String.fromEnvironment('API_PROBE');
    const external = String.fromEnvironment('INTERNET_PROBE');
    monitor = DeviceMonitor(
      MonitorConfig(
        server: Uri.parse(const String.fromEnvironment('TB_SERVER')),
        prefix: 'APP',
        provisionKey: const String.fromEnvironment('TB_PROVISION_KEY'),
        provisionSecret: const String.fromEnvironment('TB_PROVISION_SECRET'),
        apiProbe: api.isEmpty ? null : Uri.parse(api),
        internetProbe: external.isEmpty ? null : Uri.parse(external),
      ),
      metrics: () => {'uptimeSeconds': uptime.elapsed.inSeconds},
      onEvent: (event) => debugPrint(event.name),
      onFailure: (failure) => debugPrint(
        '${failure.operation.name} · ${failure.event.name}',
      ),
    )..start();
  }

  @override
  void dispose() {
    monitor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const MaterialApp(
    home: Scaffold(body: Center(child: Text('Device Monitor'))),
  );
}
```

В состоянии `resumed` монитор отправляет пинги. При сворачивании он приостанавливает новые запросы. После возврата обновляет настройки и отправляет свежий пинг без накопления пропущенных. Офлайн возможен как при закрытом приложении, так и при потере сети.

### 4. Проверьте пример

Скачайте репозиторий с Android-проектом и дашбордом.

```sh
git clone https://github.com/NikitaMasev/thingsboard_device_monitor.git
```

В `thingsboard_device_monitor/example/` скопируйте `config.example.json` в `config.local.json`, заполните его и выполните команды ниже. Нажмите **Start monitoring**. Приложение покажет события и причины сбоев, а значения замеров появятся на дашборде.

```sh
flutter pub get
flutter run --dart-define-from-file=config.local.json
```

### 5. Импортируйте дашборд

Импортируйте [widget.json](thingsboard/widget.json) как **Widgets bundle**, затем [dashboard.json](thingsboard/dashboard.json) как **Dashboard**. В **Device Monitor** проверьте фильтр `Mobile Monitor` и откройте строку устройства. Язык меняется кнопкой EN/RU. [Инструкция со скриншотами](doc/thingsboard.ru.md).

### 6. Настройте интервалы

Откройте **Настройки** в карточке или задайте ключи в **Attributes → Shared attributes**. Интервалы указываются в секундах (Integer), адреса — массивом JSON. Пример для пинга и двух проверок раз в минуту.

```json
{
  "heartbeatIntervalSec": 60,
  "apiCheckIntervalSec": 60,
  "internetCheckIntervalSec": 60,
  "internetUrls": ["https://connectivitycheck.gstatic.com/generate_204"]
}
```

Приложение читает настройки при старте, возврате на экран и раз в минуту. Значение `[]` отключает внешние проверки. Удаление ключа возвращает локальное значение. HTTP 403 подтверждает доступность бэкенда, код передаётся отдельно.

Ключ и секрет профиля можно извлечь из APK. Ограничьте регистрацию и заведите отдельный тестовый профиль. Не передавайте секреты в URL и метриках.

[Параметры и телеметрия](doc/reference.ru.md) · [События, ошибки и безопасность](doc/reference.ru.md#события-ошибки-и-безопасность)

[Лицензия MIT](LICENSE) · [История версий](CHANGELOG.md)
