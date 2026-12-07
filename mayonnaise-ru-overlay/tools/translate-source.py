#!/usr/bin/env python3
"""Replace known Mayonnaise UI literals with Russian in a clean source checkout."""
from pathlib import Path
import re
import sys

ROOT = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
if not (ROOT / "CMakeLists.txt").is_file():
    raise SystemExit("Pass the root of egely1337/mayonnaise")

# Exact UI literals only. C++ identifiers, comments and non-matching strings are untouched.
RU = {
    "Back":"Назад","Forward":"Вперёд","Cancel":"Отмена","Close":"Закрыть","Open":"Открыть",
    "Save":"Сохранить","Delete":"Удалить","Rename":"Переименовать","Copy":"Копировать",
    "Cut":"Вырезать","Paste":"Вставить","Select All":"Выбрать всё","Settings":"Настройки",
    "General":"Общие","Appearance":"Внешний вид","Language":"Язык","English":"Английский",
    "Russian":"Русский","Files":"Файлы","Name":"Имя","Size":"Размер",
    "Date Modified":"Дата изменения","New Folder":"Новая папка","Move to Trash":"Переместить в корзину",
    "Empty Trash":"Очистить корзину","No Results":"Ничего не найдено","No Recent Files":"Нет недавних файлов",
    "All files":"Все файлы","Calculator":"Калькулятор","Music":"Музыка","Photos":"Фото",
    "Video Player":"Видеоплеер","Task Manager":"Диспетчер задач","Terminal":"Терминал",
    "Finder":"Файлы","System Settings":"Системные настройки","Process Name":"Имя процесса",
    "User":"Пользователь","Threads":"Потоки","State":"Состояние","CPU Time":"Время ЦП",
    "Memory":"Память","Memory Used":"Использовано памяти","Running":"Работает",
    "Sleeping":"Спит","Waiting":"Ожидает","Unknown":"Неизвестно",
    "Add Folder…":"Добавить папку…","Add Folder to Library…":"Добавить папку в медиатеку…",
    "Go to Folder…":"Перейти к папке…","Force Quit":"Завершить принудительно",
    "Now Playing":"Сейчас играет","No Music":"Нет музыки","No Photos":"Нет фотографий",
    "No Videos":"Нет видео","Copy Path":"Копировать путь","Get Info":"Свойства",
    "New Tab":"Новая вкладка","Open in Terminal":"Открыть в терминале","Put Back":"Вернуть",
    "Put Back To":"Вернуть в","Quick Look":"Быстрый просмотр","Recently Added":"Недавно добавленные",
    "Recently Played":"Недавно воспроизведённые","Favorite Songs":"Избранные песни",
    "Add to Favorites":"В избранное","Remove from Favorites":"Убрать из избранного",
    "Add to Queue":"Добавить в очередь","Play Next":"Играть следующим","Play from Beginning":"Начать сначала",
    "Pause (Space)":"Пауза (Пробел)","Play (Space)":"Воспроизвести (Пробел)",
    "Previous (←)":"Предыдущая (←)","Next (→)":"Следующая (→)",
    "Open Images…":"Открыть изображения…","Open Video…":"Открыть видео…",
    "Open Folder…":"Открыть папку…","Open Link":"Открыть ссылку","Copy Link":"Копировать ссылку",
    "No subtitles":"Нет субтитров","No subtitles — drop an .srt file here":"Нет субтитров — перетащите сюда файл .srt",
    "Hardware decoding":"Аппаратное декодирование","Physical Memory":"Физическая память",
    "Load Average":"Средняя нагрузка","Memory Pressure":"Нагрузка на память",
    "CPU LOAD":"ЗАГРУЗКА ЦП","DISK ACTIVITY":"АКТИВНОСТЬ ДИСКА",
    "Bytes Read":"Прочитано байт","Bytes Written":"Записано байт",
    "Disk Read":"Чтение диска","Disk Written":"Запись на диск",
    "No folders":"Нет папок","No Favorites":"Нет избранного","No IPv4 address":"Нет IPv4-адреса",
    "Nothing is queued.":"Очередь пуста.","Other Users":"Другие пользователи",
    "My Processes":"Мои процессы","All Processes":"Все процессы","Active Processes":"Активные процессы",
    "Inspect Process (Enter)":"Сведения о процессе (Enter)","Quit Process (Delete)":"Завершить процесс (Delete)",
    "New window":"Новое окно","Ask before closing":"Спрашивать перед закрытием",
    "Open at Login":"Открывать при входе","Show Hidden Files":"Показывать скрытые файлы",
    "Sort by Name":"Сортировать по имени","Sort by Size":"Сортировать по размеру",
    "Sort by Date Modified":"Сортировать по дате изменения","Ascending":"По возрастанию",
    "Descending":"По убыванию","Search":"Поиск","Refresh":"Обновить","Apply":"Применить",
    "OK":"ОК","Yes":"Да","No":"Нет","Done":"Готово","Continue":"Продолжить",
    "Preferences":"Параметры","About":"О приложении","Quit":"Выход",
}

