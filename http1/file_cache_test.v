module http1

import os
import time

// again readies c, which keeps its file cache, for the next request raw.
fn again(mut c Ctx, raw string) {
	buf := raw.bytes()
	mut f := Frame{}
	n := frame(buf, mut f, Limits{}) or { panic(err) }
	unsafe {
		c.out.len = 0
	}
	parse_head(buf, f.head_end, mut c.head) or { panic(err) }
	c.begin(view(buf, 0, n))
}

fn static_get(mut c Ctx, dir string, rel string, extra string) string {
	again(mut c, 'GET /${rel} HTTP/1.1\r\nHost: x\r\n${extra}\r\n')
	c.static_file(dir, rel, precompressed: true)
	return c.out.bytestr()
}

fn cache_dir(name string) string {
	dir := os.join_path(os.temp_dir(), 'viltrum-fcache-${name}-${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir) or { panic(err) }
	return dir
}

// settle waits until a copy of what was just written may be kept (file_settle_ns).
fn settle() {
	time.sleep(30 * time.millisecond)
}

// A program that writes a file in place, in steps that leave its size and its times as they
// were, never leaves a half-written copy behind: whatever is on disk is what goes out.
fn test_writes_within_a_clock_tick() {
	dir := cache_dir('tick')
	defer {
		os.rmdir_all(dir) or {}
	}
	p := os.join_path(dir, 'a.txt')
	mut c := Ctx.new()
	c.send_date = false
	c.out = []u8{cap: 4096}
	for i in 0 .. 300 {
		text := '${i:04}'
		os.write_file(p, text) or { panic(err) }
		assert static_get(mut c, dir, 'a.txt', '').ends_with(text)
	}
	mut info := C.viltrum_file_info{}
	info.ctime = 1000
	info.ctime_ns = 5
	at := i64(1000) * 1_000_000_000 + 5
	assert !settled(&info, at) && !settled(&info, at + file_settle_ns - 1)
	assert !settled(&info, at - 3_600_000_000_000) // the clock was set back
	assert settled(&info, at + file_settle_ns)
	info.ctime_ns = 0 // as on a filesystem that keeps whole seconds
	assert !settled(&info, at + 1_900_000_000) && settled(&info, at + 2_000_000_000)
}

// Cached copies follow the disk: a rewrite of the same size, a file replaced by
// another with the same size and mtime, a deleted file, a replaced .br copy.
fn test_cache_follows_the_disk() {
	dir := cache_dir('follow')
	defer {
		os.rmdir_all(dir) or {}
	}
	p := os.join_path(dir, 'a.txt')
	os.write_file(p, 'aaaa') or { panic(err) }
	settle()
	mut c := Ctx.new()
	c.send_date = false
	c.out = []u8{cap: 4096}
	assert static_get(mut c, dir, 'a.txt', '').ends_with('\r\n\r\naaaa')
	assert static_get(mut c, dir, 'a.txt', '').ends_with('\r\n\r\naaaa')
	assert static_get(mut c, dir, 'a.txt', 'Range: bytes=1-2\r\n').ends_with('\r\n\r\naa')
	$if !windows {
		assert c.fcache.len == 1
	}
	os.write_file(p, 'bbbb') or { panic(err) }
	settle()
	assert static_get(mut c, dir, 'a.txt', '').ends_with('\r\n\r\nbbbb')
	// another inode, with the old size and mtime
	attr := os.stat(p) or { panic(err) }
	tmp := os.join_path(dir, 'a.tmp')
	os.write_file(tmp, 'cccc') or { panic(err) }
	os.utime(tmp, int(attr.atime), int(attr.mtime)) or { panic(err) }
	os.mv(tmp, p) or { panic(err) }
	assert static_get(mut c, dir, 'a.txt', '').ends_with('\r\n\r\ncccc')
	// a .br copy, served from the cache and replaced like the file
	os.write_file(p + '.br', 'BR-1') or { panic(err) }
	settle()
	assert static_get(mut c, dir, 'a.txt', 'Accept-Encoding: br\r\n').ends_with('\r\n\r\nBR-1')
	assert static_get(mut c, dir, 'a.txt', 'Accept-Encoding: br\r\n').ends_with('\r\n\r\nBR-1')
	os.write_file(p + '.br', 'BR-2') or { panic(err) }
	assert static_get(mut c, dir, 'a.txt', 'Accept-Encoding: br\r\n').ends_with('\r\n\r\nBR-2')
	os.rm(p + '.br') or { panic(err) }
	assert static_get(mut c, dir, 'a.txt', 'Accept-Encoding: br\r\n').ends_with('\r\n\r\ncccc')
	os.rm(p) or { panic(err) }
	assert static_get(mut c, dir, 'a.txt', '').starts_with('HTTP/1.1 404 ')
}

// Over HTTP/2 and HTTP/3 a cached body stays in the cache for the engine to frame
// (file_mem, out holds the head), and follows the disk the same way.
fn test_cached_body_is_left_for_h2_and_h3() {
	dir := cache_dir('mem')
	defer {
		os.rmdir_all(dir) or {}
	}
	p := os.join_path(dir, 'a.txt')
	os.write_file(p, 'aaaa') or { panic(err) }
	settle()
	mut c := Ctx.new()
	c.send_date = false
	c.out = []u8{cap: 4096}
	c.proto = 2
	r := static_get(mut c, dir, 'a.txt', '')
	$if windows {
		assert r.ends_with('\r\n\r\naaaa') // nothing is cached
		return
	}
	assert r.ends_with('\r\n\r\n') && unsafe { tos(c.file_mem, int(c.file_left)) } == 'aaaa'
	assert static_get(mut c, dir, 'a.txt', 'Range: bytes=1-2\r\n').ends_with('\r\n\r\n')
	assert unsafe { tos(c.file_mem, int(c.file_left)) } == 'aa'
	os.write_file(p, 'bbbb') or { panic(err) }
	settle()
	assert static_get(mut c, dir, 'a.txt', '').ends_with('\r\n\r\n')
	assert unsafe { tos(c.file_mem, int(c.file_left)) } == 'bbbb'
	c.proto = 0
	assert static_get(mut c, dir, 'a.txt', '').ends_with('\r\n\r\nbbbb') && isnil(c.file_mem)
}

// share_stats: what stat said, also that there is no such file, holds for the rest of the
// turn, for a request over HTTP/2 with no middleware and for nobody else.
fn test_stats_are_shared_within_a_turn() {
	dir := cache_dir('turn')
	defer {
		os.rmdir_all(dir) or {}
	}
	mut c := Ctx.new()
	c.out = []u8{cap: 4096}
	one := [Handler(fn (mut c Ctx) {})]
	status := fn [dir] (mut c Ctx, proto u8, chain []Handler) int {
		again(mut c, 'GET /a.txt HTTP/1.1\r\nHost: x\r\n\r\n')
		c.proto = proto
		c.chain = chain
		c.share_stats()
		c.static_file(dir, 'a.txt', precompressed: true)
		c.stat_share = false
		return c.status
	}
	assert status(mut c, 2, one) == 404
	os.write_file(os.join_path(dir, 'a.txt'), 'a') or { panic(err) }
	assert status(mut c, 2, one) == 404
	assert status(mut c, 0, one) == 200
	assert status(mut c, 3, one) == 200
	two := [one[0], one[0]]
	assert status(mut c, 2, two) == 200
	c.stat_turn++
	assert status(mut c, 2, one) == 200
	os.rm(os.join_path(dir, 'a.txt')) or { panic(err) }
	c.stat_turn++
	assert status(mut c, 2, one) == 404
	assert c.stats.len == stat_slots
}

// Past file_cache_max, files are still served, from disk.
fn test_cache_stays_within_its_budget() {
	dir := cache_dir('budget')
	defer {
		os.rmdir_all(dir) or {}
	}
	n := file_cache_max / file_inline_max + 3
	for i in 0 .. n {
		os.write_file(os.join_path(dir, '${i}.bin'), '${i % 10}'.repeat(file_inline_max)) or {
			panic(err)
		}
	}
	settle()
	mut c := Ctx.new()
	c.send_date = false
	c.out = []u8{cap: file_inline_max + 4096}
	for _ in 0 .. 2 {
		for i in 0 .. n {
			r := static_get(mut c, dir, '${i}.bin', '')
			assert r.starts_with('HTTP/1.1 200 ') && r.ends_with('${i % 10}'.repeat(64)), '${i}'
		}
	}
	assert c.fcache_bytes <= file_cache_max
	$if !windows {
		assert c.fcache.len == file_cache_max / file_inline_max
	}
}

// Files past file_inline_max are kept for HTTP/2 only, and leave half of the budget to
// the small ones.
fn test_large_files_are_kept_for_h2() {
	dir := cache_dir('large')
	defer {
		os.rmdir_all(dir) or {}
	}
	n := file_cache_max / file_cache_big
	for i in 0 .. n {
		os.write_file(os.join_path(dir, '${i}.bin'), '${i % 10}'.repeat(file_cache_big)) or {
			panic(err)
		}
	}
	os.write_file(os.join_path(dir, 'over.bin'), 'x'.repeat(file_cache_big + 1)) or { panic(err) }
	os.write_file(os.join_path(dir, 'small.txt'), 'small') or { panic(err) }
	settle()
	mut c := Ctx.new()
	c.send_date = false
	c.out = []u8{cap: 4096}
	c.proto = 2
	for name in ['over.bin', '0.bin', '0.bin', 'small.txt'] {
		static_get(mut c, dir, name, '')
		$if !windows {
			assert isnil(c.file_mem) == (name == 'over.bin'), name
			assert (c.file_fd >= 0) == (name == 'over.bin'), name
		}
		close_fd(c.file_fd)
	}
	// HTTP/1.1 has sendfile: it opens the file although there is a copy
	c.proto = 0
	static_get(mut c, dir, '0.bin', '')
	assert c.file_fd >= 0 && c.file_left == file_cache_big && isnil(c.file_mem)
	close_fd(c.file_fd)
	c.proto = 2
	for i in 0 .. n {
		static_get(mut c, dir, '${i}.bin', '')
		assert c.file_left == file_cache_big
		close_fd(c.file_fd)
	}
	assert c.fcache_bytes <= file_cache_max / 2
}
