# HID на хосте

Проверено: iPad2,4, iOS 9.3.5, против Debian 13, BlueZ 5.82, контроллер `04:7F:0E:40:BC:E7`.

После захвата чипа и возврата HCI контроллер объявляется так:

| Параметр | Значение |
|---|---|
| Class of Device | `0x0025C0` (`C0 25 00`) |
| Local Name | `Onyx` |
| Scan Enable | `0x03` |
| Simple Pairing Mode | `0x01` |
| IO Capability | `0x03` NoInputNoOutput |
| AuthReq | `0x04` |
| Link key type | `4` |

Сопряжение Just Works. Ключ сохраняется в `/var/root/onyx-linkkey` (6 байт адреса, 16 байт ключа, 1 байт типа) и отдаётся на Link Key Request.

L2CAP PSM: SDP `0x0001`, HID control `0x0011`, HID interrupt `0x0013`. Если в Configuration Request нет MTU, принимать `672`, не `48`. SDP Service Search Attribute Response с записью HID (атрибут `0x0206`, type `0x22`) должен уместиться в один ответ либо идти с continuation. Усечённый ответ без continuation BlueZ повторяет, HID-каналы не открываются.

Input report на interrupt, заголовок `0xA1`:

| Report ID | Payload |
|---|---|
| `0x01` | modifiers, reserved, 6 keycodes |
| `0x02` | buttons, X, Y, wheel, pan |
| `0x03` | consumer usage, uint16 LE |

На хосте появились `/dev/input/event*` с именами `Onyx Keyboard` и `Onyx Mouse`. Дошли `EV_KEY` code 30 (`KEY_A`) value 1/0 и `EV_REL` code 0 (`REL_X`) value 32. После закрытия сокета и `launchctl load` `BTServer` снова запущен, SSH по Wi-Fi жив.
