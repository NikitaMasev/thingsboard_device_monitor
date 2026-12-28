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

Use Flutter 3.44 or later with Dart 3.12 or later and Android API 24 or higher. For a local checkout, put the package next to your app and add this entry to the app's `pubspec.yaml`.

```yaml
dependencies:
  thingsboard_device_monitor:
    path: ../thingsboard_device_monitor
```

After the first pub.dev release you can use `flutter pub add thingsboard_device_monitor` instead. Run `flutter pub get` and add these permissions directly under `<manifest>` in `android/app/src/main/AndroidManifest.xml`.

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

From `example/`, copy `config.example.json` to `config.local.json`, fill it in and run the commands below. Tap **Start monitoring**. The app shows delivery events and sanitized failures. Open the dashboard for the actual measurements.

```sh
flutter pub get
flutter run --dart-define-from-file=config.local.json
```

### 5. Import the dashboard

Import [widget.json](thingsboard/widget.json) as a **widgets bundle**, then [dashboard.json](thingsboard/dashboard.json) as a **dashboard**. Open **Device Monitor**, check the `Mobile Monitor` device type alias and select a device. Choose EN or RU in the toolbar. See [the illustrated guide](doc/thingsboard.md) for permissions, configuration and troubleshooting.

### Configuration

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

### Remote settings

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

### What reaches ThingsBoard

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

### Events, failures and security

- `metrics` accepts synchronous or asynchronous JSON-compatible fields. Built-in keys win. After two seconds or a serialization failure the monitor falls back to baseline fields. A payload that exceeds the limit or receives HTTP 413 is retried once without custom fields when possible.
- `onEvent` reports events such as `registered`, `sent`, `metricsUnavailable` and `rateLimited`. `onFailure` reports the operation, event, optional HTTP code and retry delay. A successful upload can contain a failed probe. Neither callback returns raw requests, tokens or measurements.
- A random name and access token are saved to secure storage before provisioning. Retries reuse that identity. Changing the server origin, prefix or provisioning key selects a different storage entry. Clearing app data can create a new device. No hardware ID is used.
- Storage operations time out after five seconds. Pending writes are serialized. A corrupt identity is preserved. ThingsBoard 401/403 responses delay retries and do not replace a confirmed identity. HTTP 429 honors `Retry-After`. Repeated failures back off.
- Build-time values can be extracted from an APK. Use a dedicated test profile, restrict enrollment and rotate credentials if exposed. Provisioning is not app attestation. Never send secrets in metrics or URLs. A heartbeat can include external URLs in `internetResults`.
- Only Android foreground operation is supported. Consider what your users have consented to share before enabling monitoring.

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

Используйте Flutter от 3.44 с Dart от 3.12 и Android от API 24. Если библиотека лежит рядом с приложением, добавьте в `pubspec.yaml` приложения следующие строки.

```yaml
dependencies:
  thingsboard_device_monitor:
    path: ../thingsboard_device_monitor
```

После первого релиза на pub.dev можно будет использовать `flutter pub add thingsboard_device_monitor`. Выполните `flutter pub get`. В `android/app/src/main/AndroidManifest.xml` внутри `<manifest>` укажите разрешения.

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

Запустите `flutter run --dart-define-from-file=config.local.json`. Ниже приведён полный пример `main.dart` с одним монитором на уровне приложения, дополнительной метрикой и освобождением ресурсов.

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

Монитор работает в состоянии `resumed`. При сворачивании новые циклы приостанавливаются, уже отправленные запросы могут завершиться. После возврата монитор обновляет настройки и отправляет свежий пинг. Пропущенные пинги не накапливаются. Статус «Офлайн» означает отсутствие свежего пинга. По нему нельзя отличить закрытое приложение от отсутствия сети.

### 4. Проверьте пример

В каталоге `example/` скопируйте `config.example.json` в `config.local.json`, заполните его и выполните команды ниже. Нажмите **Start monitoring**. Приложение покажет события и причины сбоев, а значения замеров появятся на дашборде.

```sh
flutter pub get
flutter run --dart-define-from-file=config.local.json
```

### 5. Импортируйте дашборд

Сначала импортируйте [widget.json](thingsboard/widget.json) как **комплект виджетов**, затем [dashboard.json](thingsboard/dashboard.json) как **дашборд**. Откройте **Device Monitor**, проверьте фильтр по типу устройства `Mobile Monitor` и выберите устройство. Для переключения языка используйте EN или RU. Подробности и скриншоты есть в [инструкции](doc/thingsboard.ru.md).

### Параметры MonitorConfig

| Поле | Назначение |
| --- | --- |
| `server` | HTTPS-адрес ThingsBoard с необязательным портом, без пути и учётных данных |
| `prefix` | Стабильный префикс имени, от 1 до 32 латинских букв, цифр, дефисов или подчёркиваний |
| `provisionKey`, `provisionSecret` | Ключ и секрет регистрации из профиля устройства |
| `interval` | Период отправки пингов, по умолчанию 60 с |
| `apiCheckInterval`, `internetCheckInterval` | Независимые периоды проверок, оба по умолчанию 60 с |
| `apiProbe` | Необязательный HTTPS-адрес бэкенда для HEAD без авторизации |
| `internetProbe` | Необязательный внешний HTTPS-адрес по умолчанию |
| `maxTelemetryBytes` | Максимальный размер тела запроса UTF-8, по умолчанию 65 536 байт вместе с дополнительными полями |
| `allowLocalHttp` | По умолчанию выключено. Только для localhost и частных IPv4-адресов в доверенной лаборатории |

