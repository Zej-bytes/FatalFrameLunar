/* Thin C-ABI shim over public-domain stb_vorbis.c for in-app Ogg Vorbis audio preview. */
#include <stddef.h>
#include <stdint.h>

#define STB_VORBIS_NO_STDIO
#define STB_VORBIS_NO_PUSHDATA_API
#include "stb_vorbis.c"

/*
 * Decodes up to max_frames interleaved 16-bit PCM frames from an in-memory Ogg Vorbis buffer.
 * Returns number of decoded frames (>0 on success, 0 on error).
 */
int lunar_ogg_decode_pcm16(
    const uint8_t *ogg_data,
    int ogg_len,
    int max_frames,
    int *out_channels,
    int *out_sample_rate,
    int16_t *out_pcm_buf)
{
    int err = 0;
    stb_vorbis *v = NULL;
    stb_vorbis_info info;
    int ch = 0;
    int total_frames = 0;

    if (!ogg_data || ogg_len <= 0 || max_frames <= 0 || !out_channels || !out_sample_rate || !out_pcm_buf) {
        return 0;
    }

    *out_channels = 0;
    *out_sample_rate = 0;

    v = stb_vorbis_open_memory(ogg_data, ogg_len, &err, NULL);
    if (!v) {
        return 0;
    }

    info = stb_vorbis_get_info(v);
    ch = info.channels;
    if (ch < 1 || ch > 2 || info.sample_rate < 8000 || info.sample_rate > 192000) {
        stb_vorbis_close(v);
        return 0;
    }

    *out_channels = ch;
    *out_sample_rate = (int)info.sample_rate;

    while (total_frames < max_frames) {
        int want_shorts = (max_frames - total_frames) * ch;
        int got = stb_vorbis_get_samples_short_interleaved(
            v, ch, out_pcm_buf + (size_t)total_frames * (size_t)ch, want_shorts);
        if (got <= 0) {
            break;
        }
        total_frames += got;
    }

    stb_vorbis_close(v);
    return total_frames;
}
