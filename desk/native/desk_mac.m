// The parts of macOS `ui` does not reach. See desk/host.blood.
#include "desk.h"

#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <fcntl.h>
#include <string.h>
#include <unistd.h>

// pkg/ui/mac/shell_mac.m
__attribute__((weak)) extern void *blood_mac_nswindow(uint64_t host);

static NSMutableArray<NSData *> *g_events;
static int g_pipe[2] = {-1, -1};
static NSStatusItem *g_item;
static EventHotKeyRef g_hotkey;
static uint32_t g_hotkey_turn;
static bool g_modal;

static NSString *string(const uint8_t *s, size_t n) {
    return [[NSString alloc] initWithBytes:s length:n encoding:NSUTF8StringEncoding];
}

// Main thread only; the pipe wakes the app's loop.
static void push(uint8_t kind, NSData *body) {
    NSMutableData *event = [NSMutableData dataWithBytes:&kind length:1];
    if (body) [event appendData:body];
    [g_events addObject:event];
    uint8_t one = 1;
    if (g_pipe[1] >= 0) (void)!write(g_pipe[1], &one, 1);
}

static void push_text(uint8_t kind, NSString *text) {
    push(kind, [(text ?: @"") dataUsingEncoding:NSUTF8StringEncoding]);
}

@interface DeskAgent : NSObject
@end

@implementation DeskAgent
- (void)menu:(NSMenuItem *)item {
    uint8_t which = (uint8_t)item.tag;
    push(DESK_MENU, [NSData dataWithBytes:&which length:1]);
}
- (void)changed:(NSNotification *)note {
    (void)note;
    push(DESK_SYSTEM, nil);
}
- (void)reopen:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply {
    (void)event;
    (void)reply;
    push(DESK_REOPEN, nil);
}
@end

static DeskAgent *g_agent;

static OSStatus on_hotkey(EventHandlerCallRef next, EventRef event, void *ctx) {
    (void)next;
    (void)ctx;
    EventHotKeyID id;
    if (GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID, NULL, sizeof id, NULL, &id) != noErr) return eventNotHandledErr;
    if (id.signature != 'mrgn') return eventNotHandledErr;
    push(DESK_HOTKEY, nil);
    return noErr;
}

int32_t desk_start(void) {
    if (g_agent) return g_pipe[0];
    @autoreleasepool {
        g_events = [NSMutableArray array];
        g_agent = [DeskAgent new];
        if (pipe(g_pipe) != 0) return -1;
        for (int i = 0; i < 2; i++) {
            fcntl(g_pipe[i], F_SETFL, O_NONBLOCK);
            fcntl(g_pipe[i], F_SETFD, FD_CLOEXEC);
        }
        [NSApplication sharedApplication];
        [NSDistributedNotificationCenter.defaultCenter addObserver:g_agent selector:@selector(changed:) name:@"AppleInterfaceThemeChangedNotification" object:nil];
        [NSNotificationCenter.defaultCenter addObserver:g_agent selector:@selector(changed:) name:NSSystemColorsDidChangeNotification object:nil];
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:g_agent selector:@selector(changed:) name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
        [NSAppleEventManager.sharedAppleEventManager setEventHandler:g_agent andSelector:@selector(reopen:reply:) forEventClass:kCoreEventClass andEventID:kAEReopenApplication];
        EventTypeSpec pressed = {kEventClassKeyboard, kEventHotKeyPressed};
        InstallApplicationEventHandler(on_hotkey, 1, &pressed, NULL, NULL);
    }
    return g_pipe[0];
}

uint64_t desk_next(uint8_t *out, size_t n) {
    uint8_t sink[64];
    while (g_pipe[0] >= 0 && read(g_pipe[0], sink, sizeof sink) > 0) {}
    if (g_events.count == 0) return 0;
    NSData *event = g_events.firstObject;
    [g_events removeObjectAtIndex:0];
    if (event.length <= n) memcpy(out, event.bytes, event.length);
    return event.length;
}

