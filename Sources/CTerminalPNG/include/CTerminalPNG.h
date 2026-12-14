#ifndef C_TERMINAL_PNG_H
#define C_TERMINAL_PNG_H

#include <stddef.h>
#include <stdint.h>

// Returns an allocated RGBA PNG decode buffer. The caller frees it.
uint8_t *tui_decode_png(const void *bytes, size_t count, uint32_t *width, uint32_t *height);

#endif
