module engine

// The table against a plain map, over fds as the kernel gives them (the lowest free
// number, some of them other workers') and in strides, opened and closed at random.
fn test_fd_table_agrees_with_a_map() {
	for stride in [1, 64, 4096] {
		mut t := FdTable{}
		mut want := map[int]&Conn{}
		mut seed := u32(stride)
		for _ in 0 .. 20_000 {
			seed = seed * 1664525 + 1013904223
			fd := int((seed >> 8) % 700) * stride
			if fd in want {
				t.delete(fd)
				want.delete(fd)
			} else {
				c := &Conn{
					fd: fd
				}
				t.set(fd, c)
				want[fd] = c
			}
			assert t.n == want.len
			assert isnil(t.get(fd)) == (fd !in want)
		}
		for fd in 0 .. 700 {
			c := t.get(fd * stride)
			if fd * stride in want {
				assert c.fd == fd * stride
			} else {
				assert isnil(c)
			}
		}
		assert t.keys.len <= 2048
	}
}

fn test_fd_table_empty_and_unknown_fds() {
	mut t := FdTable{}
	assert isnil(t.get(5))
	t.delete(5)
	t.set(5, &Conn{
		fd: 5
	})
	assert isnil(t.get(-1))
	assert isnil(t.get(6))
	t.delete(6)
	assert t.get(5).fd == 5
	t.delete(5)
	assert t.n == 0 && isnil(t.get(5))
}
