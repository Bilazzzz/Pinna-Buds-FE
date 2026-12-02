# Pinna Buds FE

Форк Pinna для iPhone с расширенным обнаружением Samsung Galaxy Buds FE (SM-R400) и отдельным экраном Bluetooth Diagnostics. Требуется iOS 16 или новее. Основной интерфейс, виджеты и управление поддерживаемыми моделями унаследованы из оригинальной Pinna.

[Скачать Pinna.ipa](https://github.com/Bilazzzz/Pinna-Buds-FE/releases/latest/download/Pinna.ipa) · [Релизы](https://github.com/Bilazzzz/Pinna-Buds-FE/releases) · [GitHub Actions](https://github.com/Bilazzzz/Pinna-Buds-FE/actions/workflows/build.yml)

## Отличия от оригинальной Pinna

| Область | Оригинальная Pinna 1.11.0 | Этот форк |
| --- | --- | --- |
| Список устройств | Перед добавлением в список проверял наличие имени и признак connectable | Показывает также безымянные и неконнектируемые объявления, различает false и отсутствующий флаг |
| Распознавание FE | Модель определялась по имени, номеру модели или через отдельный путь декодирования батареи | Связывает имя и Samsung Easy Setup с конкретной строкой в списке. Компания Samsung имеет ID `0x0075`, FE Graphite и White — ID `0x014A` и `0x014B` |
| Сканирование и подключение | Периодическое обновление списка повторно запускало скан | Нефильтрованный скан в активном приложении работает непрерывно. В фоне используются UUID. Выбранный BLE-объект удерживается, а повторное подключение ждёт завершения отмены |
| Диагностика | Лог и мастер тестирования функций | Отдельный экран с состоянием Core Bluetooth, разрешениями, объявлениями, GATT, входящими и исходящими данными, ошибками и экспортом в TXT |
| Язык | 11 языков без русского | Русский интерфейс приложения, виджетов, действий «Команд» и запроса доступа к Bluetooth |
| Сборка | Релизы и обновление каталога SideStore автора | GitHub Actions проверяет упакованный iOS arm64 IPA и публикует его в Artifacts и Releases форка |

Идентификаторы цвета опубликованы в исходниках [GalaxyBudsClient](https://github.com/timschneeb/GalaxyBudsClient/blob/da9da2783f865b97c560e78c5153bc0228c72674/GalaxyBudsClient/Model/Constants.cs#L281-L286).

## Проверено на iPhone 15 с iOS 27.2.1

**Устройство** — Samsung Galaxy Buds FE (SM-R400). Проверены версии Pinna 1.11.2 и 1.11.6, установленные через SideStore.

- **1.11.2.** Подтверждены обнаружение Buds FE по Bluetooth LE и показ заряда обоих наушников. Заряд кейса в этом сеансе был недоступен.
- **1.11.6.** iOS показала Buds FE как текущий аудиовыход A2DP. Pinna получила объявление о заряде, в том числе 77% у кейса. Core Bluetooth вернул ноль устройств с управляющим GATT-сервисом Samsung. Обе попытки подключения к известному BLE-адресу закончились по тайм-ауту до чтения сервисов. Эквалайзер, ANC и жесты из Pinna остаются недоступны на проверенной паре.
- Отдельные значения заряда становятся недоступными, когда устройство передаёт число вне диапазона 0–100. В таком случае Pinna отображает «Нет данных».

## Как проверить управление на Buds FE

[Исследование транспортов SM-R400 на iOS и порядок проверки ответов прошивки](docs/BUDS-FE-IOS-TRANSPORT.md).

Устройство может появиться как **Buds FE**, **Galaxy Buds FE** или под вашим именем. Pinna отдельно показывает доступность заряда и управления. Кнопка **Проверить управление** ищет подходящее GATT-подключение среди устройств, известных iOS, и завершает проверку по тайм-ауту, если доступного соединения нет. Текущий аудиовыход отображается в диагностике отдельно.

Для DSP-пресетов, ANC, прозрачности и сенсоров Pinna требует записываемую характеристику `A7A48311` в Samsung GATT-сервисе `A7A473E9`. Полные UUID описаны в [протоколе Pinna](docs/PROTOCOL.md). Наличие этого канала и применение команд на FE ещё требуется проверить на физическом экземпляре.

GalaxyBudsClient и BudBuddy подтверждают управление FE через Samsung SPP поверх Bluetooth Classic RFCOMM. Core Bluetooth на iOS поддерживает GATT, включая GATT поверх Bluetooth Classic, и не предоставляет обычный RFCOMM-сокет приложению. SideStore просто переподписывает IPA. External Accessory потребовал бы поддерживаемый MFi-протокол устройства. Для изменений DSP через подтверждённый RFCOMM-путь можно использовать GalaxyBudsClient на компьютере или Galaxy Wearable на Android. [GalaxyBudsClient](https://github.com/timschneeb/GalaxyBudsClient/blob/da9da2783f865b97c560e78c5153bc0228c72674/GalaxyBudsClient/Model/Specifications/BudsFeDeviceSpec.cs#L43-L47) · [BudBuddy](https://github.com/BenEgeDeniz/BudBuddy/blob/6c7fac6524fc3047bb46c5e10dfccff974ffb1db/app/src/main/java/com/benegedeniz/budsdynamiceq/bluetooth/BudsController.kt#L284-L316) · [Apple Core Bluetooth](https://developer.apple.com/videos/play/wwdc2019/901/?time=637) · [Apple External Accessory](https://developer.apple.com/documentation/externalaccessory)

## Установка и проверка

1. Скачайте `Pinna.ipa` из Releases и импортируйте его в **My Apps → +** в SideStore. SideStore подпишет его вашим Apple ID. Расширение виджетов использует дополнительный App ID при установке с ним.
2. Выберите Buds FE в списке наушников. В режиме **Только заряд** нажмите **Проверить управление**.
3. Откройте **Диагностика Bluetooth**. Она доступна и через **Устройство**. В логе видны текущий аудиовыход iOS, возможность подключения, сервисы и характеристики GATT. При наличии Samsung-сервиса проверьте характеристику с **Запись** или **Запись без ответа**.
4. При доступном управлении сравните два EQ-пресета на одном и том же фрагменте. Проверьте ANC, прозрачность, заряд и сенсоры. Запись следующего исходящего пакета в логе показывает отправку через Core Bluetooth. Применение DSP-настройки проверяется на слух или через другое приложение, которое читает состояние наушников.
5. Для отчёта нажмите **Экспортировать журнал**. Файл содержит Bluetooth-идентификаторы и объявления находившихся рядом устройств. Проверьте содержимое перед публикацией.

## Сборка из исходников

GitHub Actions использует macOS и Xcode 26.6. Цель сборки — физическое устройство iOS arm64. Сертификат Apple Developer и provisioning profile для сборки не нужны. Сборка добавляет ad hoc метаданные App Group для последующей переподписи SideStore.

```sh
swiftc Sources/Protocol/*.swift Sources/App/Localization.swift Tests/main.swift -o /tmp/pinna-tests
/tmp/pinna-tests
xcodegen generate
xcodebuild -project Pinna.xcodeproj -scheme Pinna -configuration Release \
  -destination 'generic/platform=iOS' ARCHS=arm64 CODE_SIGNING_ALLOWED=NO build
```

## Авторы

Оригинальная [Pinna](https://github.com/ZASAonSK/Pinna) создана ZASAonSK. В анализе, исправлении и подготовке сборки этого форка участвовал **Sol 6.2 (OpenAI Codex)**. Исходная лицензия — [MIT](LICENSE).
