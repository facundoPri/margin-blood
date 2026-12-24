// The app runs on Linux only for development and tests: nothing here is there.
#include "desk.h"

int32_t desk_start(void) { return -1; }
uint64_t desk_next(uint8_t *out, size_t n) { (void)out; (void)n; return 0; }
uint64_t desk_system(float *out, size_t n) { (void)out; (void)n; return 0; }
uint64_t desk_status_item(const uint8_t *s, size_t n, uint64_t mods) { (void)s; (void)n; (void)mods; return 0; }
uint64_t desk_hotkey(uint64_t code, uint64_t mods) { (void)code; (void)mods; return 0; }
uint64_t desk_modal(void) { return 0; }
uint64_t desk_choose(uint64_t what) { (void)what; return 0; }
uint64_t desk_open_path(const uint8_t *s, size_t n) { (void)s; (void)n; return 0; }
uint64_t desk_emoji(void) { return 0; }
uint64_t desk_clipboard_image(const uint8_t *s, size_t n) { (void)s; (void)n; return 0; }
uint64_t desk_to_png(const uint8_t *a, size_t an, const uint8_t *b, size_t bn) {
    (void)a; (void)an; (void)b; (void)bn;
    return 0;
}
uint64_t desk_accept_drops(uint64_t ui_host) { (void)ui_host; return 0; }
uint64_t desk_pointer(uint64_t ui_host) { (void)ui_host; return 0; }
uint64_t desk_fetch(const uint8_t *s, size_t n) { (void)s; (void)n; return 0; }

// `ui.MacUnsafeHost` names this on every system; only macOS has it.
uint64_t blood_mac_set_external_texture(uint64_t host, uint64_t slot, uint64_t kind, uint64_t object, uint64_t flags) {
    (void)host; (void)slot; (void)kind; (void)object; (void)flags;
    return 0;
}
