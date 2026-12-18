#include <stdint.h>
#include <stddef.h>

enum { MM_HEADING=1, MM_STRONG, MM_EMPHASIS, MM_STRIKE, MM_CODE, MM_MARK };
typedef void (*mm_sink)(void *ctx, uint8_t kind, size_t start, size_t len);
void mm_paint(const uint8_t *bytes, size_t len, void *ctx, mm_sink sink);
