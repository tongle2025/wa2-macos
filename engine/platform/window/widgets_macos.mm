#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#include <SDL.h>
#include <SDL_syswm.h>
#include "native_widgets.hpp"
#include "menu_update.hpp"
#include <algorithm>
#include <map>
#include <memory>
#include <mutex>
#include <stdexcept>
#include <string>
#include <vector>

namespace {

constexpr std::uint32_t kWmClose = 0x0010u;
constexpr std::uint32_t kWmCommand = 0x0111u;
constexpr std::uint32_t kWmHScroll = 0x0114u;
constexpr std::uint32_t kMftSeparator = 0x0800u;
constexpr std::uint32_t kMfsGrayed = 0x0003u;
constexpr std::uint32_t kMfsChecked = 0x0008u;

NSString* to_nsstring(std::u16string_view sv) {
    if (sv.empty()) return @"";
    return [[NSString alloc] initWithCharacters:reinterpret_cast<const unichar*>(sv.data())
                                         length:sv.size()];
}

// Clean Win32 menu/button mnemonics like "画面设置(&D)" or "&OK" for macOS UI.
NSString* clean_mnemonic(std::u16string_view sv) {
    std::u16string out;
    out.reserve(sv.size());
    for (std::size_t i = 0; i < sv.size(); ++i) {
        if (sv[i] == u'(' && i + 3 < sv.size() && sv[i + 1] == u'&' && sv[i + 3] == u')') {
            i += 3;
            continue;
        }
        if (sv[i] == u'&') {
            if (i + 1 < sv.size() && sv[i + 1] == u'&') {
                out.push_back(u'&');
                ++i;
            }
            continue;
        }
        if (sv[i] == u'\t') break; // drop Win32 accelerator hint after tab
        out.push_back(sv[i]);
    }
    return to_nsstring(out);
}

std::u16string from_nsstring(NSString* s) {
    if (!s || s.length == 0) return {};
    std::u16string out(s.length, u'\0');
    [s getCharacters:reinterpret_cast<unichar*>(out.data()) range:NSMakeRange(0, s.length)];
    return out;
}

class MacosWidgets;

} // namespace

@interface WA2FlippedView : NSView
@end
@implementation WA2FlippedView
- (BOOL)isFlipped { return YES; }
@end

@interface WA2MenuTarget : NSObject
@property (nonatomic, assign) MacosWidgets* owner;
- (void)menuItemClicked:(NSMenuItem*)sender;
@end

@interface WA2DialogController : NSObject <NSWindowDelegate, NSTextFieldDelegate>
@property (nonatomic, assign) MacosWidgets* owner;
@property (nonatomic, assign) uint32_t dialogToken;
@property (nonatomic, strong) NSPanel* panel;
@property (nonatomic, assign) BOOL updating;
- (void)buttonClicked:(NSButton*)sender;
- (void)sliderChanged:(NSSlider*)sender;
- (void)popupChanged:(NSPopUpButton*)sender;
@end

namespace {

class MacosWidgets final : public wa2::window::Widgets {
public:
    struct DialogRecord {
        wa2::window::DialogState state;
        WA2DialogController* controller{nil};
        std::map<std::uint32_t, NSView*> views;
    };

    NSWindow* main_window_{nil};
    std::uint32_t main_id_{0};
    WA2MenuTarget* menu_target_{nil};
    NSMenuItem* app_menu_item_{nil};
    std::map<std::uint32_t, wa2::window::MenuTemplate> menu_models_;
    std::map<std::uint32_t, std::unique_ptr<DialogRecord>> dialogs_;
    std::mutex event_mutex_;
    std::vector<wa2::window::Event> pending_;

    MacosWidgets() {
        menu_target_ = [[WA2MenuTarget alloc] init];
        menu_target_.owner = this;
    }

