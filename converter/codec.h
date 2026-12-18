#include <stdint.h>
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif
void cv_init(void);
int cv_astc(const uint8_t *src, long w, long h, int bw, int bh, uint8_t *rgba);
void cv_flip(uint8_t *rgba, int w, int h);
void cv_fix_alpha(uint8_t *rgba, int w, int h);
void cv_half(const uint8_t *src, int w, int h, uint8_t *dst);
void cv_bc7(const uint8_t *rgba, int w, int h, int y0, int y1, uint8_t *out);
/* Vorbis packets as FMOD stores them (no headers); quality and layout come from the header checksum */
long cv_fsb(const uint8_t *data, size_t size, int quality, int ch, int rate, float *out, long max, uint32_t want);
/* encodes interleaved stereo, returns a malloc'd ogg file */
uint8_t *cv_ogg(const float *lr, long frames, int rate, float quality, size_t *size);
/* H.264 .mp4 in, Theora .ogv out (malloc'd); progress is updated with the frame count */
uint8_t *cv_video(const uint8_t *mp4, size_t size, size_t *outsize, volatile int *progress, char *err);
#ifdef __cplusplus
}
#endif
