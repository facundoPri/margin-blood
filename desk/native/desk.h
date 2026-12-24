// What desk/host.blood declares. Everything runs on the main thread.
#ifndef DESK_H
#define DESK_H
#include <stddef.h>
#include <stdint.h>

enum {
    DESK_MENU = 1,
    DESK_SYSTEM = 2,
    DESK_IMAGE = 3,
    DESK_FOLDER = 4,
    DESK_DROP = 5,
    DESK_FETCHED = 6,
    DESK_REOPEN = 7,
    DESK_HOTKEY = 8,
};

int32_t desk_start(void);
uint64_t desk_next(uint8_t *out, size_t n);
uint64_t desk_system(float *out, size_t n);
uint64_t desk_status_item(const uint8_t *key, size_t n, uint64_t mods);
uint64_t desk_hotkey(uint64_t code, uint64_t carbon_mods);
uint64_t desk_choose(uint64_t what);
uint64_t desk_open_path(const uint8_t *path, size_t n);
uint64_t desk_emoji(void);
uint64_t desk_clipboard_image(const uint8_t *path, size_t n);
uint64_t desk_to_png(const uint8_t *from, size_t from_n, const uint8_t *to, size_t to_n);
uint64_t desk_accept_drops(uint64_t ui_host);
uint64_t desk_pointer(uint64_t ui_host);
uint64_t desk_modal(void);
uint64_t desk_fetch(const uint8_t *url, size_t n);
#endif
