# device_monitor

Локальный Flutter-пакет для экспериментов с Android и ThingsBoard. Интервал по умолчанию составляет 30 секунд. Работает, пока приложение находится в состоянии `resumed`.

## Подключение

В `pubspec.yaml` приложения с соседним каталогом библиотеки добавьте зависимость.

```yaml
dependencies:
  device_monitor:
    path: ../device_monitor
```

Android-приложению нужны разрешения `INTERNET` и `ACCESS_NETWORK_STATE`. Выберите профиль ThingsBoard с включённым **Allow creating new devices**. В одном корневом State после инициализации Flutter создайте экземпляр и запустите его. В `dispose` вызовите `monitor.dispose()`.

```dart
import 'package:device_monitor/device_monitor.dart';

DeviceMonitor startMonitor() {
  const key = String.fromEnvironment('TB_PROVISION_KEY');
  const secret = String.fromEnvironment('TB_PROVISION_SECRET');
  const server = String.fromEnvironment('TB_SERVER');
  final uptime = Stopwatch()..start();
  return DeviceMonitor(
    MonitorConfig(
      server: Uri.parse(server),
      prefix: 'TEST',
      provisionKey: key,
      provisionSecret: secret,
      apiProbe: Uri.https('api.example.com', '/health'),
      interval: const Duration(seconds: 30),
    ),
    metrics: () => {'appUptimeSec': uptime.elapsed.inSeconds},
  )..start();
}
```

Используйте HTTPS. Для эксперимента в доверенной локальной сети есть опция `allowLocalHttp`. Включайте её только в тестовой сборке. Переданные через `--dart-define` параметры доступны внутри APK. Не распространяйте сборку с ключом профиля. Устройство не получает административных прав ThingsBoard.

## Регистрация и содержимое запросов

1. При первой активации генерируются случайные имя установки и персональный токен. Они сохраняются через flutter_secure_storage до отправки запроса.
2. Запрос `POST /api/v1/provision` использует стратегию выдачи конкретного токена. Если сервер уже создал устройство, но ответ потерялся, повторная попытка проверит тот же токен публикацией атрибутов. Повторный запуск приложения использует сохранённый токен. После успешной регистрации отзыв токена не приводит к созданию нового устройства.
3. Клиентские атрибуты включают модель, версии Android и приложения, номер сборки и признак `simulated=false`. Если при запуске часть этих данных недоступна, после пинга монитор повторяет чтение и досылает недостающие поля с тем же токеном. После очистки данных приложения или переустановки с потерей защищённого хранилища может появиться новая запись. Привязка к физическому устройству отсутствует.
4. Пинги содержат `heartbeat` (номер в рамках запуска), тип сети, признак VPN по данным платформы, заряд при наличии, статусы и время HTTPS-проверок. Доступность транспорта проверяется через HEAD без авторизации и переходов по редиректам. Любой HTTP-ответ подтверждает соединение, включая 4xx и 5xx. Код передаётся отдельно. Значение -1 у кода или времени означает отсутствие результата. Статус DISABLED означает, что адрес не настроен. Такой запрос не доказывает наличие или отсутствие белого списка.
5. Асинхронный callback `metrics` возвращает дополнительные поля с JSON-совместимыми значениями. У базовых метрик выше приоритет. Используйте короткие ключи и стабильные типы, не передавайте токены, персональные данные и содержимое рабочих запросов. Таймаут callback составляет две секунды.
6. Одновременные циклы исключены. Пока приложение свёрнуто, новые циклы не запускаются. При возврате запускается очередной цикл. Если сеть недоступна, пропущенные измерения не накапливаются. События `onEvent` содержат только тип результата.

## Проверка

```powershell
flutter pub get
flutter analyze
flutter test
```

[HTTP provisioning](https://thingsboard.io/docs/reference/http-api/provisioning/) · [Телеметрия](https://thingsboard.io/docs/reference/http-api/telemetry/) · [Атрибуты](https://thingsboard.io/docs/reference/http-api/attributes/)
