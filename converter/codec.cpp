// Picture, sound and video codecs used by the converter. Thin glue around open-source libraries:
// texture2ddecoder (ASTC), bc7enc (BC7), libvorbis, libtheora, FFmpeg (H.264 and .mp4 reading).
#include "codec.h"
#include "bc7enc.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <theora/theoraenc.h>
#include <vorbis/codec.h>
#include <vorbis/vorbisenc.h>
extern "C" {
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
}
// FFmpeg 7.1's H.264-only build refers to this AV1 helper without including it; H.264 never has any to free
extern "C" void ff_aom_uninit_film_grain_params(void *) {}
int decode_astc(const uint8_t *, const long, const long, const int, const int, uint32_t *);

void cv_init(void) { bc7enc_compress_block_init(); av_log_set_level(AV_LOG_ERROR); }

int cv_astc(const uint8_t *src, long w, long h, int bw, int bh, uint8_t *o) {
	if (!decode_astc(src, w, h, bw, bh, (uint32_t *)o)) return 0;
	for (long i = 0; i < w * h; i++) { uint8_t t = o[i * 4]; o[i * 4] = o[i * 4 + 2]; o[i * 4 + 2] = t; }
	return 1;
}
void cv_flip(uint8_t *p, int w, int h) {
	uint8_t *t = (uint8_t *)malloc(w * 4);
	for (int y = 0; y < h / 2; y++) {
		uint8_t *a = p + (size_t)y * w * 4, *b = p + (size_t)(h - 1 - y) * w * 4;
		memcpy(t, a, w * 4); memcpy(a, b, w * 4); memcpy(b, t, w * 4);
	}
	free(t);
}
// gives see-through pixels the color of the nearest solid one, so filtering doesn't pull in stray colors
void cv_fix_alpha(uint8_t *p, int w, int h) {
	uint8_t *s = (uint8_t *)malloc((size_t)w * h * 4);
	memcpy(s, p, (size_t)w * h * 4);
	for (int y = 0; y < h; y++)
		for (int x = 0; x < w; x++) {
			uint8_t *d = p + ((size_t)y * w + x) * 4;
			if (d[3] >= 20) continue;
			int best = 1 << 30; const uint8_t *c = 0;
			for (int j = y < 4 ? 0 : y - 4; j <= y + 4 && j < h; j++)
				for (int i = x < 4 ? 0 : x - 4; i <= x + 4 && i < w; i++) {
					int q = (i - x) * (i - x) + (j - y) * (j - y);
					const uint8_t *e = s + ((size_t)j * w + i) * 4;
					if (q < best && e[3] >= 20) { best = q; c = e; }
				}
			if (c) memcpy(d, c, 3);
		}
	free(s);
}
void cv_half(const uint8_t *s, int w, int h, uint8_t *d) {
	int W = w > 1 ? w / 2 : 1, H = h > 1 ? h / 2 : 1, dx = w > 1 ? 4 : 0, dy = h > 1 ? w * 4 : 0;
	for (int y = 0; y < H; y++)
		for (int x = 0; x < W; x++) {
			const uint8_t *a = s + (size_t)(h > 1 ? y * 2 : 0) * w * 4 + (w > 1 ? x * 2 : 0) * 4;
			for (int c = 0; c < 4; c++) *d++ = (a[c] + a[c + dx] + a[c + dy] + a[c + dx + dy] + 2) >> 2;
		}
}
void cv_bc7(const uint8_t *p, int w, int h, int y0, int y1, uint8_t *out) {
	bc7enc_compress_block_params q;
	bc7enc_compress_block_params_init(&q);
	bc7enc_compress_block_params_init_linear_weights(&q);
	q.m_max_partitions = 64; q.m_uber_level = 2;
	int bw = (w + 3) / 4;
	for (int by = y0; by < y1; by++)
		for (int bx = 0; bx < bw; bx++) {
			uint32_t b[16]; uint32_t same = 1;
			for (int i = 0; i < 16; i++) {
				int x = bx * 4 + (i & 3), y = by * 4 + (i >> 2);
				if (x >= w) x = w - 1;
				if (y >= h) y = h - 1;
				memcpy(&b[i], p + ((size_t)y * w + x) * 4, 4);
				same &= b[i] == b[0];
			}
			uint8_t *o = out + ((size_t)by * bw + bx) * 16;
			static thread_local uint32_t lc; static thread_local uint8_t lo[16]; static thread_local int have;
			if (same && have && lc == b[0]) { memcpy(o, lo, 16); continue; }
			bc7enc_compress_block(o, b, &q);
			if (same) { lc = b[0]; memcpy(lo, o, 16); have = 1; }
		}
}

