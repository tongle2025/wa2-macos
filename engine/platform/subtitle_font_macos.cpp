#include "subtitle_font.hpp"
#include "file_io.hpp"
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>
#include <algorithm>
#include <cmath>
#include <sstream>
#include <stdexcept>

namespace wa2::platform {
std::vector<subtitles::GlyphMask> subtitle_glyphs(std::span<const char32_t> characters) {
    if (characters.empty() || characters.size() > 1536)
        throw std::runtime_error("Invalid subtitle character count");

    CFStringRef font_name = CFSTR("PingFang SC");
    CTFontRef base_font = CTFontCreateWithName(font_name, 26.0, nullptr);
    if (!base_font)
        base_font = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 26.0, nullptr);
    if (!base_font)
        throw std::runtime_error("Cannot create macOS subtitle font");

    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    std::vector<subtitles::GlyphMask> out;
    out.reserve(characters.size());

    for (const auto cp : characters) {
        if (cp > 0xffff || cp < 32 || (cp >= 0xd800 && cp <= 0xdfff)) {
            CGColorSpaceRelease(gray);
            CFRelease(base_font);
            std::ostringstream msg;
            msg << "System subtitle font cannot render U+" << std::hex << unsigned(cp);
            throw std::runtime_error(msg.str());
        }
        UniChar ch = static_cast<UniChar>(cp);
        CGGlyph glyph_id = 0;
        CTFontRef font = base_font;
        CTFontRef fallback = nullptr;
        if (!CTFontGetGlyphsForCharacters(font, &ch, &glyph_id, 1)) {
            CFStringRef s = CFStringCreateWithCharacters(kCFAllocatorDefault, &ch, 1);
            fallback = CTFontCreateForString(base_font, s, CFRangeMake(0, 1));
            CFRelease(s);
            if (fallback && CTFontGetGlyphsForCharacters(fallback, &ch, &glyph_id, 1)) {
                font = fallback;
            }
        }

        CGSize adv{};
        CTFontGetAdvancesForGlyphs(font, kCTFontOrientationHorizontal, &glyph_id, &adv, 1);
        CGRect bbox = CTFontGetBoundingRectsForGlyphs(font, kCTFontOrientationHorizontal, &glyph_id, nullptr, 1);

        const int x0 = int(std::floor(bbox.origin.x));
        const int y0 = int(std::floor(bbox.origin.y));
        const int x1 = int(std::ceil(bbox.origin.x + bbox.size.width));
        const int y1 = int(std::ceil(bbox.origin.y + bbox.size.height));
        const int w = std::clamp(x1 - x0, 0, 36);
        const int h = std::clamp(y1 - y0, 0, 36);

        subtitles::GlyphMask mask{x0, -y1, unsigned(w), unsigned(h), {}, float(std::clamp(adv.width, 0.0, 40.0))};
        if (w > 0 && h > 0) {
            mask.coverage.assign(std::size_t(w) * std::size_t(h), 0);
            CGContextRef ctx = CGBitmapContextCreate(mask.coverage.data(), size_t(w), size_t(h), 8, size_t(w), gray, kCGImageAlphaNone);
            if (ctx) {
                CGContextSetAllowsAntialiasing(ctx, true);
                CGContextSetShouldAntialias(ctx, true);
                CGContextSetGrayFillColor(ctx, 1.0, 1.0);
                CGPoint pos = CGPointMake(-double(x0), -double(y0));
                CTFontDrawGlyphs(font, &glyph_id, &pos, 1, ctx);
                CGContextRelease(ctx);
            }
        }
        if (fallback) CFRelease(fallback);
        out.push_back(std::move(mask));
    }

    CGColorSpaceRelease(gray);
    CFRelease(base_font);
    return out;
}

std::shared_ptr<const subtitles::Catalogue> subtitle_file(const std::filesystem::path& path) {
    auto source = open_resource_file(path);
    if (!source->size() || source->size() > subtitles::maximum_yaml_bytes)
        throw std::runtime_error("External sub.yaml must be nonempty and no larger than 1 MiB");
    std::vector<std::uint8_t> bytes(std::size_t(source->size()));
    source->read_at(0, bytes);
    return subtitles::compile_external(subtitles::parse_external(bytes), subtitle_glyphs);
}
}
