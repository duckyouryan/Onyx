# Onyx

Джейлбрейкнутое iOS-устройство становится обычной Bluetooth-клавиатурой и мышью для любого хоста.
Приложение при работе временно забирает Bluetooth-чип у штатного стека, а при выходе возвращает его обратно.

## Использование

1. Открой Onyx, задай имя устройства и режим: клавиатура, тачпад или оба.
2. На хосте добавь Bluetooth-устройство.
3. Печатай на экранной клавиатуре, води пальцем по тач-зоне: движение — курсор, тап одним пальцем — левый клик, двумя — правый клик, двумя с движением — скролл.

Круглая кнопка в правом верхнем углу клавиатуры открывает сессионное меню: переключение режима, действия питания, отключение.

## Сборка

Нужны Theos и SDK iPhoneOS 11.4. Сборка — armv7 + arm64.

```sh
export THEOS=$HOME/theos
make package                  # debug .deb в packages/
make FINALPACKAGE=1 package   # релизный .deb
THEOS_DEVICE_IP=<device_ip> make install
```

Иконки клавиш растеризуются из SF Symbols своим скриптом:

```sh
python3 scripts/raster_symbols.py <папка-с-svg> <иконка> [<иконка> ...]
# например: python3 scripts/raster_symbols.py ~/sf-symbols/regular sun.min sun.max
```

## Структура

- `src/` — приложение и экранная клавиатура
- `daemon/onyxd.c`, `tools/hid_probe.c` — Bluetooth/HID-стек (HCI, L2CAP, SDP, HID)
- `layout/` — launchd-плейлист демона и postinst
- `scripts/` — генерация иконок, патч минимальной версии iOS, откат Bluetooth
- `docs/` — заметки по железу и протоколам
