# OliOS

**OliOS** — персональная Arch Linux-система с KDE Plasma 6, Wayland, Caelestia KDE, Mayonnaise RU и загрузчиком rEFInd Glassy.

## Установка на ПК

Установщик предназначен для первого приватного развёртывания на компьютере владельца проекта. Он рассчитан на UEFI/GPT, внутренний диск, существующий EFI-раздел Windows и отдельный раздел OliOS примерно 87,45 GB.

1. Загрузись с официального Arch Linux ISO в режиме UEFI.
2. Подключи интернет.
3. Скачай и запусти установщик:

```bash
curl -fL --retry 3 https://raw.githubusercontent.com/Oliray-ka/FOR-ME/main/install.sh -o /tmp/olios-install.sh && bash /tmp/olios-install.sh
```

**Перед настоящей установкой обязательно сначала выполни проверку:**

```bash
bash /tmp/olios-install.sh --dry-run
```

Проверка покажет выбранный раздел и Windows EFI. Она не форматирует диски и не запускает pacstrap, но обновит временную Arch Live-среду и подключит EFI-раздел только для чтения.

Во время установки будут запросы на имя пользователя, пароль, часовой пояс и подтверждение форматирования. Для форматирования нужно ввести точную строку `FORMAT /dev/...`.

Подробности: [installer/README.md](installer/README.md).

## Состав первой версии

- Arch Linux x86_64, штатное ядро Arch Linux.
- KDE Plasma 6 + Wayland, SDDM как единственный активный менеджер входа.
- ext4 для системного раздела, rEFInd + Glassy в существующем Windows EFI.
- AMD Mesa/RADV и multilib, Intel graphics/media stack для встроенной графики.
- NetworkManager + iwd, PipeWire, Bluetooth, CUPS, zram (до 4 GiB) и периодический fstrim для SSD/NVMe, Flatpak/Flathub и Discover.
- Mayonnaise RU как набор приложений по умолчанию для папок и мультимедиа.
- Полная Caelestia KDE с OliOS Lock Screen overlay; мастер запускается при первом входе в Plasma (Wayland).
- Thorium Browser — отдельный шаг AUR после установки Caelestia.

## Важные ограничения

- Установщик **не переразмечает диск**. Он форматирует только выбранный раздел OliOS. Windows EFI и Windows Boot Manager сохраняются.
- Старые Linux UEFI-записи предлагаются к удалению по одной. Старые файлы загрузчиков на EFI автоматически не удаляются.
- При запуске Caelestia потребуется пройти её пользовательский мастер. Для первой настройки нужно выбрать сеанс **Plasma (Wayland)**.
- CachyOS kernel пока не подключён: для первого запуска используется штатный Arch kernel.
- GitHub Actions проверяет синтаксис Bash, ShellCheck, список пакетов и отдельные шаги интеграции. Это не заменяет тестирование реальной загрузки, графического входа, lock/unlock и игр на целевом ПК.

## Репозиторий

- `install.sh` — основной установщик из Arch Live ISO.
- `olios-components/` — подключение компонентов к новой системе.
- `mayonnaise-ru-overlay/` — русифицированные приложения Mayonnaise.
- `caelestia-kde-overlay/` — первый запуск полной Caelestia KDE.
- `caelestia-lockscreen-overlay/` — OliOS Lock Screen overlay.
- `.github/workflows/` — CI-проверки.

