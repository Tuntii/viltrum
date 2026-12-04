module engine

const max_i64 = i64(9223372036854775807)

interface Source {
	next_ns() i64
mut:
	register(mut l &Loop)
	on_readable(mut l &Loop, fd int)
	on_writable(mut l &Loop, fd int)
	on_timer(mut l &Loop)
	on_close(mut l &Loop, fd int)
}