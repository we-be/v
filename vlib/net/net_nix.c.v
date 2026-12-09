module net

import time

#include <unistd.h>
#include <sys/select.h>
#include <poll.h>
// inet.h is needed for inet_ntop on macos
#include <arpa/inet.h>
#include <netdb.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/tcp.h>

#flag solaris -lsocket

const is_windows = false

pub fn error_code() int {
	return C.errno
}

fn init() {
}

pub const msg_nosignal = C.MSG_NOSIGNAL
pub const msg_dontwait = C.MSG_DONTWAIT

pub const error_ewouldblock = int(C.EWOULDBLOCK)
pub const error_einprogress = int(C.EINPROGRESS)
pub const error_eagain = int(C.EAGAIN)
pub const error_eintr = int(C.EINTR)

fn C.unlink(&char) i32

fn C.poll(fds &C.pollfd, nfds u32, timeout i32) i32

struct C.pollfd {
	fd      i32
	events  i16
	revents i16
}

// max_poll_wait is the longest wait one poll call takes: its timeout is a C int of milliseconds.
const max_poll_wait = time.Duration(max_i32) * time.millisecond

// poll_wait waits until `test` would not block on `handle`, or until `timeout` passes.
// It uses poll(2), which takes the descriptor itself. select(2) takes an fd_set, a bitmap of
// FD_SETSIZE descriptors, so it cannot wait on a descriptor at or above that value.
// A hangup or an error on the descriptor counts as ready: the recv or send that follows reports it.
fn poll_wait(handle int, test Select, timeout time.Duration) !bool {
	if handle < 0 {
		return error_with_code('net: invalid socket handle for select', C.EINVAL)
	}
	if timeout < 0 {
		return error_with_code('net: invalid negative timeout for select', C.EINVAL)
	}
	mut pfd := C.pollfd{
		fd:     handle
		events: match test {
			.read { i16(C.POLLIN) }
			.write { i16(C.POLLOUT) }
			.except { i16(C.POLLPRI) }
		}
	}
	mut left := timeout
	for {
		// poll counts whole milliseconds: round up, so that a wait does not end early.
		step := if left > max_poll_wait { max_poll_wait } else { left }
		ms := if timeout == infinite_timeout {
			-1
		} else {
			int((step + time.millisecond - 1) / time.millisecond)
		}
		if socket_error(C.poll(&pfd, 1, ms))! > 0 {
			break
		}
		left -= step
		if left <= 0 {
			return false
		}
	}
	if pfd.revents & i16(C.POLLNVAL) != 0 {
		// select fails with EBADF on a descriptor that is not open; poll only flags it.
		ebadf := int(C.EBADF)
		return error_with_code('net: socket error: ${ebadf}', ebadf)
	}
	return true
}
