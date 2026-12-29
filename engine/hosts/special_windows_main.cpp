#define SDL_MAIN_HANDLED
#include "../recompiled/special/runtime.hpp"
#include "../platform/window/sdl_host.hpp"
#include "../platform/window/native_widgets.hpp"
#include "../platform/compat/save_files.hpp"
#include "../platform/special_subtitle_files.hpp"
#include "../platform/subtitle_font.hpp"
#include <SDL.h>
#include <filesystem>
#include <iostream>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

namespace {
std::filesystem::path detect_resource_root(const std::filesystem::path& base) {
    for (const auto& root : {base, base / "res", base.parent_path() / "res"}) {
        std::error_code error;
        if (!std::filesystem::is_directory(root, error)) continue;
        for (const auto& item : std::filesystem::directory_iterator(root, error)) {
            auto extension = item.path().extension().string();
            for (auto& c : extension) {
                if (c >= 'A' && c <= 'Z') c = char(c + 32);
            }
            if (extension == ".pak" && item.is_regular_file(error)) return root;
        }
    }
    return {};
}
}

int main(int argc, char** argv) {
    try {
        SDL_SetMainReady();
        char* value = SDL_GetBasePath();
        if (!value) throw std::runtime_error(SDL_GetError());
        std::filesystem::path base;
        try {
            base = std::filesystem::u8path(value);
            SDL_free(value);
        } catch (...) {
            SDL_free(value);
            throw;
        }

        wa2::host::Startup startup;
        wa2::window::SdlHostOptions options;
        std::filesystem::path save_root;
        bool has_root = false;
        bool has_report = false;

        std::vector<std::string_view> arguments;
        for (int n = 1; n < argc; ++n) arguments.emplace_back(argv[n]);

        for (std::size_t n = 0; n < arguments.size(); ++n) {
            const std::string argument(arguments[n]);
            if (argument == "--root" && n + 1 < arguments.size()) {
                startup.options.data_root = std::filesystem::u8path(arguments[++n]);
                has_root = true;
            } else if (argument == "--save-dir" && n + 1 < arguments.size()) {
                save_root = std::filesystem::u8path(arguments[++n]);
            } else if (argument == "--report" && n + 1 < arguments.size()) {
                startup.report_file = std::filesystem::u8path(arguments[++n]);
                has_report = true;
            } else if (argument == "--language" && n + 1 < arguments.size()) {
                startup.language.language = wa2::resource::parse_language(std::string(arguments[++n]));
            } else if (argument == "--limit-60-fps") {
                options.limit_60_fps = true;
            } else if (argument == "--no-chinese-subtitles") {
                startup.language.chinese_subtitles = false;
            } else if (argument == "--chinese-subtitles") {
                startup.language.chinese_subtitles = true;
            } else if (argument == "--help") {
                std::cout
                    << "WHITE ALBUM2 Special Contents (macOS ARM64 native)\n"
                    << "Usage: WA2_Special_macOS_arm64 --root <SC resource dir> [options]\n"
                    << "  --root <dir>             Path to Special Contents PAK resource directory\n"
                    << "  --save-dir <dir>         Store saves, INI files and default runtime report outside the resource root\n"
                    << "  --report <file>          Write runtime JSON report to a custom path\n"
                    << "  --language <tag>         zh-CN (default) | ja-JP | en-US\n"
                    << "  --limit-60-fps           Cap presentation at 60 FPS\n"
                    << "  --chinese-subtitles      Enable supplementary audio drama subtitles (default)\n"
                    << "  --no-chinese-subtitles   Disable supplementary audio drama subtitles\n"
                    << "  --help                   Show this help message\n";
                return 0;
            } else {
                throw std::runtime_error("Unknown launch argument: " + argument);
            }
        }

        if (!has_root) {
            startup.options.data_root = detect_resource_root(base);
            if (startup.options.data_root.empty()) {
                throw std::runtime_error("Supply --root with your Special Contents resource directory");
            }
        }

        wa2::resource::validate_language_resources(
            startup.language, wa2::resource::ResourceTitle::special_contents);
        startup.options.data_root = std::filesystem::weakly_canonical(startup.options.data_root);

        if (startup.language.chinese_subtitles) {
            startup.captions = wa2::platform::special_subtitle_files(
                startup.options.data_root, startup.language.language, wa2::platform::subtitle_glyphs);
        }

        if (!save_root.empty()) {
            std::filesystem::create_directories(save_root);
            save_root = std::filesystem::weakly_canonical(save_root);
        }
        const auto mutable_root = save_root.empty() ? startup.options.data_root : save_root;
        startup.files = wa2::platform::compat::local_files(mutable_root);
        startup.options.allow_file_write = true;
        if (!has_report) {
            startup.report_file = mutable_root / "wa2-special-runtime.json";
        }

        options.widgets = wa2::window::native_widgets();
        startup.window = wa2::window::sdl_host(std::move(options));
        return int(wa2::special::run(std::move(startup)));
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        SDL_ShowSimpleMessageBox(
            SDL_MESSAGEBOX_ERROR, "WA2 Special Contents", error.what(), nullptr);
        return 1;
    }
}