### Удалённое управление

В карточке устройства откройте **Attributes → Shared attributes**. Создайте каждое поле отдельно. Интервалы имеют тип Integer, список адресов — JSON. До получения настроек действуют локальные значения.

```json
{
  "heartbeatIntervalSec": 60,
  "apiCheckIntervalSec": 60,
  "internetCheckIntervalSec": 60,
  "internetUrls": ["https://connectivitycheck.gstatic.com/generate_204"]
}
```

Допустимы целые интервалы от 5 до 86 400 секунд. Можно указать до восьми внешних HTTPS-адресов с публичными доменными именами на порту 443, без логинов, параметров запроса и фрагментов. Пустой массив отключает внешние проверки. Удаление ключа возвращает локальное значение. Адрес бэкенда задаётся в приложении.

При запуске, возврате на экран и примерно раз в минуту в активном состоянии монитор запрашивает настройки. При ошибке чтения он сохраняет последний план в памяти. Невалидное поле сохраняет предыдущее значение. Пинг содержит последние результаты. При частых проверках промежуточные замеры могут не попасть в историю.

### Что получает ThingsBoard

| Поля | Типы | Назначение |
| --- | --- | --- |
| `model`, `androidVersion`, `androidSdk` | String, String, int | Атрибуты устройства Android |
| `appVersion`, `appBuild`, `simulated` | String, String, bool | Атрибуты приложения, simulated равен false |
| `heartbeat` | int | Номер пинга в рамках экземпляра монитора |
| `networkType`, `vpn`, `batteryPercent` | String, bool, int | Сеть, признак VPN и заряд при наличии |
| `apiStatus`, `internetStatus` | String | Последний результат каждой проверки |
| `apiHttpStatus`, `internetHttpStatus` | int | Коды HTTP |
| `apiLatencyMs`, `internetLatencyMs` | int | Время ответа в миллисекундах |
| `apiCheckedAt`, `internetCheckedAt` | int | Время замера в миллисекундах Unix |
| `internetResults` | String | JSON-массив с url, status, httpStatus и latencyMs |

При отсутствии кода или длительности приходит `-1`. Любой ответ бэкенда, включая 403 или 503, означает успешную проверку связи. Ответить мог прокси. Работоспособность авторизованных операций по этому замеру определить нельзя. Внешняя проверка ожидает 2xx, а для пути `/generate_204` — именно 204. Монитор не следует редиректам. При нескольких адресах итог определяется первой ошибкой в порядке списка, а при успехе всех проверок используется первый результат.

| Статус | Значение |
| --- | --- |
| `OK` | Бэкенд ответил или внешняя проверка успешна |
| `DISABLED` | Адрес не задан |
| `HTTP_ERROR`, `REDIRECT` | Ошибка HTTP или редирект внешнего адреса |
| `UNEXPECTED_RESPONSE` | Другой успешный код вместо 204 |
| `ADDRESS_BLOCKED` | Нет разрешённого публичного IP, в том числе при некоторых настройках Fake IP |
| `DNS_ERROR`, `TLS_ERROR`, `TIMEOUT`, `NETWORK_ERROR` | Ошибка DNS, TLS, таймаут или сетевая ошибка |

### События, ошибки и безопасность

- Через `metrics` можно добавить синхронные или асинхронные JSON-совместимые поля. У базовых ключей приоритет. При ошибке сериализации или превышении двух секунд монитор отправит базовые поля. Если пакет с дополнительными полями превышает лимит или получает HTTP 413, монитор один раз пробует отправить базовые поля.
- `onEvent` сообщает о событиях, например `registered`, `sent`, `metricsUnavailable` и `rateLimited`. В `onFailure` передаются операция, причина и при наличии HTTP-код и задержка повтора. Успешная отправка может содержать неудачный замер. Обработчики не получают запросов, токенов или значений метрик.
- Случайные имя и токен сохраняются в защищённом хранилище до регистрации. Повторные запросы используют ту же пару. Смена адреса сервера, префикса или ключа профиля выбирает другую запись. После очистки данных приложения может появиться новое устройство. Аппаратный идентификатор не используется.
- Таймаут хранилища составляет пять секунд. Записи выполняются последовательно. Повреждённая запись сохраняется. Ответы ThingsBoard 401 и 403 замедляют повторы без замены подтверждённого токена. При 429 учитывается `Retry-After`. При повторных сбоях пауза увеличивается.
- Параметры сборки можно извлечь из APK. Используйте отдельный тестовый профиль, ограничьте регистрацию и смените реквизиты при утечке. Регистрация не подтверждает подлинность приложения. Не передавайте секреты в метриках и URL. В `internetResults` могут передаваться адреса проверок.
- Поддерживается работа на Android в активном приложении. До включения мониторинга согласуйте с пользователями состав передаваемых данных.

[Лицензия MIT](LICENSE) · [История версий](CHANGELOG.md)
