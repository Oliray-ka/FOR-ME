# Mayonnaise — Russian localization overlay

Русский слой локализации для upstream-проекта [egely1337/mayonnaise](https://github.com/egely1337/mayonnaise).

Это не форк и не готовый бинарный пакет: overlay добавляет локализационный helper, словарь русских строк и патчер, который подключает перевод к общим UI-виджетам и названиям приложений.

## Применение

```bash
git clone https://github.com/egely1337/mayonnaise.git
cd mayonnaise
python3 ../FOR-ME/mayonnaise-ru-overlay/tools/apply-russian.py .
cmake -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build -j2
```

Запуск с русским языком:

```bash
LANG=ru_RU.UTF-8 ./build/applications/finder/finder
```

Для принудительного выбора языка:
- `MAYO_LANGUAGE=ru` — русский;
- `MAYO_LANGUAGE=en` — оригинальные английские строки.

Без переменной `MAYO_LANGUAGE` язык определяется по `LC_ALL`, `LC_MESSAGES`, `LANGUAGE` и `LANG`.

## Состав

- `include/mayonnaise/i18n.hpp` — интерфейс переводчика;
- `src/core/i18n.cpp` — словарь и выбор языка;
- `tools/apply-russian.py` — подключение overlay к чистому checkout.

Это начальный community-перевод: новые или отсутствующие в словаре строки остаются на английском. Полная сборка upstream-приложений должна быть проверена отдельно.

Upstream Mayonnaise распространяется под GPL-3.0. При распространении модифицированной сборки сохраняйте оригинальные лицензии и уведомления.
