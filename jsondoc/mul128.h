// viltrum_mul128 returns the high 64 bits of a * b and stores the low ones in *lo: one
// instruction where the compiler has 128-bit integers, four 32-bit products elsewhere.
#ifndef VILTRUM_MUL128_H
#define VILTRUM_MUL128_H
#include <stdint.h>
static inline uint64_t viltrum_mul128(uint64_t a, uint64_t b, uint64_t *lo) {
#if defined(__SIZEOF_INT128__)
	unsigned __int128 p = (unsigned __int128)a * b;
	*lo = (uint64_t)p;
	return (uint64_t)(p >> 64);
#else
	uint64_t a0 = a & 0xffffffffu, a1 = a >> 32, b0 = b & 0xffffffffu, b1 = b >> 32;
	uint64_t w0 = a0 * b0;
	uint64_t t = a1 * b0 + (w0 >> 32);
	uint64_t w1 = (t & 0xffffffffu) + a0 * b1;
	*lo = a * b;
	return a1 * b1 + (t >> 32) + (w1 >> 32);
#endif
}
// Shifts by a variable count, which V 0.5.2 wraps in a range check per use (n < 64 here).
static inline uint64_t viltrum_jshl64(uint64_t x, int n) { return x << n; }
static inline uint64_t viltrum_jshr64(uint64_t x, int n) { return x >> n; }
#endif
