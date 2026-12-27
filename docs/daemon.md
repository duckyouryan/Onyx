# Демон и сокет

`onyxd` — root, launchd `com.fuckyouryan.onyxd`, бинарь `/usr/sbin/onyxd`. Сокет `/var/run/onyx.sock`, режим `0666`. Чип не захватывается, пока нет клиента.

Клиент пишет строки. До захвата читается `name <имя>`. Дальше:

| Команда | Действие |
|---|---|
| `stop` | отпустить клавиши, вернуть `BTServer` |
| `key <code> <0\|1>` | один HID-код в слот keycode |
| `mouse <dx> <dy>` | Report ID 2 |

Демон пишет `state starting`, `state waiting`, `state pairing`, `state connected`, `state idle`, `state error <причина>`.

Обрыв сокета, в том числе гибель приложения, отпускает клавиши и делает `launchctl load` джобов Bluetooth. `SIGPIPE` игнорируется. Флаг «стек уже возвращён» сбрасывается на каждую сессию: иначе второй клиент в том же процессе не поднимает `BTServer`.

При старте `onyxd` выполняет `launchctl load` джобов Bluetooth: стек возвращается после аварийного перезапуска демона. Таймер отката `com.fuckyouryan.onyx.rollback` загружается только пробником `onyx-hid`.

Проверено на iPad2,4, iOS 9.3.5: `uiopen onyx://` даёт `state waiting`, `killall Onyx` возвращает `BTServer`. Повторный запуск тоже возвращает стек. Снимок главного экрана: имя, три режима, статус «Запуск».
