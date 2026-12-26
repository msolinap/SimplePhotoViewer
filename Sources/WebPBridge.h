#ifndef SIMPLE_PHOTO_VIEWER_WEBP_BRIDGE_H
#define SIMPLE_PHOTO_VIEWER_WEBP_BRIDGE_H
#include <stddef.h>
#include <stdint.h>

typedef struct SPVWebPDecoder SPVWebPDecoder;
SPVWebPDecoder *spv_webp_decoder_create(const uint8_t *data, size_t size);
void spv_webp_decoder_destroy(SPVWebPDecoder *decoder);
int spv_webp_width(const SPVWebPDecoder *decoder);
int spv_webp_height(const SPVWebPDecoder *decoder);
int spv_webp_frames(const SPVWebPDecoder *decoder);
int spv_webp_loops(const SPVWebPDecoder *decoder);
const uint8_t *spv_webp_frame(SPVWebPDecoder *decoder, int index, int *duration_ms);

typedef struct SPVWebPEncoder SPVWebPEncoder;
SPVWebPEncoder *spv_webp_encoder_create(int width, int height, int loops);
int spv_webp_encoder_add(SPVWebPEncoder *encoder, const uint8_t *rgba, int stride, int duration_ms);
int spv_webp_encoder_finish(SPVWebPEncoder *encoder, uint8_t **data, size_t *size);
void spv_webp_encoder_destroy(SPVWebPEncoder *encoder);
void spv_webp_free(void *data);
#endif
