#include "shell.hpp"
#include "codepage.hpp"
#include <SDL.h>

namespace wa2::platform::compat {
ShellServices native_shell_services(const std::filesystem::path&) {
    return {
        [](const FileRequest&) -> std::optional<std::filesystem::path> {
            return std::nullopt;
        },
        [](std::u16string_view target, std::u16string_view verb) {
            if (verb != u"open" && verb != u"explore") return false;
            const auto encoded = encode_text(65001, target).bytes;
            const std::string url(encoded.begin(), encoded.end());
            if (!url.starts_with("https://") && !url.starts_with("http://") && !url.starts_with("mailto:"))
                return false;
            return SDL_OpenURL(url.c_str()) == 0;
        }
    };
}
}