    ~MacosWidgets() override {
        @autoreleasepool {
            for (auto& [id, rec] : dialogs_) {
                if (rec->controller && rec->controller.panel) {
                    rec->controller.panel.delegate = nil;
                    [rec->controller.panel close];
                }
            }
            dialogs_.clear();
            menu_target_.owner = nullptr;
        }
    }

    void push_event(wa2::window::Event ev) {
        std::lock_guard<std::mutex> lock(event_mutex_);
        pending_.push_back(std::move(ev));
    }

    void on_menu_command(std::uint32_t cmd_id) {
        if (!main_id_ || !cmd_id) return;
        push_event({wa2::window::Event::Kind::message, main_id_, kWmCommand, cmd_id, 0});
    }

    void on_dialog_close(std::uint32_t dialog_token) {
        push_event({wa2::window::Event::Kind::message, dialog_token, kWmClose, 0, 0});
    }

    void on_control_button(std::uint32_t dialog_token, std::uint32_t ctrl_id, std::int32_t check_val, bool is_check_or_radio) {
        auto it = dialogs_.find(dialog_token);
        if (it == dialogs_.end() || it->second->controller.updating) return;
        auto& st = it->second->state;
        auto cit = std::find_if(st.controls.begin(), st.controls.end(),
            [&](const auto& c) { return c.definition.id == ctrl_id; });
        if (cit == st.controls.end()) return;
        if (is_check_or_radio) {
            wa2::window::Event ev{wa2::window::Event::Kind::check, dialog_token};
            ev.control = ctrl_id;
            ev.value = check_val;
            push_event(std::move(ev));
        }
        push_event({wa2::window::Event::Kind::message, dialog_token, kWmCommand, ctrl_id, cit->token});
    }

    void on_control_slider(std::uint32_t dialog_token, std::uint32_t ctrl_id, std::int32_t pos) {
        auto it = dialogs_.find(dialog_token);
        if (it == dialogs_.end() || it->second->controller.updating) return;
        auto& st = it->second->state;
        auto cit = std::find_if(st.controls.begin(), st.controls.end(),
            [&](const auto& c) { return c.definition.id == ctrl_id; });
        if (cit == st.controls.end()) return;
        wa2::window::Event ev{wa2::window::Event::Kind::position, dialog_token};
        ev.control = ctrl_id;
        ev.value = pos;
        push_event(std::move(ev));
        const std::uint32_t wp = (static_cast<std::uint32_t>(pos & 0xffff) << 16) | 5u; // SB_THUMBTRACK
        push_event({wa2::window::Event::Kind::message, dialog_token, kWmHScroll, wp, cit->token});
    }

    void on_control_selection(std::uint32_t dialog_token, std::uint32_t ctrl_id, std::int32_t sel) {
        auto it = dialogs_.find(dialog_token);
        if (it == dialogs_.end() || it->second->controller.updating) return;
        auto& st = it->second->state;
        auto cit = std::find_if(st.controls.begin(), st.controls.end(),
            [&](const auto& c) { return c.definition.id == ctrl_id; });
        if (cit == st.controls.end()) return;
        wa2::window::Event ev{wa2::window::Event::Kind::selection, dialog_token};
        ev.control = ctrl_id;
        ev.value = sel;
        push_event(std::move(ev));
        const std::uint32_t wp = (1u << 16) | (ctrl_id & 0xffffu); // LBN_SELCHANGE
        push_event({wa2::window::Event::Kind::message, dialog_token, kWmCommand, wp, cit->token});
    }

    void on_control_text(std::uint32_t dialog_token, std::uint32_t ctrl_id, NSString* text) {
        auto it = dialogs_.find(dialog_token);
        if (it == dialogs_.end() || it->second->controller.updating) return;
        auto& st = it->second->state;
        auto cit = std::find_if(st.controls.begin(), st.controls.end(),
            [&](const auto& c) { return c.definition.id == ctrl_id; });
        if (cit == st.controls.end()) return;
        wa2::window::Event ev{wa2::window::Event::Kind::text, dialog_token};
        ev.control = ctrl_id;
        ev.text = from_nsstring(text);
        push_event(std::move(ev));
        const std::uint32_t wp = (0x0300u << 16) | (ctrl_id & 0xffffu); // EN_CHANGE
        push_event({wa2::window::Event::Kind::message, dialog_token, kWmCommand, wp, cit->token});
    }

