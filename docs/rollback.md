# Откат захвата Bluetooth

Перед захватом чипа на iPad запускается задание launchd, которое не является дочерним процессом SSH. Каталог задания — `/var/root`, не `/Library/LaunchDaemons`: launchd не подхватывает его после перезагрузки. Ключ `-w` не используется.

Файлы:

- `/var/root/com.fuckyouryan.onyx.rollback.plist`, `RunAtLoad` = true
- `/var/root/onyx-rollback.sh`

Скрипт ждёт заданное число секунд, останавливает `onyxd`, выполняет `launchctl load /System/Library/LaunchDaemons/com.apple.BTServer.plist` и выгружает само задание.

Загрузка:

```
launchctl load /var/root/com.fuckyouryan.onyx.rollback.plist
```

Проверено на iPad2,4, iOS 9.3.5: задание остаётся в `launchctl list` после закрытия SSH. Сухой прогон (сон 20 с, запись в лог, без остановки `BTServer`) сработал после закрытия SSH и сам снял задание. В захвате HCI задание было вооружено на 100 с и снято пробником после возврата стека.