long cv_fsb(const uint8_t *data, size_t size, int quality, int ch, int rate, float *out, long max, uint32_t want) {
	vorbis_info vi; vorbis_comment vc; vorbis_dsp_state ed, dd; vorbis_block b;
	ogg_packet h0, h1, h2;
	// rebuild the three header packets with the encoder settings FMOD used
	vorbis_info_init(&vi);
	if (vorbis_encode_init_vbr(&vi, ch, rate, (float)(-0.1 + 1.1 * (quality - 1) / 99.0))) return -1;
	vorbis_comment_init(&vc); vorbis_analysis_init(&ed, &vi);
	vorbis_analysis_headerout(&ed, &vc, &h0, &h1, &h2);
	uint32_t crc = ~0u;   // the rebuilt header must be the very one the sound was made with
	for (long i = 0; i < h2.bytes; i++) { crc ^= h2.packet[i]; for (int k = 0; k < 8; k++) crc = crc >> 1 ^ (0xEDB88320u & -(crc & 1)); }
	if (~crc != want) return -3;
	vorbis_info di; vorbis_comment dc; vorbis_info_init(&di); vorbis_comment_init(&dc);
	h0.b_o_s = 1;
	if (vorbis_synthesis_headerin(&di, &dc, &h0) || vorbis_synthesis_headerin(&di, &dc, &h1) || vorbis_synthesis_headerin(&di, &dc, &h2)) return -2;
	vorbis_synthesis_init(&dd, &di); vorbis_block_init(&dd, &b);
	long n = 0; size_t p = 0; ogg_int64_t no = 3;
	while (p + 2 <= size) {
		int l = data[p] | data[p + 1] << 8; p += 2;
		if (!l || p + l > size) break;
		ogg_packet k; memset(&k, 0, sizeof k);
		k.packet = (unsigned char *)data + p; k.bytes = l; k.packetno = no++; k.granulepos = -1; p += l;
		if (vorbis_synthesis(&b, &k)) continue;
		vorbis_synthesis_blockin(&dd, &b);
		float **pcm; int c;
		while ((c = vorbis_synthesis_pcmout(&dd, &pcm)) > 0) {
			for (int i = 0; i < c && n < max; i++, n++) for (int j = 0; j < ch; j++) out[n * ch + j] = pcm[j][i];
			vorbis_synthesis_read(&dd, c);
		}
	}
	vorbis_block_clear(&b); vorbis_dsp_clear(&dd); vorbis_info_clear(&di); vorbis_comment_clear(&dc);
	vorbis_dsp_clear(&ed); vorbis_info_clear(&vi); vorbis_comment_clear(&vc);
	return n;
}

struct buf { uint8_t *p; size_t n, cap; };
static void put(buf *b, const void *d, size_t n) {
	if (b->n + n > b->cap) { b->cap = (b->n + n) * 2; b->p = (uint8_t *)realloc(b->p, b->cap); }
	memcpy(b->p + b->n, d, n); b->n += n;
}
static void pages(ogg_stream_state *s, buf *b, int flush) {
	ogg_page g;
	while (flush ? ogg_stream_flush(s, &g) : ogg_stream_pageout(s, &g)) { put(b, g.header, g.header_len); put(b, g.body, g.body_len); }
}
uint8_t *cv_ogg(const float *lr, long frames, int rate, float quality, size_t *size) {
	vorbis_info vi; vorbis_comment vc; vorbis_dsp_state v; vorbis_block vb; ogg_stream_state os; ogg_packet k, a, c;
	buf b = {0, 0, 0};
	vorbis_info_init(&vi);
	if (vorbis_encode_init_vbr(&vi, 2, rate, quality)) return 0;
	vorbis_comment_init(&vc); vorbis_analysis_init(&v, &vi); vorbis_block_init(&v, &vb);
	ogg_stream_init(&os, 1);
	vorbis_analysis_headerout(&v, &vc, &k, &a, &c);
	ogg_stream_packetin(&os, &k); ogg_stream_packetin(&os, &a); ogg_stream_packetin(&os, &c); pages(&os, &b, 1);
	for (long i = 0; i <= frames;) {
		long n = frames - i < 4096 ? frames - i : 4096;
		if (n > 0) {
			float **p = vorbis_analysis_buffer(&v, n);
			for (long j = 0; j < n; j++) { p[0][j] = lr[(i + j) * 2]; p[1][j] = lr[(i + j) * 2 + 1]; }
		}
		vorbis_analysis_wrote(&v, n);
		i += n ? n : 1;
		while (vorbis_analysis_blockout(&v, &vb) == 1) {
			vorbis_analysis(&vb, 0); vorbis_bitrate_addblock(&vb);
			while (vorbis_bitrate_flushpacket(&v, &k)) { ogg_stream_packetin(&os, &k); pages(&os, &b, 0); }
		}
	}
	pages(&os, &b, 1);
	ogg_stream_clear(&os); vorbis_block_clear(&vb); vorbis_dsp_clear(&v); vorbis_comment_clear(&vc); vorbis_info_clear(&vi);
	*size = b.n; return b.p;
}