    void parent(SDL_Window* window, std::uint32_t source_window) override {
        main_id_ = source_window;
        if (!window) return;
        @autoreleasepool {
            SDL_SysWMinfo info{};
            SDL_VERSION(&info.version);
            if (SDL_GetWindowWMInfo(window, &info) && info.subsystem == SDL_SYSWM_COCOA) {
                main_window_ = info.info.cocoa.window;
                if (main_window_) {
                    // Match Windows/CrossOver sRGB color space so Display P3 Macs
                    // do not shift or desaturate the game's sRGB artwork.
                    [main_window_ setColorSpace:[NSColorSpace sRGBColorSpace]];
                    [main_window_ setCollectionBehavior:(main_window_.collectionBehavior | NSWindowCollectionBehaviorFullScreenPrimary)];
                    NSView* content = [main_window_ contentView];
                    if (content && content.layer) {
                        CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
                        if (srgb) {
                            if ([content.layer isKindOfClass:[CAMetalLayer class]]) {
                                ((CAMetalLayer*)content.layer).colorspace = srgb;
                            }
                            CGColorSpaceRelease(srgb);
                        }
                    }
                }
            }
            // Capture SDL's initial Application menu item (index 0) so we preserve
            // macOS standard App menu when populating game menus.
            NSMenu* existing = [NSApp mainMenu];
            if (existing && existing.numberOfItems > 0) {
                app_menu_item_ = [existing itemAtIndex:0];
            }
        }
    }

    NSMenu* build_submenu(NSString* title, const std::vector<wa2::window::MenuItem>& items) {
        NSMenu* menu = [[NSMenu alloc] initWithTitle:title];
        [menu setAutoenablesItems:NO];
        for (const auto& item : items) {
            if (item.type & kMftSeparator) {
                [menu addItem:[NSMenuItem separatorItem]];
                continue;
            }
            NSString* label = clean_mnemonic(item.text);
            NSMenuItem* mi = [[NSMenuItem alloc] initWithTitle:label
                                                        action:@selector(menuItemClicked:)
                                                 keyEquivalent:@""];
            mi.target = menu_target_;
            mi.tag = static_cast<NSInteger>(item.id);
            mi.enabled = ((item.state & kMfsGrayed) == 0);
            mi.state = (item.state & kMfsChecked) ? NSControlStateValueOn : NSControlStateValueOff;
            if (!item.children.empty()) {
                mi.action = nil;
                mi.target = nil;
                mi.submenu = build_submenu(label, item.children);
            }
            [menu addItem:mi];
        }
        return menu;
    }

