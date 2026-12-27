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

Каталога `/usr/share/firmware/bluetooth` нет. В коде модель чипа константой не задаётся.

HCI Read Local Version Information, проверено `onyx-hci` на этом устройстве после `BlueTool -F boot`, `BlueTool -F init` и `device -D -S`. Ответ Command Complete, status `0x00`:

| Поле | Значение |
|---|---|
| HCI Version | `0x05` (3.0) |
| HCI Revision | `0x00DD` |
| LMP Version | `0x05` (3.0) |
| Manufacturer | `0x000F` (Broadcom) |
| LMP Subversion | `0x610D` |

Read BD_ADDR вернул `20:7D:74:58:4E:49`, совпадает с `local-mac-address`. HCI Reset вернул status `0x00`.

`BlueTool -F boot` на этом устройстве сам открывает `com.apple.uart.bluetooth` на 115200 и шлёт HCI Reset. Следующий `device -D -S` открывает тот же узел на `transport-speed` (3000000). Команда `bcm -b` не посылалась.

После закрытия netgraph-сокета и `/dev/btwake` и `launchctl load` перечисленных джобов `BTServer` снова запущен. SSH по Wi-Fi за этот захват не оборвался. `power off` и `/dev/btreset` не использовались.

Узел `bluetooth`, прочитан `onyx-btinfo` из IORegistry на этом устройстве:

| Поле | Значение |
|---|---|
| Путь | `IODeviceTree:/arm-io@3FB00000/uart3@2800000/bluetooth` |
| Родитель | `uart3@2800000`, драйвер `AppleSamsungSerial` |
| `compatible` | `bluetooth,n88` |
| `IOTTYBaseName` | `bluetooth` |
| `local-mac-address` | `20:7D:74:58:4E:49` |
| `vendor-id` | `0x05AC` (Apple, не Broadcom) |
| `product-id` | `0x129F` |
| `transport-speed` | `3000000` |
| `transport-encoding` | `3` |
| `coex` | `2` |
| `HiddenPort` | true |

`vendor-id` и `product-id` здесь — идентификаторы узла Apple, не HCI vendor/product контроллера. MAC Wi-Fi на том же модуле: `20:7D:74:58:4E:48` (`AppleBCMWLANCore.IOMACAddress`).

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
