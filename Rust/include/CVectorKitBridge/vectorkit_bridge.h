// SPDX-License-Identifier: Apache-2.0
// C interface of the Swift-VectorKit Rust bridge. Input buffers are borrowed for
// the duration of a call; every returned object is owned by Rust and released
// with its matching *_free function. No call unwinds across this boundary.
#ifndef VECTORKIT_BRIDGE_H
#define VECTORKIT_BRIDGE_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct VKFontSetBuilder VKFontSetBuilder;
typedef struct VKFontSet VKFontSet;
typedef struct VKResult VKResult;

typedef struct VKRenderOptions {
    uint32_t format;          /* 0: PDF, 1: PNG */
    float scale;              /* PNG pixels per SVG user unit */
    uint64_t maximum_pixels;  /* PNG pixel limit */
    uint32_t maximum_nodes;   /* XML node limit */
    bool embed_text;          /* PDF: selectable text instead of outlines */
    float filter_scale;       /* PDF: resolution of rasterized filters */
} VKRenderOptions;

enum {
    VK_STATUS_OK = 0,
    VK_STATUS_INVALID_INPUT = 1,
    VK_STATUS_LIMIT_EXCEEDED = 2,
    VK_STATUS_RENDER_FAILED = 3,
    VK_STATUS_INTERNAL = 4,
};

/* Font sets: add sources, assign generic families by source index, then finish. */
VKFontSetBuilder *vk_font_builder_create(void);
size_t vk_font_builder_add_file(VKFontSetBuilder *builder, const char *path);
size_t vk_font_builder_add_data(VKFontSetBuilder *builder, const uint8_t *data, size_t length);
/* generic: 0 sans-serif, 1 serif, 2 monospace; index: source order of addition. */
bool vk_font_builder_set_generic(VKFontSetBuilder *builder, uint32_t generic, size_t index);
/* Consumes the builder. The set is immutable and may be shared across threads. */
VKFontSet *vk_font_builder_finish(VKFontSetBuilder *builder);
void vk_font_builder_free(VKFontSetBuilder *builder);
size_t vk_font_set_face_count(const VKFontSet *set);
void vk_font_set_free(VKFontSet *set);

/* Never returns null. */
VKResult *vk_render(const uint8_t *svg, size_t length, const VKFontSet *fonts, VKRenderOptions options);
int32_t vk_result_status(const VKResult *result);
const uint8_t *vk_result_data(const VKResult *result);
size_t vk_result_length(const VKResult *result);
const uint8_t *vk_result_message(const VKResult *result);
size_t vk_result_message_length(const VKResult *result);
void vk_result_size(const VKResult *result, double *width, double *height);
void vk_result_pixel_size(const VKResult *result, uint32_t *width, uint32_t *height);
void vk_result_free(VKResult *result);
#endif
