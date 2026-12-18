#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

enum {
    MM_TEXT, MM_STRONG, MM_EMPHASIS, MM_STRIKE, MM_CODE, MM_LINK, MM_QUOTE, MM_BLOCK,
    MM_ITEM, MM_BULLET, MM_OPEN, MM_CLOSE, MM_H1, MM_H2, MM_H3, MM_H4, MM_H5, MM_H6
};
// Ranges are UTF-16. The optional UTF-8 payload (reader text or link URL)
// is borrowed only during the callback.
typedef void (*mm_sink)(void *ctx, uint8_t kind, size_t start, size_t len,
                        const uint8_t *payload, size_t payload_len);
void mm_paint(const uint8_t *bytes, size_t len, bool reading, void *ctx, mm_sink sink);
