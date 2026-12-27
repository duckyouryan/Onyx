# STATUS

## Сделано

- Проверены SSH, Theos, чип Wi-Fi и узлы Bluetooth.
- Каркас приложения `com.fuckyouryan.onyx`: armv7 + arm64, iOS 9.0.

## Проверено на железе

- iPad2,4, iOS 9.3.5, по Wi-Fi и по кабелю (`iproxy 2222`, нужен `ssh-rsa`).
- thinkcentre: `bluetoothctl` без root работает. `btmon` и `/dev/input/event*` без root нет. Разрешён `sudo` только для этих двух на время тестов.
- Wi-Fi SROM: BCM4329 (`devid=0x432e`). Идентификатор Bluetooth-контроллера ещё не прочитан.
- `uiopen` есть, `open` нет.

## Дальше

1. Собрать и поставить пустое приложение, проверить запуск `uiopen onyx://`.
2. Захват чипа: HCI, BD_ADDR, возврат `BTServer`.

## Допущения

- Модель Bluetooth-чипа и скорость UART читаются в рантайме из IORegistry, не константой.
- Кабельная установка через `make install` на `127.0.0.1` не используется: `install.exec` не передаёт `HostKeyAlgorithms=+ssh-rsa`. Запасной путь — `scp`/`dpkg` тем же ssh, что и для кабеля.

## Открытые вопросы

Нет.
