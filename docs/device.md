# Устройство iPad2,4

Проверено на iPad2,4, iOS 9.3.5 (13G36). `hw.machine` = `iPad2,4`, `hw.model` = `K93aAP`, ядро `Darwin 15.6.0 RELEASE_ARM_S5L8942X`.

## Wi-Fi

Каталог прошивки: `/usr/share/firmware/wifi/4329c0/`.

SROM `/usr/share/firmware/wifi/4329c0/second.txt`:

| Поле | Значение |
|---|---|
| vendid | `0x14e4` (Broadcom) |
| devid | `0x432e` (BCM4329) |
| boardtype | `0x509` |
| boardrev | `0x11` |
| sromrev | `3` |
| xtalfreq | `37400` |

## Bluetooth

Каталога `/usr/share/firmware/bluetooth` нет. `ioreg` в системе нет. Идентификатор Bluetooth-контроллера по HCI не прочитан. В коде модель чипа константой не задаётся.

Узлы, проверено `ls -l`:

| Узел | Права |
|---|---|
| `/dev/uart.bluetooth` | `crw-rw-rw-` |
| `/dev/tty.bluetooth` | `crw-rw-rw-` |
| `/dev/cu.bluetooth` | `crw-rw-rw-` |
| `/dev/btreset` | `c------r--` |
| `/dev/btwake` | `c------r--` |

После загрузки работают `/usr/sbin/BTServer` и `/usr/sbin/BlueTool -R`. Исполняемый файл BlueTool: `/usr/sbin/BlueTool`.

LaunchDaemons:

- `/System/Library/LaunchDaemons/com.apple.BTServer.plist`
- `/System/Library/LaunchDaemons/com.apple.BTServer.le.plist`
- `/System/Library/LaunchDaemons/com.apple.BTServer.avrcp.plist`
- `/System/Library/LaunchDaemons/com.apple.BTServer.map.plist`
- `/System/Library/LaunchDaemons/com.apple.BTServer.pbap.plist`
- `/System/Library/LaunchDaemons/com.apple.BlueTool.plist`

## Прочее

`/usr/bin/uiopen` есть. `open` нет.
