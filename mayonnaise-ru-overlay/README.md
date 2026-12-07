# Mayonnaise — Russian localization for Arch Linux / OliOS

Русский слой локализации для upstream-проекта [egely1337/mayonnaise](https://github.com/egely1337/mayonnaise).

Скрипты не скачивают готовый чужой бинарник: они берут закреплённую ревизию исходников, встраивают перевод в исходники приложений, собирают комплект под Arch Linux и устанавливают его как обычный пакет pacman.

## Установка во время установки OliOS из обычного Arch ISO

После установки базовой системы в `/mnt` (то есть после `pacstrap`, настройки `/mnt/etc` и до перезагрузки) запусти из live-системы Arch:

```bash
curl -fsSL https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main/mayonnaise-ru-overlay/install-from-live.sh \
  -o /tmp/install-mayonnaise-from-live.sh
bash /tmp/install-mayonnaise-from-live.sh /mnt
```

Скрипт спросит, устанавливать ли Mayonnaise. При согласии он загрузит второй скрипт внутрь целевой системы, выполнит его через `arch-chroot /mnt`, соберёт Arch-пакет `mayonnaise-russian` и установит его через `pacman -U`.

Для автоматического вызова из основного `install.sh`:

```bash
OLIOS_MAYONNAISE_AUTO=1 MAYONNAISE_JOBS=2 \
  bash /tmp/install-mayonnaise-from-live.sh /mnt
```

Если пользователь выбрал Mayonnaise в основном установщике, передавай `OLIOS_MAYONNAISE_AUTO=1`. Если сборка тяжёлая для машины, поставь `MAYONNAISE_JOBS=1`; по умолчанию используется два параллельных задания.

## Установка в уже установленном Arch Linux

```bash
curl -fsSL https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main/mayonnaise-ru-overlay/install-arch.sh \
  -o /tmp/install-mayonnaise-russian.sh
sudo bash /tmp/install-mayonnaise-russian.sh
```

## Что устанавливается

Один пакет `mayonnaise-russian`, включающий все upstream-приложения: Finder, Terminal, Task Manager, Photos, Video Player, System Settings, Calculator и Music. Оригинальные KDE-приложения не удаляются и ассоциации файлов не меняются.

Сборка использует официальные пакеты Arch Linux, не требует AUR. Исходники Mayonnaise фиксированы на ревизии `9eccbfe2f4411ea8766305ef76eaa23afdd112be`.

## Файлы

- `tools/apply-russian.py` — добавляет слой локализации и подключает его к общим UI-виджетам;
- `tools/translate-source.py` — заменяет известные английские надписи непосредственно в исходниках и добавляет русские поля в desktop-файлы;
- `install-arch.sh` — сборка и установка pacman-пакета в Arch Linux;
- `install-from-live.sh` — вызов установки из Arch ISO в установленную систему под `/mnt`.

## Текущие ограничения

Это начальный перевод сообщества, а не официальная локализация upstream. Строки, которых нет в словаре, могут остаться английскими. Сборку и все приложения нужно проверить на реальной системе перед тем, как менять приложения по умолчанию.

Upstream Mayonnaise распространяется под GPL-3.0; при распространении модифицированной сборки сохраняй оригинальные лицензии и уведомления. Inter font license также включается в пакет.