    void menu(std::uint32_t id, const wa2::window::MenuTemplate& source) override {
        if (id != main_id_) return;
        // Never wipe macOS system menu bar when the game clears its Win32 menu
        // upon entering fullscreen mode.
        if (source.items.empty()) return;
        const auto prev = menu_models_.find(id);
        if (prev != menu_models_.end() &&
            wa2::window::menu_update(prev->second.items, source.items) == wa2::window::MenuUpdate::none) {
            return;
        }
        menu_models_[id] = source;
        @autoreleasepool {
            NSMenu* bar = [[NSMenu alloc] initWithTitle:@"MainMenu"];
            // Keep macOS standard App menu as the first menu item.
            NSString* appName = NSBundle.mainBundle.infoDictionary[@"CFBundleDisplayName"];
            if (!appName || appName.length == 0) {
                appName = @"WHITE ALBUM2";
            }
            NSMenuItem* appItem = [[NSMenuItem alloc] init];
            NSMenu* appMenu = [[NSMenu alloc] initWithTitle:appName];
            NSMenuItem* hideItem = [[NSMenuItem alloc] initWithTitle:[NSString stringWithFormat:@"隐藏 %@", appName]
                                                              action:@selector(hide:)
                                                       keyEquivalent:@"h"];
            NSMenuItem* quitItem = [[NSMenuItem alloc] initWithTitle:[NSString stringWithFormat:@"退出 %@", appName]
                                                              action:@selector(terminate:)
                                                       keyEquivalent:@"q"];
            [appMenu addItem:hideItem];
            [appMenu addItem:[NSMenuItem separatorItem]];
            [appMenu addItem:quitItem];
            [appItem setSubmenu:appMenu];
            [bar addItem:appItem];

            // Streamline macOS menu bar to only keep:
            // 1) 画面设置 (Display/Resolution & Fullscreen)
            // 2) 系统 -> 回到主界面 (Return to Title, which isn't in in-game settings)
            for (const auto& top : source.items) {
                if (top.type & kMftSeparator) continue;
                NSString* title = clean_mnemonic(top.text);
                const bool is_display =
                    [title containsString:@"画面"] || [title containsString:@"表示"] ||
                    [title containsString:@"Screen"] || [title containsString:@"Display"];
                const bool is_system =
                    [title containsString:@"系统"] || [title containsString:@"システム"] ||
                    [title containsString:@"System"];
                if (is_display) {
                    NSMenuItem* topItem = [[NSMenuItem alloc] initWithTitle:title
                                                                     action:nil
                                                              keyEquivalent:@""];
                    NSMenu* sub = build_submenu(title, top.children);
                    [sub addItem:[NSMenuItem separatorItem]];
                    NSMenuItem* fsItem = [[NSMenuItem alloc] initWithTitle:@"进入 / 退出原生全屏"
                                                                    action:@selector(toggleFullScreen:)
                                                             keyEquivalent:@"f"];
                    fsItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagControl;
                    [sub addItem:fsItem];
                    [topItem setSubmenu:sub];
                    [bar addItem:topItem];
                } else if (is_system) {
                    std::vector<wa2::window::MenuItem> filtered;
                    for (const auto& child : top.children) {
                        if (child.type & kMftSeparator) continue;
                        NSString* cl = clean_mnemonic(child.text);
                        if ([cl containsString:@"标题"] || [cl containsString:@"主界面"] ||
                            [cl containsString:@"タイトル"] || [cl containsString:@"Title"]) {
                            filtered.push_back(child);
                        }
                    }
                    if (!filtered.empty()) {
                        NSMenuItem* topItem = [[NSMenuItem alloc] initWithTitle:title
                                                                         action:nil
                                                                  keyEquivalent:@""];
                        [topItem setSubmenu:build_submenu(title, filtered)];
                        [bar addItem:topItem];
                    }
                }
            }
            [NSApp setMainMenu:bar];
        }
    }

