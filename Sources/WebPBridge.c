#include "WebPBridge.h"
#include <stdlib.h>
#include <string.h>
#include <webp/decode.h>
#include <webp/demux.h>
#include <webp/encode.h>
#include <webp/mux.h>

struct SPVWebPDecoder {
    uint8_t *bytes;
    WebPAnimDecoder *decoder;
    WebPAnimInfo info;
    int next_index;
    int timestamp;
    int duration;
    uint8_t *frame;
};

SPVWebPDecoder *spv_webp_decoder_create(const uint8_t *data, size_t size) {
    SPVWebPDecoder *result = calloc(1, sizeof(*result));
    if (!result) return NULL;
    result->bytes = malloc(size);
    if (!result->bytes) { free(result); return NULL; }
    memcpy(result->bytes, data, size);
    WebPData input = { result->bytes, size };
    WebPAnimDecoderOptions options;
    if (!WebPAnimDecoderOptionsInit(&options)) goto fail;
    options.color_mode = MODE_RGBA;
    result->decoder = WebPAnimDecoderNew(&input, &options);
    if (!result->decoder || !WebPAnimDecoderGetInfo(result->decoder, &result->info)) goto fail;
    return result;
fail:
    spv_webp_decoder_destroy(result);
    return NULL;
}

void spv_webp_decoder_destroy(SPVWebPDecoder *decoder) {
    if (!decoder) return;
    WebPAnimDecoderDelete(decoder->decoder);
    free(decoder->bytes);
    free(decoder);
}

int spv_webp_width(const SPVWebPDecoder *d) { return d->info.canvas_width; }
int spv_webp_height(const SPVWebPDecoder *d) { return d->info.canvas_height; }
int spv_webp_frames(const SPVWebPDecoder *d) { return d->info.frame_count; }
int spv_webp_loops(const SPVWebPDecoder *d) { return d->info.loop_count; }

const uint8_t *spv_webp_frame(SPVWebPDecoder *d, int index, int *duration_ms) {
    if (index < 0 || index >= (int)d->info.frame_count) return NULL;
    if (index < d->next_index - 1) {
        WebPAnimDecoderReset(d->decoder);
        d->next_index = 0;
        d->timestamp = 0;
        d->frame = NULL;
    }
    while (d->next_index <= index) {
        int timestamp = 0;
        if (!WebPAnimDecoderGetNext(d->decoder, &d->frame, &timestamp)) return NULL;
        d->duration = timestamp - d->timestamp;
        d->timestamp = timestamp;
        d->next_index++;
    }
    if (duration_ms) *duration_ms = d->duration;
    return d->frame;
}

struct SPVWebPEncoder { WebPMux *mux; int width; int height; int frames; };

SPVWebPEncoder *spv_webp_encoder_create(int width, int height, int loops) {
    if (width <= 0 || height <= 0 || width > WEBP_MAX_DIMENSION || height > WEBP_MAX_DIMENSION) return NULL;
    SPVWebPEncoder *e = calloc(1, sizeof(*e));
    if (!e) return NULL;
    e->width = width;
    e->height = height;
    e->mux = WebPMuxNew();
    WebPMuxAnimParams params = { 0, loops };
    if (!e->mux || WebPMuxSetCanvasSize(e->mux, width, height) != WEBP_MUX_OK ||
        WebPMuxSetAnimationParams(e->mux, &params) != WEBP_MUX_OK) {
        spv_webp_encoder_destroy(e);
        return NULL;
    }
    return e;
}

int spv_webp_encoder_add(SPVWebPEncoder *e, const uint8_t *rgba, int stride, int duration_ms) {
    uint8_t *encoded = NULL;
    size_t size = WebPEncodeLosslessRGBA(rgba, e->width, e->height, stride, &encoded);
    if (!size) return 0;
    WebPMuxFrameInfo frame;
    memset(&frame, 0, sizeof(frame));
    frame.bitstream.bytes = encoded;
    frame.bitstream.size = size;
    frame.duration = duration_ms > 0 ? duration_ms : 100;
    frame.id = WEBP_CHUNK_ANMF;
    frame.dispose_method = WEBP_MUX_DISPOSE_NONE;
    frame.blend_method = WEBP_MUX_NO_BLEND;
    int ok = WebPMuxPushFrame(e->mux, &frame, 1) == WEBP_MUX_OK;
    WebPFree(encoded);
    if (ok) e->frames++;
    return ok;
}

int spv_webp_encoder_finish(SPVWebPEncoder *e, uint8_t **data, size_t *size) {
    WebPData output = { NULL, 0 };
    if (!e->frames || WebPMuxAssemble(e->mux, &output) != WEBP_MUX_OK) return 0;
    *data = (uint8_t *)output.bytes;
    *size = output.size;
    return 1;
}

void spv_webp_encoder_destroy(SPVWebPEncoder *e) {
    if (!e) return;
    WebPMuxDelete(e->mux);
    free(e);
}

void spv_webp_free(void *data) { WebPFree(data); }
