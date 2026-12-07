#pragma once

#include <string>
#include <string_view>

namespace mayo {

// Translate a built-in UI string according to the active locale.
[[nodiscard]] std::string tr(std::string_view message);
[[nodiscard]] bool isRussianLocale();

} // namespace mayo