uint64_t desk_system(float *out, size_t n) {
    if (n < 7) return 0;
    @autoreleasepool {
        // The user's own choice: the app's effective appearance follows its theme instead.
        NSString *style = [NSUserDefaults.standardUserDefaults stringForKey:@"AppleInterfaceStyle"];
        out[0] = [style isEqualToString:@"Dark"] ? 1.0f : 0.0f;
        NSColor *accent = [NSColor.controlAccentColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
        out[1] = accent ? 1.0f : 0.0f;
        out[2] = accent ? (float)accent.redComponent : 0.0f;
        out[3] = accent ? (float)accent.greenComponent : 0.0f;
        out[4] = accent ? (float)accent.blueComponent : 0.0f;
        out[5] = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency ? 1.0f : 0.0f;
        out[6] = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion ? 1.0f : 0.0f;
    }
    return 7;
}

uint64_t desk_status_item(const uint8_t *key, size_t n, uint64_t mods) {
    if (!g_agent) return 0;
    @autoreleasepool {
        if (!g_item) {
            g_item = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
            NSImage *drop = [NSImage imageWithSystemSymbolName:@"drop.fill" accessibilityDescription:@"Margin Blood"];
            drop.template = YES;
            g_item.button.image = drop;
            NSMenu *menu = [NSMenu new];
            struct { NSString *title; NSInteger tag; NSString *key; } rows[] = {
                {@"Show/Hide Margin", 1, @""}, {nil, 0, nil}, {@"New Note", 2, @"n"}, {@"Browse Notes", 3, @"p"}, {nil, 0, nil},
                {@"Blood Mode", 4, @"B"}, {@"Settings…", 5, @","}, {nil, 0, nil}, {@"Quit Margin Blood", 6, @"q"},
            };
            for (size_t i = 0; i < sizeof rows / sizeof rows[0]; i++) {
                if (!rows[i].title) {
                    [menu addItem:NSMenuItem.separatorItem];
                    continue;
                }
                NSMenuItem *item = [menu addItemWithTitle:rows[i].title action:@selector(menu:) keyEquivalent:rows[i].key];
                item.target = g_agent;
                item.tag = rows[i].tag;
            }
            g_item.menu = menu;
        }
        NSMenuItem *show = [g_item.menu itemWithTag:1];
        show.keyEquivalent = string(key, n) ?: @"";
        NSEventModifierFlags flags = 0;
        if (mods & 0x100) flags |= NSEventModifierFlagCommand;
        if (mods & 0x200) flags |= NSEventModifierFlagShift;
        if (mods & 0x800) flags |= NSEventModifierFlagOption;
        if (mods & 0x1000) flags |= NSEventModifierFlagControl;
        show.keyEquivalentModifierMask = flags;
    }
    return 1;
}

uint64_t desk_hotkey(uint64_t code, uint64_t carbon_mods) {
    // The new one first: if another app holds it, the old one stays.
    EventHotKeyRef ref = NULL;
    EventHotKeyID id = {'mrgn', ++g_hotkey_turn};
    if (RegisterEventHotKey((UInt32)code, (UInt32)carbon_mods, id, GetApplicationEventTarget(), 0, &ref) != noErr || !ref) return 0;
    if (g_hotkey) UnregisterEventHotKey(g_hotkey);
    g_hotkey = ref;
    return 1;
}

uint64_t desk_choose(uint64_t what) {
    if (g_modal) return 0;
    @autoreleasepool {
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        bool folder = what == 1;
        panel.canChooseFiles = !folder;
        panel.canChooseDirectories = folder;
        panel.canCreateDirectories = folder;
        panel.allowsMultipleSelection = NO;
        if (!folder) panel.allowedContentTypes = @[UTTypeImage];
        panel.prompt = folder ? @"Choose" : @"Insert";
        panel.level = NSModalPanelWindowLevel;
        [NSApp activateIgnoringOtherApps:YES];
        g_modal = true;
        [panel beginWithCompletionHandler:^(NSModalResponse answer) {
            g_modal = false;
            push_text(folder ? DESK_FOLDER : DESK_IMAGE, answer == NSModalResponseOK ? panel.URL.path : @"");
        }];
    }
    return 1;
}

uint64_t desk_modal(void) { return g_modal ? 1 : 0; }

uint64_t desk_open_path(const uint8_t *path, size_t n) {
    @autoreleasepool {
        NSString *p = string(path, n);
        return p && [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:p]] ? 1 : 0;
    }
}