    void create(const wa2::window::DialogState& source) override {
        @autoreleasepool {
            auto rec = std::make_unique<DialogRecord>();
            rec->state = source;

            const double sx = 1.75;
            const double sy = 1.75;
            const double dw = std::max(260.0, source.definition.bounds[2] * sx);
            const double dh = std::max(140.0, source.definition.bounds[3] * sy);

            NSRect frame = NSMakeRect(0, 0, dw, dh);
            NSPanel* panel = [[NSPanel alloc] initWithContentRect:frame
                                                        styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable)
                                                          backing:NSBackingStoreBuffered
                                                            defer:NO];
            [panel setTitle:to_nsstring(source.definition.title)];
            [panel setFloatingPanel:NO];
            [panel setReleasedWhenClosed:NO];

            WA2DialogController* ctrl = [[WA2DialogController alloc] init];
            ctrl.owner = this;
            ctrl.dialogToken = source.token;
            ctrl.panel = panel;
            panel.delegate = ctrl;
            rec->controller = ctrl;

            WA2FlippedView* root = [[WA2FlippedView alloc] initWithFrame:frame];
            [panel setContentView:root];

            for (const auto& c : source.controls) {
                const NSRect cf = NSMakeRect(
                    c.definition.bounds[0] * sx,
                    c.definition.bounds[1] * sy,
                    std::max(16.0, c.definition.bounds[2] * sx),
                    std::max(18.0, c.definition.bounds[3] * sy));
                NSView* view = nil;

                if (const auto* ord = std::get_if<std::uint16_t>(&c.definition.type)) {
                    if (*ord == 128) { // Button / CheckBox / Radio / GroupBox
                        const std::uint32_t btype = c.definition.style & 0xFu;
                        if (btype == 7) { // BS_GROUPBOX
                            NSBox* box = [[NSBox alloc] initWithFrame:cf];
                            box.title = clean_mnemonic(c.text);
                            box.boxType = NSBoxPrimary;
                            view = box;
                        } else {
                            NSButton* btn = [[NSButton alloc] initWithFrame:cf];
                            btn.title = clean_mnemonic(c.text);
                            btn.target = ctrl;
                            btn.action = @selector(buttonClicked:);
                            btn.tag = static_cast<NSInteger>(c.definition.id);
                            if (btype == 2 || btype == 3) {
                                [btn setButtonType:NSButtonTypeSwitch];
                                btn.state = c.check ? NSControlStateValueOn : NSControlStateValueOff;
                            } else if (btype == 4 || btype == 9) {
                                [btn setButtonType:NSButtonTypeRadio];
                                btn.state = c.check ? NSControlStateValueOn : NSControlStateValueOff;
                            } else {
                                [btn setButtonType:NSButtonTypeMomentaryPushIn];
                                [btn setBezelStyle:NSBezelStyleRounded];
                            }
                            view = btn;
                        }
                    } else if (*ord == 129) { // Edit
                        NSTextField* tf = [[NSTextField alloc] initWithFrame:cf];
                        tf.stringValue = to_nsstring(c.text);
                        tf.tag = static_cast<NSInteger>(c.definition.id);
                        tf.delegate = ctrl;
                        view = tf;
                    } else if (*ord == 130) { // Static
                        NSTextField* lbl = [NSTextField labelWithString:clean_mnemonic(c.text)];
                        lbl.frame = cf;
                        lbl.font = [NSFont systemFontOfSize:12.0];
                        view = lbl;
                    } else if (*ord == 131) { // ListBox -> PopUpButton
                        NSPopUpButton* pop = [[NSPopUpButton alloc] initWithFrame:cf pullsDown:NO];
                        pop.tag = static_cast<NSInteger>(c.definition.id);
                        pop.target = ctrl;
                        pop.action = @selector(popupChanged:);
                        for (const auto& item : c.items) {
                            [pop addItemWithTitle:to_nsstring(item)];
                        }
                        if (c.selection >= 0 && c.selection < static_cast<std::int32_t>(c.items.size())) {
                            [pop selectItemAtIndex:c.selection];
                        }
                        view = pop;
                    }
                } else if (const auto* cname = std::get_if<std::u16string>(&c.definition.type);
                           cname && *cname == u"msctls_trackbar32") {
                    NSSlider* sl = [[NSSlider alloc] initWithFrame:cf];
                    sl.minValue = c.minimum;
                    sl.maxValue = c.maximum;
                    sl.integerValue = c.position;
                    sl.continuous = YES;
                    sl.tag = static_cast<NSInteger>(c.definition.id);
                    sl.target = ctrl;
                    sl.action = @selector(sliderChanged:);
                    view = sl;
                }

                if (view) {
                    if ([view isKindOfClass:[NSControl class]]) {
                        ((NSControl*)view).enabled = c.enabled;
                    }
                    view.hidden = !c.visible;
                    [root addSubview:view];
                    rec->views[c.definition.id] = view;
                }
            }

            if (main_window_) {
                NSRect mr = main_window_.frame;
                NSPoint pt = NSMakePoint(
                    mr.origin.x + (mr.size.width - dw) * 0.5,
                    mr.origin.y + (mr.size.height - dh) * 0.5);
                [panel setFrameOrigin:pt];
            } else {
                [panel center];
            }

            dialogs_.emplace(source.token, std::move(rec));
            update(source);
            if (source.visible) {
                [panel makeKeyAndOrderFront:nil];
            }
        }
    }

