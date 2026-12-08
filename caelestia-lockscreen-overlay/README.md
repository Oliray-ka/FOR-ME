# OliOS Caelestia KDE Lock Screen

OliOS-адаптация экрана блокировки Caelestia KDE. Поддерживаемый сценарий — встраивание в полную Caelestia KDE. Отдельная установка пакета не активирует его.

## Что именно устанавливается

- Оригинальный KDE lockscreen Caelestia из закреплённой ревизии
  `b6ec5e56e9ecc8c6b7fea44bb0b1c74265a3a259`.
- QML-модули, необходимые этому экрану: Caelestia plugin modules и M3Shapes.
- KDE Plasma KPackage с ID `olios-caelestia.desktop`.
- Небольшой IPC-адаптер для пустых media/notification snapshots, потому что Quickshell Caelestia в OliOS не устанавливается.
- Google Sans Flex (в комплекте с upstream lockscreen). Для иконок и моноширинного текста пакет использует официальные Arch-пакеты `ttf-material-symbols-variable` и `ttf-jetbrains-mono-nerd` из Extra. Шрифт Rubik не требуется: в заголовках и карточках используется поставляемый upstream Google Sans Flex.

При отдельной установке **не устанавливаются:** Caelestia Quickshell shell, панели, лаунчер, настройки Nexus, SDDM theme, автозапуск Quickshell и конфигурация всего рабочего стола. Для полной оболочки используется отдельный модуль [`caelestia-kde-overlay`](../caelestia-kde-overlay/README.md); он встраивает эти же файлы локскрина в upstream-пакет `caelestia.desktop`.

Сборка CMake явно ограничена `ENABLE_MODULES=plugin;m3shapes`. Это собирает QML/C++ runtime-модули, которые использует lockscreen, но не основной Caelestia shell.

## Установка из официального Arch ISO

Сначала основной установщик OliOS должен установить Arch, KDE Plasma 6, Wayland и создать пользователя. Затем из Live-среды:

```bash
curl -fsSL \
  https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main/caelestia-lockscreen-overlay/install-from-live.sh \
  -o /tmp/install-caelestia-lockscreen.sh

bash /tmp/install-caelestia-lockscreen.sh /mnt <username>
```

Команда принимает уже существующего пользователя целевой системы. Скрипт собирает и устанавливает пакет через pacman, но намеренно НЕ переключает на него Plasma ShellPackage.

При вызове из основного установщика можно использовать:

```bash
bash /tmp/install-caelestia-lockscreen.sh /mnt oli
```

Заменить `oli` на логин, созданный основным установщиком.

## Установка в уже установленном Arch

```bash
curl -fsSL \
  https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main/caelestia-lockscreen-overlay/install-arch.sh \
  -o /tmp/install-caelestia-lockscreen.sh

sudo OLIOS_LOCKSCREEN_USER="$USER" bash /tmp/install-caelestia-lockscreen.sh
```

## Включение

Не включай standalone-пакет через `ShellPackage`: в KDE эта настройка выбирает **всю оболочку Plasma**, а standalone-пакет содержит только QML экрана блокировки. Его выбор может оставить рабочий стол без `main.qml` и обычной панели.

В OliOS overlay автоматически встраивается в полную upstream Caelestia KDE при первом графическом входе через `/usr/local/bin/olios-caelestia-first-run`. Только полный пакет `caelestia.desktop` переключается в `ShellPackage`.

`enable-for-user.sh` намеренно завершается с предупреждением и не меняет конфигурацию Plasma.

## Важные ограничения

- Строки media и уведомлений отвечают пустым состоянием: для их полноценной синхронизации нужен запущенный Caelestia shell, который мы намеренно не ставим.
- Погода и системные карточки используют Caelestia.Services QML plugin.
- Авторизация остаётся на KDE ScreenLocker/PAM; собственная проверка пароля не реализуется.
- Сборка требует Qt 6.9+ и сети для получения закреплённых исходников и M3Shapes.
- Перед включением на основном ПК нужно проверить реальную блокировку/разблокировку в KDE Plasma 6. В CI проверяется сборка пакета, но не PAM-взаимодействие в графическом сеансе. Пакет не требует AUR и собирается только из официальных репозиториев Arch плюс закреплённые исходники Caelestia и M3Shapes.

## Upstream и лицензия

- Проект: https://github.com/caelestia-kde/caelestia
- Закреплённая ревизия: https://github.com/caelestia-kde/caelestia/commit/b6ec5e56e9ecc8c6b7fea44bb0b1c74265a3a259
- Лицензия исходного lockscreen и адаптированных QML-компонентов: GPL-3.0-or-later. При распространении сохраняются исходные уведомления и лицензия.
\n\nПолная интеграция OliOS теперь подготавливает полную Caelestia KDE для первого графического входа. В этом сценарии локскрин из overlay становится частью пакета `caelestia.desktop`; standalone-пакет `olios-caelestia.desktop` не активируется отдельно и не является fallback для рабочего стола.\n