// turn.h: the three inner loops of turn.v.
#ifndef ARENA_TURN_H
#define ARENA_TURN_H
#include <stdint.h>
#include <string.h>
#ifdef __AVX2__
#include <immintrin.h>
#endif

// turn_copy copies text from from up to the first quote, backslash or control byte, or
// left bytes, and returns how many. It reads nothing past left and may write 32 bytes
// past what it copies.
static inline int64_t turn_copy(uint8_t *to, const uint8_t *from, int64_t left) {
	int64_t i = 0;
#ifdef __AVX2__
	const __m256i quote = _mm256_set1_epi8('"'), slash = _mm256_set1_epi8('\\'), low = _mm256_set1_epi8(0x1f);
	for (; i + 32 <= left; i += 32) {
		__m256i v = _mm256_loadu_si256((const __m256i *)(from + i));
		_mm256_storeu_si256((__m256i *)(to + i), v);
		__m256i stop = _mm256_or_si256(_mm256_or_si256(_mm256_cmpeq_epi8(v, quote), _mm256_cmpeq_epi8(v, slash)),
			_mm256_cmpeq_epi8(_mm256_min_epu8(v, low), v));
		uint32_t m = (uint32_t)_mm256_movemask_epi8(stop);
		if (m != 0) return i + __builtin_ctz(m);
	}
#endif
	for (; i < left; i++) {
		uint8_t c = from[i];
		if (c == '"' || c == '\\' || c < 0x20) break;
		to[i] = c;
	}
	return i;
}

// turn_digits writes v as exactly n digits at p.
static inline void turn_digits(uint8_t *p, uint64_t v, int64_t n) {
	static const char pairs[] =
		"0001020304050607080910111213141516171819202122232425262728293031323334353637383940414243444546474849"
		"5051525354555657585960616263646566676869707172737475767778798081828384858687888990919293949596979899";
	while (n >= 2) {
		n -= 2;
		memcpy(p + n, pairs + 2 * (v % 100), 2);
		v /= 100;
	}
	if (n > 0) p[0] = (uint8_t)('0' + v);
}

// turn_near copies n bytes in blocks of 32: it reads and writes up to 31 bytes more.
static inline void turn_near(uint8_t *to, const uint8_t *from, int64_t n) {
	for (int64_t i = 0; i < n; i += 32) memcpy(to + i, from + i, 32);
}
#endif