uint64_t desk_emoji(void) {
    [NSApp orderFrontCharacterPalette:nil];
    return 1;
}

static uint64_t write_png(NSData *picture, NSString *path) {
    NSBitmapImageRep *rep = picture ? [NSBitmapImageRep imageRepWithData:picture] : nil;
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    return png && path && [png writeToFile:path atomically:YES] ? 1 : 0;
}

uint64_t desk_clipboard_image(const uint8_t *path, size_t n) {
    @autoreleasepool {
        NSPasteboard *board = NSPasteboard.generalPasteboard;
        NSDictionary *only = @{NSPasteboardURLReadingFileURLsOnlyKey: @YES, NSPasteboardURLReadingContentsConformToTypesKey: @[UTTypeImage.identifier]};
        NSURL *file = [board readObjectsForClasses:@[NSURL.class] options:only].firstObject;
        NSData *picture = file ? [NSData dataWithContentsOfURL:file] : nil;
        if (!picture) picture = [board dataForType:NSPasteboardTypePNG];
        if (!picture) picture = [board dataForType:NSPasteboardTypeTIFF];
        return write_png(picture, string(path, n));
    }
}

uint64_t desk_to_png(const uint8_t *from, size_t from_n, const uint8_t *to, size_t to_n) {
    @autoreleasepool {
        NSString *source = string(from, from_n);
        return write_png(source ? [NSData dataWithContentsOfFile:source] : nil, string(to, to_n));
    }
}

// Over the whole window, letting the pointer through and catching files.
@interface DeskDrop : NSView
@end

@implementation DeskDrop
- (NSView *)hitTest:(NSPoint)point {
    (void)point;
    return nil;
}
- (NSArray<NSURL *> *)files:(id<NSDraggingInfo>)info {
    NSDictionary *only = @{NSPasteboardURLReadingFileURLsOnlyKey: @YES, NSPasteboardURLReadingContentsConformToTypesKey: @[UTTypeImage.identifier]};
    return [info.draggingPasteboard readObjectsForClasses:@[NSURL.class] options:only];
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info {
    return [self files:info].count ? NSDragOperationCopy : NSDragOperationNone;
}
- (BOOL)performDragOperation:(id<NSDraggingInfo>)info {
    NSArray<NSURL *> *files = [self files:info];
    for (NSURL *file in files) push_text(DESK_DROP, file.path);
    return files.count > 0;
}
@end

uint64_t desk_accept_drops(uint64_t ui_host) {
    @autoreleasepool {
        NSWindow *window = (__bridge NSWindow *)blood_mac_nswindow(ui_host);
        NSView *root = window.contentView;
        if (!root) return 0;
        for (NSView *view in root.subviews) {
            if ([view isKindOfClass:DeskDrop.class]) return 1;
        }
        DeskDrop *drop = [[DeskDrop alloc] initWithFrame:root.bounds];
        drop.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [drop registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
        [root addSubview:drop positioned:NSWindowAbove relativeTo:nil];
        return 1;
    }
}

uint64_t desk_pointer(uint64_t ui_host) {
    @autoreleasepool {
        NSWindow *window = (__bridge NSWindow *)blood_mac_nswindow(ui_host);
        if (!window) return 0;
        return NSPointInRect(NSEvent.mouseLocation, window.frame) ? 1 : 2;
    }
}

uint64_t desk_fetch(const uint8_t *url, size_t n) {
    @autoreleasepool {
        NSURL *address = [NSURL URLWithString:string(url, n) ?: @""];
        if (!address) return 0;
        NSURLSessionConfiguration *plain = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        plain.timeoutIntervalForRequest = 20;
        NSURLSession *session = [NSURLSession sessionWithConfiguration:plain];
        [[session dataTaskWithURL:address completionHandler:^(NSData *body, NSURLResponse *answer, NSError *error) {
            bool good = !error && [answer isKindOfClass:NSHTTPURLResponse.class] && ((NSHTTPURLResponse *)answer).statusCode == 200;
            NSData *kept = good && body.length < 60000 ? body : [NSData data];
            dispatch_async(dispatch_get_main_queue(), ^{ push(DESK_FETCHED, kept); });
        }] resume];
        [session finishTasksAndInvalidate];
    }
    return 1;
}