def cpp_replace(text: str) -> tuple[str, int]:
    count = 0
    # Match ordinary C++ string literals, including escaped characters.
    pattern = re.compile(r'"((?:\\.|[^"\\])*)"')
    def sub(m):
        nonlocal count
        value = m.group(1)
        translated = RU.get(value)
        if translated is None:
            return m.group(0)
        count += 1
        escaped = translated.replace("\\", "\\\\").replace('"', '\\"')
        return '"' + escaped + '"'
    return pattern.sub(sub, text), count

changed_files = 0
replacements = 0
for folder in ("src", "applications"):
    base = ROOT / folder
    if not base.exists():
        continue
    for path in base.rglob("*"):
        if path.suffix not in {".cpp", ".hpp"}:
            continue
        old = path.read_text(encoding="utf-8")
        new, n = cpp_replace(old)
        if n:
            path.write_text(new, encoding="utf-8")
            changed_files += 1
            replacements += n

# Add Russian desktop launcher metadata while keeping original Name/Comment.
desktop_names = {
    "io.github.egely1337.Mayonnaise.Finder.desktop": ("Mayo — Файлы", "Файловый менеджер", "Просматривать файлы и управлять ими"),
    "io.github.egely1337.Mayonnaise.Settings.desktop": ("Mayo — Настройки", "Системные настройки", "Настраивать рабочий стол, сеть, экран и звук"),
    "io.github.egely1337.Mayonnaise.TaskManager.desktop": ("Mayo — Диспетчер задач", "Системный монитор", "Просматривать процессы и нагрузку системы"),
    "io.github.egely1337.Mayonnaise.Terminal.desktop": ("Mayo — Терминал", "Терминал", "Работа с командной строкой"),
    "io.github.egely1337.Mayonnaise.Calculator.desktop": ("Mayo — Калькулятор", "Калькулятор", "Выполнять вычисления"),
    "io.github.egely1337.Mayonnaise.Music.desktop": ("Mayo — Музыка", "Музыкальный плеер", "Воспроизводить музыку"),
    "io.github.egely1337.Mayonnaise.Photos.desktop": ("Mayo — Фото", "Просмотр изображений", "Просматривать фотографии"),
    "io.github.egely1337.Mayonnaise.VideoPlayer.desktop": ("Mayo — Видеоплеер", "Видеоплеер", "Воспроизводить видео"),
}
desktop_changes = 0
for path in (ROOT / "applications").rglob("*.desktop"):
    vals = desktop_names.get(path.name)
    if not vals:
        continue
    text = path.read_text(encoding="utf-8")
    if "Name[ru]=" in text:
        continue
    for key, value in zip(("Name", "GenericName", "Comment"), vals):
        m = re.search(rf"^{key}=.*$", text, re.M)
        if m:
            text = text[:m.end()] + f"\n{key}[ru]={value}" + text[m.end():]
    path.write_text(text, encoding="utf-8")
    desktop_changes += 1

print(f"Russian replacements: {replacements} in {changed_files} C++ files; desktop launchers: {desktop_changes}.")
print("Unlisted strings remain in English; review and extend RU dictionary as needed.")
