# Захват контроллера

Проверено на iPad2,4, iOS 9.3.5, один цикл. SSH по Wi-Fi за этот цикл не оборвался. `BTServer` после возврата стека снова запущен.

HCI идёт через netgraph-сокет `com.apple.uart.bluetooth`. `/dev/tty.bluetooth` и `/dev/uart.bluetooth` для HCI не используются.

32-bit, этот iPad (armv7, не `__LP64__`):

| Параметр | Значение |
|---|---|
| `socket` | `PF_NETGRAPH` = 32, `SOCK_STREAM`, `NG_CONTROL` = 2 |
| `ioctl` | `0xC0644E03`, имя `com.apple.uart.bluetooth` |
| `connect` | `sockaddr_ng`: family 32, subtype `0x02`, node = result ioctl |
| `getsockopt` / `setsockopt` | level `SO_ACCEPTCONN`, opt `0x402C7413` / `0x802C7414` |
| `c_cflag` | `0x00038b00` |
| скорость | `transport-speed` из IORegistry, здесь 3000000 |

64-bit opt `0x40487413` / `0x80487414` на этом устройстве не применялись.

Порядок, который поднял HCI и вернул стек:

1. `launchctl unload` существующих plist: `com.apple.BTServer`, `.le`, `.avrcp`, `.map`, `.pbap`, `com.apple.BlueTool`.
2. `killall -9` BlueTool, BTServer, BTLEServer, BTAvrcp, BTMap, BTPbap, bluetoothd.
3. `/usr/sbin/BlueTool -F boot`
4. `/usr/sbin/BlueTool -F init`
5. Интерактив BlueTool: `device -D -S`, `wake on`, `bcm -a` с `local-mac-address`, `bcm -s 0x01,0x00,0x00,0x01,0x01,0x00,0x01,0x00,0x00,0x00,0x00,0x01`, `msleep 50`, `wake off`, `quit`. `bcm -b` не посылался.
6. `open("/dev/btwake")`, пауза 10 мс.
7. Открыть netgraph, HCI Reset, Read Local Version Information, Read BD_ADDR.
8. Закрыть сокет и `/dev/btwake`.
9. `launchctl load` в обратном порядке: BlueTool первым, `BTServer` последним.

Не использовались: `power off`, `/dev/btreset`, `/dev/btpoweroff`.

`BlueTool -F boot` сам открывает `com.apple.uart.bluetooth` на 115200 и шлёт HCI Reset. `device -D -S` открывает тот же узел на 3000000.
