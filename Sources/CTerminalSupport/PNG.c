#ifdef __linux__
#include "CTerminalSupport.h"
#include <png.h>
#include <stdlib.h>

uint8_t *tui_decode_png(const void *bytes, size_t count, uint32_t *width, uint32_t *height) {
    png_image image = {0};
    image.version = PNG_IMAGE_VERSION;
    uint8_t *pixels = NULL;
    if (png_image_begin_read_from_memory(&image, bytes, count)
            && image.width && image.height && (uint64_t)image.width * image.height <= 16777216) {
        image.format = PNG_FORMAT_RGBA;
        pixels = malloc(PNG_IMAGE_SIZE(image));
        if (pixels && png_image_finish_read(&image, NULL, pixels, 0, NULL)) {
            *width = image.width;
            *height = image.height;
        } else {
            free(pixels);
            pixels = NULL;
        }
    }
    png_image_free(&image);
    return pixels;
}
#endif
