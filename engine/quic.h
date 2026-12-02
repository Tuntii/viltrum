// quic.h: QUIC v1 packet protection (RFC 9001 section 5): the Initial secrets from
// the client's first Destination Connection ID, packet keys from a traffic secret,
// AEAD protection on the own AES-128-GCM (aesgcm.h) and header protection with one
// AES block. engine/quic_linux_test.v checks all of it against RFC 9001 Appendix A.
// See docs/design/1.x-http3.md.
#ifndef VILTRUM_QUIC_H
#define VILTRUM_QUIC_H

#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include "hs13.h"

// initial_salt for QUIC version 1 (RFC 9001 5.2)
static const uint8_t viltrum_quic_v1_salt[20] = {0x38, 0x76, 0x2c, 0xf7, 0xf5, 0x59, 0x34,
	0xb3, 0x4d, 0x17, 0x9a, 0xe6, 0xa4, 0xc8, 0x0c, 0xad, 0xcc, 0xbb, 0x7f, 0x0a};

// viltrum_quic_initial derives the client's and the server's Initial secrets from
// the Destination Connection ID of the client's first Initial packet.
static int viltrum_quic_initial(const uint8_t *dcid, size_t dcid_len, uint8_t client[32], uint8_t server[32]) {
	uint8_t initial[32];
	int rc = mbedtls_hkdf_extract(viltrum_hs13_md(), viltrum_quic_v1_salt, sizeof viltrum_quic_v1_salt,
		dcid, dcid_len, initial);
	if (rc == 0) {
		rc = viltrum_hs13_expand(initial, "client in", NULL, 0, client, 32);
	}
	if (rc == 0) {
		rc = viltrum_hs13_expand(initial, "server in", NULL, 0, server, 32);
	}
	viltrum_hs13_wipe(initial, sizeof initial);
	return rc;
}

// viltrum_quic_keys derives the packet key, IV and header protection key of a
// traffic secret (RFC 9001 5.1), for AES-128-GCM.
static int viltrum_quic_keys(const uint8_t secret[32], uint8_t key[16], uint8_t iv[12], uint8_t hp[16]) {
	int rc = viltrum_hs13_expand(secret, "quic key", NULL, 0, key, 16);
	if (rc == 0) {
		rc = viltrum_hs13_expand(secret, "quic iv", NULL, 0, iv, 12);
	}
	if (rc == 0) {
		rc = viltrum_hs13_expand(secret, "quic hp", NULL, 0, hp, 16);
	}
	return rc;
}

// viltrum_quic_nonce is the AEAD nonce of packet number pn: the IV with pn XORed
// into its low bytes (RFC 9001 5.3).
static void viltrum_quic_nonce(const uint8_t iv[12], uint64_t pn, uint8_t nonce[12]) {
	memcpy(nonce, iv, 12);
	for (int i = 0; i < 8; i++) {
		nonce[11 - i] ^= (uint8_t)(pn >> (8 * i));
	}
}

#ifdef VILTRUM_GCM_TARGET

// viltrum_quic_mask is the header protection mask of a sample: AES-ECB with the
// header protection key, whose schedule hp holds (RFC 9001 5.4.3).
VILTRUM_GCM_TARGET static void viltrum_quic_mask(const viltrum_gcm *hp, const uint8_t sample[16], uint8_t mask[16]) {
	_mm_storeu_si128((__m128i *)mask, viltrum_aes_block(hp, _mm_loadu_si128((const __m128i *)sample)));
}

#else

static void viltrum_quic_mask(const viltrum_gcm *hp, const uint8_t sample[16], uint8_t mask[16]) {
	(void)hp;
	(void)sample;
	memset(mask, 0, 16);
}

#endif

// viltrum_quic_seal protects a packet in place: pkt holds hdr_len bytes of header,
// whose last pn_len bytes are the packet number pn, then n bytes of frames, and room
// for the 16-byte tag after them. The frames are encrypted, the tag written, then
// the first byte's low bits and the packet number masked. The packet must leave 4
// bytes after the packet number's first byte plus the 16-byte sample: with a short
// packet number the frames are padded until it does (RFC 9001 5.4.2).
static void viltrum_quic_seal(const viltrum_gcm *aead, const viltrum_gcm *hp, const uint8_t iv[12], uint64_t pn,
		uint8_t *pkt, size_t hdr_len, size_t pn_len, size_t n) {
	uint8_t nonce[12];
	viltrum_quic_nonce(iv, pn, nonce);
	viltrum_gcm_seal(aead, nonce, pkt, hdr_len, pkt + hdr_len, pkt + hdr_len, n, pkt + hdr_len + n);
	size_t pn_off = hdr_len - pn_len;
	uint8_t mask[16];
	viltrum_quic_mask(hp, pkt + pn_off + 4, mask);
	pkt[0] ^= mask[0] & ((pkt[0] & 0x80) ? 0x0f : 0x1f);
	for (size_t i = 0; i < pn_len; i++) {
		pkt[pn_off + i] ^= mask[1 + i];
	}
}

// viltrum_quic_decode_pn is the full packet number a truncated one of pn_len bytes
// stands for, the one closest to the next expected (RFC 9000 A.3).
static uint64_t viltrum_quic_decode_pn(uint64_t largest, uint64_t truncated, size_t pn_len) {
	uint64_t expected = largest + 1;
	uint64_t win = (uint64_t)1 << (8 * pn_len);
	uint64_t half = win / 2;
	uint64_t candidate = (expected & ~(win - 1)) | truncated;
	if (candidate + half <= expected && candidate < ((uint64_t)1 << 62) - win) {
		return candidate + win;
	}
	if (candidate > expected + half && candidate >= win) {
		return candidate - win;
	}
	return candidate;
}

// viltrum_quic_open removes the protection of a packet in place. pkt holds len
// bytes, from the first byte to the end of the packet (the Length field's end for a
// long header, the datagram's for a short one), and its packet number starts at
// pn_off. largest is the highest packet number received in this space, or -1 as
// UINT64_MAX when none. On success the header is unmasked, *pn is the full packet
// number, and the frames are pkt[*hdr_len .. *hdr_len + *n]; -1 when the packet is
// too short or does not authenticate (the bytes are then garbage: drop the packet).
static int viltrum_quic_open(const viltrum_gcm *aead, const viltrum_gcm *hp, const uint8_t iv[12], uint64_t largest,
		uint8_t *pkt, size_t len, size_t pn_off, uint64_t *pn, size_t *hdr_len, size_t *n) {
	if (len < pn_off + 4 + 16) {
		return -1;
	}
	uint8_t mask[16];
	viltrum_quic_mask(hp, pkt + pn_off + 4, mask);
	pkt[0] ^= mask[0] & ((pkt[0] & 0x80) ? 0x0f : 0x1f);
	size_t pn_len = (size_t)(pkt[0] & 3) + 1;
	uint64_t t = 0;
	for (size_t i = 0; i < pn_len; i++) {
		pkt[pn_off + i] ^= mask[1 + i];
		t = (t << 8) | pkt[pn_off + i];
	}
	size_t h = pn_off + pn_len;
	if (len < h + 16) {
		return -1;
	}
	uint64_t full = largest == UINT64_MAX ? t : viltrum_quic_decode_pn(largest, t, pn_len);
	uint8_t nonce[12];
	viltrum_quic_nonce(iv, full, nonce);
	size_t body = len - h - 16;
	if (viltrum_gcm_open(aead, nonce, pkt, h, pkt + h, pkt + h, body, pkt + h + body) != 0) {
		return -1;
	}
	*pn = full;
	*hdr_len = h;
	*n = body;
	return 0;
}

#endif