struct mem { const uint8_t *p; int64_t n, o; };
static int mread(void *u, uint8_t *d, int n) {
	mem *m = (mem *)u;
	if (m->o >= m->n) return AVERROR_EOF;
	if (n > m->n - m->o) n = (int)(m->n - m->o);
	memcpy(d, m->p + m->o, n); m->o += n; return n;
}
static int64_t mseek(void *u, int64_t o, int w) {
	mem *m = (mem *)u;
	if (w & AVSEEK_SIZE) return m->n;
	w &= ~AVSEEK_FORCE;
	if (w == SEEK_CUR) o += m->o; else if (w == SEEK_END) o += m->n;
	if (o < 0 || o > m->n) return -1;
	return m->o = o;
}
uint8_t *cv_video(const uint8_t *mp4, size_t size, size_t *outsize, volatile int *progress, char *err) {
	mem m = {mp4, (int64_t)size, 0};
	AVFormatContext *f = avformat_alloc_context();
	f->pb = avio_alloc_context((uint8_t *)av_malloc(65536), 65536, 0, &m, mread, 0, mseek);
	if (avformat_open_input(&f, 0, 0, 0) < 0 || avformat_find_stream_info(f, 0) < 0) { strcpy(err, "cannot open the video"); return 0; }
	int s = av_find_best_stream(f, AVMEDIA_TYPE_VIDEO, -1, -1, 0, 0);
	if (s < 0) { strcpy(err, "no video stream"); return 0; }
	AVStream *st = f->streams[s];
	const AVCodec *dec = avcodec_find_decoder(st->codecpar->codec_id);
	AVCodecContext *c = avcodec_alloc_context3(dec);
	avcodec_parameters_to_context(c, st->codecpar); c->thread_count = 2;
	if (!dec || avcodec_open2(c, dec, 0) < 0) { strcpy(err, "cannot decode the video"); return 0; }
	AVRational r = av_guess_frame_rate(f, st, 0);
	int w = c->width, h = c->height, W = (w + 15) & ~15, H = (h + 15) & ~15;
	th_info ti; th_info_init(&ti);
	ti.frame_width = W; ti.frame_height = H; ti.pic_width = w; ti.pic_height = h;
	ti.fps_numerator = r.num; ti.fps_denominator = r.den; ti.aspect_numerator = ti.aspect_denominator = 1;
	ti.colorspace = TH_CS_UNSPECIFIED; ti.pixel_fmt = TH_PF_420; ti.quality = 57; ti.keyframe_granule_shift = 5;
	th_enc_ctx *e = th_encode_alloc(&ti);
	if (!e) { strcpy(err, "cannot start the video encoder"); return 0; }
	ogg_uint32_t kf = 24; th_encode_ctl(e, TH_ENCCTL_SET_KEYFRAME_FREQUENCY_FORCE, &kf, sizeof kf);
	ogg_stream_state os; ogg_stream_init(&os, 1);
	th_comment tc; th_comment_init(&tc); ogg_packet k; buf b = {0, 0, 0}; int first = 1;
	while (th_encode_flushheader(e, &tc, &k) > 0) { ogg_stream_packetin(&os, &k); if (first) pages(&os, &b, 1); first = 0; }
	pages(&os, &b, 1);
	uint8_t *pl[3]; pl[0] = (uint8_t *)malloc(W * H); pl[1] = (uint8_t *)malloc(W * H / 4); pl[2] = (uint8_t *)malloc(W * H / 4);
	AVPacket *p = av_packet_alloc(); AVFrame *fr = av_frame_alloc(), *hold = av_frame_alloc(); int have = 0, eof = 0;
	auto enc = [&](int last) {
		th_ycbcr_buffer y;
		for (int q = 0; q < 3; q++) {
			int sh = q ? 1 : 0, pw = W >> sh, ph = H >> sh, sw = w >> sh, shh = h >> sh;
			for (int j = 0; j < ph; j++) {
				const uint8_t *src = hold->data[q] + (size_t)(j < shh ? j : shh - 1) * hold->linesize[q];
				memcpy(pl[q] + j * pw, src, sw); memset(pl[q] + j * pw + sw, src[sw - 1], pw - sw);
			}
			y[q].width = pw; y[q].height = ph; y[q].stride = pw; y[q].data = pl[q];
		}
		th_encode_ycbcr_in(e, y);
		while (th_encode_packetout(e, last, &k) > 0) { ogg_stream_packetin(&os, &k); pages(&os, &b, 0); }
		if (progress) (*progress)++;
	};
	while (1) {
		if (!eof) {
			if (av_read_frame(f, p) < 0) { eof = 1; avcodec_send_packet(c, 0); }
			else { if (p->stream_index == s) avcodec_send_packet(c, p); av_packet_unref(p); }
		}
		int g;
		while ((g = avcodec_receive_frame(c, fr)) == 0) {
			if (have) enc(0);
			av_frame_unref(hold); av_frame_move_ref(hold, fr); have = 1;
		}
		if (g == AVERROR_EOF) break;
	}
	if (have) enc(1);
	pages(&os, &b, 1);
	for (int q = 0; q < 3; q++) free(pl[q]);
	av_frame_free(&fr); av_frame_free(&hold); av_packet_free(&p); avcodec_free_context(&c);
	av_freep(&f->pb->buffer); avio_context_free(&f->pb); avformat_close_input(&f);
	th_encode_free(e); ogg_stream_clear(&os); th_info_clear(&ti);
	*outsize = b.n; return b.p;
}
