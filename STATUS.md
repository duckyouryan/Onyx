# STATUS

## Сделано

- Проверены SSH, Theos, чип Wi-Fi и узлы Bluetooth.
- Пустое приложение `com.fuckyouryan.onyx` собрано (armv7 + arm64, min iOS 9.0) и поставлено.
- Захват HCI: BD_ADDR прочитан, стек возвращён.
- HID: thinkcentre видит `Onyx Keyboard` и `Onyx Mouse`, тестовые отчёты доходят.
- `onyxd` и главный экран: имя, режим, статус. Выход из приложения возвращает `BTServer`.

## Проверено на железе

- iPad2,4, iOS 9.3.5, по Wi-Fi и по кабелю (`iproxy 2222`, нужен `ssh-rsa`).
- thinkcentre: `bluetoothctl` без root работает. `btmon` и `/dev/input/event*` без root нет. Разрешён `sudo` только для этих двух на время тестов.
- Wi-Fi SROM: BCM4329 (`devid=0x432e`), шина SDIO.
- Bluetooth IORegistry: `uart3@2800000/bluetooth`, `compatible=bluetooth,n88`, скорость 3000000, BD_ADDR `20:7D:74:58:4E:49`.
- HCI Read Local Version: Broadcom (`0x000F`), HCI/LMP 3.0, revision `0x00DD`, LMP subversion `0x610D`. Read BD_ADDR совпал с IORegistry. HCI Reset status `0x00`.
- После захвата `BTServer` снова запущен, SSH по Wi-Fi жив. Откат launchd пережил закрытие SSH в сухом прогоне.
- HID на Debian 13 / BlueZ 5.82: сопряжение Just Works, узлы `Onyx Keyboard` и `Onyx Mouse`. Пришли `KEY_A` и `REL_X` 32. Стек после теста возвращён.
- `onyxd` слушает `/var/run/onyx.sock`. Приложение по `uiopen onyx://` доходит до `state waiting`. `killall Onyx` возвращает `BTServer`. Второй запуск в том же процессе демона тоже возвращает стек. Снимок 1024×768: имя, режимы, статус.
- `uiopen` есть, `open` нет.
- `dpkg -i` по Wi-Fi, `uiopen onyx://` запустил `/Applications/Onyx.app/Onyx` от `mobile`. Крэшей нет. Бинарь: armv7 + arm64, `LC_VERSION_MIN_IPHONEOS` 9.0.

## Дальше

1. Клавиатура на экране в обеих ориентациях, иконки SF Symbols. Дальше: отчёт с клавиши на хост, затем тач-зона.

## Допущения

- Маркетинговое имя чипа по LMP subversion `0x610D` не сопоставлено. В коде не задаётся. Скорость UART читается из IORegistry.
- Кабельная установка через `make install` на `127.0.0.1` не используется: `install.exec` не передаёт `HostKeyAlgorithms=+ssh-rsa`. Запасной путь — `scp`/`dpkg` тем же ssh, что и для кабеля.

## Открытые вопросы

Нет.