    void update(const wa2::window::DialogState& source) override {
        auto it = dialogs_.find(source.token);
        if (it == dialogs_.end()) return;
        auto& rec = *it->second;
        @autoreleasepool {
            rec.controller.updating = YES;
            for (const auto& c : source.controls) {
                auto vit = rec.views.find(c.definition.id);
                if (vit == rec.views.end()) continue;
                NSView* view = vit->second;
                view.hidden = !c.visible;
                if ([view isKindOfClass:[NSControl class]]) {
                    ((NSControl*)view).enabled = c.enabled;
                }
                if ([view isKindOfClass:[NSButton class]]) {
                    NSButton* btn = (NSButton*)view;
                    btn.title = clean_mnemonic(c.text);
                    const std::uint32_t btype = c.definition.style & 0xFu;
                    if (btype == 2 || btype == 3 || btype == 4 || btype == 9) {
                        btn.state = c.check ? NSControlStateValueOn : NSControlStateValueOff;
                    }
                } else if ([view isKindOfClass:[NSBox class]]) {
                    ((NSBox*)view).title = clean_mnemonic(c.text);
                } else if ([view isKindOfClass:[NSTextField class]]) {
                    NSTextField* tf = (NSTextField*)view;
                    NSString* ns = tf.editable ? to_nsstring(c.text) : clean_mnemonic(c.text);
                    if (![tf.stringValue isEqualToString:ns]) tf.stringValue = ns;
                } else if ([view isKindOfClass:[NSSlider class]]) {
                    NSSlider* sl = (NSSlider*)view;
                    sl.minValue = c.minimum;
                    sl.maxValue = c.maximum;
                    sl.integerValue = c.position;
                } else if ([view isKindOfClass:[NSPopUpButton class]]) {
                    NSPopUpButton* pop = (NSPopUpButton*)view;
                    [pop removeAllItems];
                    for (const auto& item : c.items) {
                        [pop addItemWithTitle:to_nsstring(item)];
                    }
                    if (c.selection >= 0 && c.selection < static_cast<std::int32_t>(c.items.size())) {
                        [pop selectItemAtIndex:c.selection];
                    }
                }
            }
            rec.state = source;
            rec.controller.updating = NO;
        }
    }

    void destroy(std::uint32_t id) override {
        auto it = dialogs_.find(id);
        if (it == dialogs_.end()) return;
        @autoreleasepool {
            if (it->second->controller && it->second->controller.panel) {
                it->second->controller.panel.delegate = nil;
                [it->second->controller.panel close];
            }
            dialogs_.erase(it);
        }
    }

    void show(std::uint32_t id, bool visible) override {
        auto it = dialogs_.find(id);
        if (it == dialogs_.end()) return;
        @autoreleasepool {
            if (visible) [it->second->controller.panel makeKeyAndOrderFront:nil];
            else [it->second->controller.panel orderOut:nil];
        }
    }

    void title(std::uint32_t id, std::u16string_view text) override {
        auto it = dialogs_.find(id);
        if (it == dialogs_.end()) return;
        @autoreleasepool {
            [it->second->controller.panel setTitle:to_nsstring(text)];
        }
    }

