#include "mayonnaise/i18n.hpp"

#include <cstdlib>
#include <string>
#include <string_view>
#include <unordered_map>

namespace mayo {
namespace {

bool startsWithRu(const char* value) {
    return value && value[0] == 'r' && value[1] == 'u';
}

const std::unordered_map<std::string_view, std::string_view>& translations() {
    static const std::unordered_map<std::string_view, std::string_view> map{
        {"Back", "Назад"},
        {"Forward", "Вперёд"},
        {"Cancel", "Отмена"},
        {"Close", "Закрыть"},
        {"Open", "Открыть"},
        {"Save", "Сохранить"},
        {"Delete", "Удалить"},
        {"Rename", "Переименовать"},
        {"Copy", "Копировать"},
        {"Cut", "Вырезать"},
        {"Paste", "Вставить"},
        {"Select All", "Выбрать всё"},
        {"Settings", "Настройки"},
        {"General", "Общие"},
        {"Appearance", "Внешний вид"},
        {"Language", "Язык"},
        {"English", "Английский"},
        {"Russian", "Русский"},
        {"Files", "Файлы"},
        {"Name", "Имя"},
        {"Size", "Размер"},
        {"Date Modified", "Дата изменения"},
        {"New Folder", "Новая папка"},
        {"Move to Trash", "Переместить в корзину"},
        {"Empty Trash", "Очистить корзину"},
        {"No Results", "Нет результатов"},
        {"No Recent Files", "Нет недавних файлов"},
        {"All files", "Все файлы"},
        {"Calculator", "Калькулятор"},
        {"Music", "Музыка"},
        {"Photos", "Фото"},
        {"Video Player", "Видеоплеер"},
        {"Task Manager", "Диспетчер задач"},
        {"Terminal", "Терминал"},
        {"Finder", "Файлы"},
        {"System Settings", "Системные настройки"},
        {"Process Name", "Имя процесса"},
        {"User", "Пользователь"},
        {"Threads", "Потоки"},
        {"State", "Состояние"},
        {"CPU Time", "Время ЦП"},
        {"Memory", "Память"},
        {"Memory Used", "Использовано памяти"},
        {"Running", "Выполняется"},
        {"Sleeping", "Ожидание"},
        {"Waiting", "Ожидает"},
        {"Unknown", "Неизвестно"},
        {"Add Folder…", "Добавить папку…"},
        {"Go to Folder…", "Перейти к папке…"},
        {"Force Quit", "Завершить принудительно"},
        {"Now Playing", "Сейчас играет"},
        {"No Music", "Нет музыки"},
        {"No Photos", "Нет фотографий"},
        {"No Videos", "Нет видео"},
        {"Copy Path", "Копировать путь"},
        {"Get Info", "Свойства"},
    };
    return map;
}

} // namespace

bool isRussianLocale() {
    if (const char* forced = std::getenv("MAYO_LANGUAGE")) {
        if (std::string_view(forced) == "ru") return true;
        if (std::string_view(forced) == "en") return false;
    }

    for (const char* key : {"LC_ALL", "LC_MESSAGES", "LANGUAGE", "LANG"}) {
        if (startsWithRu(std::getenv(key))) return true;
    }
    return false;
}

std::string tr(std::string_view message) {
    if (!isRussianLocale()) return std::string(message);
    const auto it = translations().find(message);
    return it == translations().end() ? std::string(message) : std::string(it->second);
}

} // namespace mayo
