# OliOS install-time desktop components

Единая точка входа для установки дополнительных компонентов после развёртывания базовой Arch-системы в `/mnt`.

## Порядок вызова

Основной `install.sh` OliOS должен:

1. Установить Arch Linux и все основные пакеты в целевой root.
2. Установить KDE Plasma 6, Wayland и пользовательские системные зависимости.
3. Создать первого пользователя.
4. Смонтировать целевой root в `/mnt`.
5. Вызвать этот модуль до перезагрузки.

Пример из официальной Arch Live-среды:

```bash
curl -fsSL \
  https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main/olios-components/install-from-live.sh \
  -o /tmp/olios-install-components.sh

bash /tmp/olios-install-components.sh /mnt oli
```

Здесь `oli` — логин, созданный основным установщиком. Скрипт проверяет, что пользователь существует в целевой системе. Компоненты выполняются независимо: ошибка Mayonnaise не мешает попытке установить Caelestia и наоборот. При сбое необязательного модуля скрипт завершает работу с кодом `1`; основной `install.sh` должен вызывать его в блоке `if ! ...; then` и продолжать базовую установку OliOS, записав предупреждение.

## Что устанавливается

По умолчанию:

- русифицированный Mayonnaise как pacman-пакет;
- standalone OliOS Lock Screen устанавливается как fallback KDE ScreenLocker greeter;\n- полная Caelestia KDE подготавливается для первого графического входа и встраивает тот же OliOS overlay в свой greeter package. При первом графическом входе откроется официальный мастер установки оболочки.

Специальные шрифты Material Symbols Rounded и JetBrains Mono Nerd входят в базовый набор OliOS. Полный Caelestia setup также добавляет свой набор AUR-зависимостей.

Можно отключить этапы переменными:

```bash
OLIOS_INSTALL_MAYONNAISE=0 \
OLIOS_INSTALL_CAELESTIA_LOCKSCREEN=1 \
bash /tmp/olios-install-components.sh /mnt oli
```

Параллельность сборки настраивается через `MAYONNAISE_JOBS` и `OLIOS_CAELESTIA_JOBS`.

## Важные требования

- Интернет должен быть доступен в Live-среде и внутри `arch-chroot`.
- KDE Plasma 6 и Wayland должны быть установлены до Caelestia. Полная оболочка запускается только после первого входа в графический сеанс: её upstream setup настраивает пользовательские службы и рабочий стол, поэтому не запускается из chroot.
- Этот набор не форматирует, не переразмечает и не монтирует диски.
- Главный `install.sh` находится в корне репозитория; этот модуль подключается к нему после установки базовой системы.


Полная интеграция описана в [`caelestia-kde-overlay`](../caelestia-kde-overlay/README.md). На первом входе используется закреплённая версия upstream Caelestia KDE; мастер работает от обычного пользователя, использует AUR через `yay` и может запросить sudo. В мастере нужно проверить выбор дополнительных KDE-приложений и SDDM-темы. rEFInd остаётся загрузчиком OliOS.
