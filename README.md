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
| Сборка | Релизы и обновление каталога SideStore автора | GitHub Actions проверяет упакованный iOS arm64 IPA и публикует его в Artifacts и Releases форка |

Идентификаторы цвета опубликованы в исходниках [GalaxyBudsClient](https://github.com/timschneeb/GalaxyBudsClient/blob/da9da2783f865b97c560e78c5153bc0228c72674/GalaxyBudsClient/Model/Constants.cs#L281-L286).

## Что можно проверить на Buds FE

На экране **Choose earbuds** устройство может появиться как **Buds FE**, **Galaxy Buds FE** или под вашим именем. Статус **Advertising only** означает, что приложение получило объявление и может читать распознанную телеметрию выбранных наушников. Если Core Bluetooth установит GATT-соединение, Pinna узнает, какие сервисы и характеристики доступны. Проценты заряда зависят от полей, которые наушники передают. Для предоставленного образца тест декодера ожидает 100%/100% у наушников и 78% у кейса.

Для DSP-пресетов, ANC, прозрачности и сенсоров Pinna требует записываемую характеристику `A7A48311` в Samsung GATT-сервисе `A7A473E9`. Полные UUID описаны в [протоколе Pinna](docs/PROTOCOL.md). Наличие этого канала и применение команд на FE ещё требуется проверить на физическом экземпляре.

GalaxyBudsClient и BudBuddy подтверждают управление FE через Samsung SPP поверх Bluetooth Classic RFCOMM. Core Bluetooth на iOS поддерживает GATT, включая GATT поверх Bluetooth Classic, и не предоставляет обычный RFCOMM-сокет приложению. SideStore просто переподписывает IPA. External Accessory потребовал бы поддерживаемый MFi-протокол устройства. Для изменений DSP через подтверждённый RFCOMM-путь можно использовать GalaxyBudsClient на компьютере или Galaxy Wearable на Android. [GalaxyBudsClient](https://github.com/timschneeb/GalaxyBudsClient/blob/da9da2783f865b97c560e78c5153bc0228c72674/GalaxyBudsClient/Model/Specifications/BudsFeDeviceSpec.cs#L43-L47) · [BudBuddy](https://github.com/BenEgeDeniz/BudBuddy/blob/6c7fac6524fc3047bb46c5e10dfccff974ffb1db/app/src/main/java/com/benegedeniz/budsdynamiceq/bluetooth/BudsController.kt#L284-L316) · [Apple Core Bluetooth](https://developer.apple.com/videos/play/wwdc2019/901/?time=637) · [Apple External Accessory](https://developer.apple.com/documentation/externalaccessory)

## Установка и проверка

1. Скачайте `Pinna.ipa` из Releases и импортируйте его в **My Apps → +** в SideStore. SideStore подпишет его вашим Apple ID. Расширение виджетов использует дополнительный App ID при установке с ним.
2. Откройте **Choose earbuds → Bluetooth Diagnostics**. Этот экран также доступен через **Device**. Проверьте **Powered on**, **Allowed** и **Unfiltered foreground**. В списке устройств раскройте запись Buds FE и проверьте **Manufacturer Data** и **Connectable status**.
3. Выберите Buds FE в списке наушников. Для **Advertising only** проверьте, заполняется ли карточка заряда. При возможности подключения проверьте **GATT services and characteristics** и найдите Samsung-сервис с **Write** или **Write without response**.
4. При доступном управлении сравните два EQ-пресета на одном и том же фрагменте. Проверьте ANC, прозрачность, заряд и сенсоры. Запись следующего исходящего пакета в логе показывает отправку через Core Bluetooth. Применение DSP-настройки проверяется на слух или через другое приложение, которое читает состояние наушников.
5. Для отчёта нажмите **Export log**. Файл содержит Bluetooth-идентификаторы и объявления находившихся рядом устройств. Проверьте содержимое перед публикацией.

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