    void focus(std::uint32_t id) override {
        auto it = dialogs_.find(id);
        if (it != dialogs_.end()) {
            @autoreleasepool {
                [it->second->controller.panel makeKeyAndOrderFront:nil];
            }
        }
    }

    std::vector<wa2::window::Event> events() override {
        std::lock_guard<std::mutex> lock(event_mutex_);
        auto out = std::move(pending_);
        pending_.clear();
        return out;
    }
};

} // namespace

@implementation WA2MenuTarget
- (void)menuItemClicked:(NSMenuItem*)sender {
    if (self.owner) {
        self.owner->on_menu_command(static_cast<std::uint32_t>(sender.tag));
    }
}
@end

@implementation WA2DialogController
- (BOOL)windowShouldClose:(NSWindow*)sender {
    (void)sender;
    if (self.owner) {
        self.owner->on_dialog_close(self.dialogToken);
    }
    return NO;
}
- (void)buttonClicked:(NSButton*)sender {
    if (!self.owner || self.updating) return;
    const auto ctrl_id = static_cast<std::uint32_t>(sender.tag);
    bool is_toggle = false;
    auto it = self.owner->dialogs_.find(self.dialogToken);
    if (it != self.owner->dialogs_.end()) {
        for (const auto& c : it->second->state.controls) {
            if (c.definition.id == ctrl_id) {
                const std::uint32_t btype = c.definition.style & 0xFu;
                is_toggle = (btype == 2 || btype == 3 || btype == 4 || btype == 9);
                break;
            }
        }
    }
    self.owner->on_control_button(
        self.dialogToken, ctrl_id,
        sender.state == NSControlStateValueOn ? 1 : 0, is_toggle);
}
- (void)sliderChanged:(NSSlider*)sender {
    if (!self.owner || self.updating) return;
    self.owner->on_control_slider(
        self.dialogToken,
        static_cast<std::uint32_t>(sender.tag),
        static_cast<std::int32_t>(sender.integerValue));
}
- (void)popupChanged:(NSPopUpButton*)sender {
    if (!self.owner || self.updating) return;
    self.owner->on_control_selection(
        self.dialogToken,
        static_cast<std::uint32_t>(sender.tag),
        static_cast<std::int32_t>(sender.indexOfSelectedItem));
}
- (void)controlTextDidChange:(NSNotification*)notification {
    if (!self.owner || self.updating) return;
    NSTextField* tf = notification.object;
    if ([tf isKindOfClass:[NSTextField class]]) {
        self.owner->on_control_text(
            self.dialogToken,
            static_cast<std::uint32_t>(tf.tag),
            tf.stringValue);
    }
}
@end

namespace wa2::window {
std::shared_ptr<Widgets> native_widgets() {
    return std::make_shared<MacosWidgets>();
}

static NSWindow* get_nswindow(SDL_Window* window) {
    if (!window) return nil;
    SDL_SysWMinfo info{};
    SDL_VERSION(&info.version);
    if (SDL_GetWindowWMInfo(window, &info) && info.subsystem == SDL_SYSWM_COCOA) {
        return info.info.cocoa.window;
    }
    return nil;
}

bool macos_is_fullscreen(SDL_Window* window) {
    @autoreleasepool {
        NSWindow* nsw = get_nswindow(window);
        return nsw && (([nsw styleMask] & NSWindowStyleMaskFullScreen) != 0);
    }
}

void macos_set_fullscreen(SDL_Window* window, bool fullscreen) {
    @autoreleasepool {
        NSWindow* nsw = get_nswindow(window);
        if (!nsw) return;
        const bool is_fs = (([nsw styleMask] & NSWindowStyleMaskFullScreen) != 0);
        if (is_fs != fullscreen) {
            if (fullscreen && ![nsw isVisible]) {
                [nsw makeKeyAndOrderFront:nil];
            }
            [nsw toggleFullScreen:nil];
        }
    }
}
}
