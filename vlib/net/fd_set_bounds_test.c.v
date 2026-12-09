module net

import time

$if !windows {
	#include <sys/resource.h>

	struct C.rlimit {
	mut:
		rlim_cur u64
		rlim_max u64
	}

	fn C.getrlimit(resource int, limit &C.rlimit) int
	fn C.setrlimit(resource int, limit &C.rlimit) int

	fn test_select_rejects_negative_handle_before_fd_set() {
		select(-2, .read, 0) or {
			assert err.code() == C.EINVAL
			assert err.msg().contains('invalid socket handle')
			return
		}
		assert false, 'select accepted a negative descriptor'
	}

	// select(2) cannot wait on such a descriptor: an fd_set has no room for it.
	fn test_select_waits_on_a_descriptor_past_fd_setsize() ! {
		wanted := u64(C.FD_SETSIZE) + 16
		mut limit := C.rlimit{}
		assert C.getrlimit(C.RLIMIT_NOFILE, &limit) == 0
		if limit.rlim_cur < wanted {
			if limit.rlim_max < wanted {
				eprintln('skipping: this process may not open a descriptor past FD_SETSIZE')
				return
			}
			limit.rlim_cur = wanted
			assert C.setrlimit(C.RLIMIT_NOFILE, &limit) == 0
		}
		mut listener := listen_tcp(.ip, '127.0.0.1:0')!
		defer {
			listener.close() or {}
		}
		mut client := dial_tcp(listener.addr()!.str())!
		defer {
			client.close() or {}
		}
		mut server := listener.accept()!
		defer {
			server.close() or {}
		}
		high := C.fcntl(client.sock.handle, C.F_DUPFD, C.FD_SETSIZE)
		assert high >= C.FD_SETSIZE
		defer {
			C.close(high)
		}
		assert !select(high, .read, 0)!
		server.write_string('x')!
		assert select(high, .read, time.second)!
	}
}

$if windows {
	fn test_windows_select_checks_listener_readiness() ! {
		mut listener := listen_tcp(.ip, '127.0.0.1:0')!
		defer {
			listener.close() or {}
		}

		// Winsock fd_set holds SOCKET values, not POSIX integer bit positions.
		// A listening socket with no pending connection must not be ready.
		initially_ready := select(listener.sock.handle, .read, 0)!
		assert !initially_ready

		address := listener.sock.address()!
		mut client := dial_tcp(address.str())!
		defer {
			client.close() or {}
		}
		// A completed loopback connection must make the listener readable.
		connected_ready := select(listener.sock.handle, .read, 0)!
		assert connected_ready
	}
}
