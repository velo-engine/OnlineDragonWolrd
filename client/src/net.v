module src

import net.websocket
import sync

pub enum NetState {
	idle
	connecting
	open
	closed
	failed
}

// Net — one websocket connection carrying binary frames. The socket runs on its own thread; packets wait in an
// inbox until the game takes them with poll() on the main thread.
@[heap]
pub struct Net {
mut:
	ws    &websocket.Client = unsafe { nil }
	mu    &sync.Mutex       = sync.new_mutex()
	inbox [][]u8
	st    NetState
	error string
pub mut:
	sent_bytes u64
	recv_bytes u64
}

pub fn new_net() &Net {
	return &Net{}
}

pub fn (mut n Net) state() NetState {
	n.mu.lock()
	s := n.st
	n.mu.unlock()
	return s
}

pub fn (mut n Net) last_error() string {
	n.mu.lock()
	e := n.error
	n.mu.unlock()
	return e
}

fn (mut n Net) set_state(s NetState, err string) {
	n.mu.lock()
	n.st = s
	if err != '' {
		n.error = err
	}
	n.mu.unlock()
}

// connect starts connecting in the background; state() becomes .open (or .failed).
pub fn (mut n Net) connect(url string) {
	n.close()
	n.mu.lock()
	n.inbox.clear()
	n.error = ''
	n.st = .connecting
	n.mu.unlock()
	spawn n.run(url)
}

fn on_frame(mut _ websocket.Client, msg &websocket.Message, p voidptr) ! {
	if msg.opcode != .binary_frame || msg.payload.len == 0 {
		return
	}
	mut n := unsafe { &Net(p) }
	n.mu.lock()
	n.inbox << msg.payload.clone()
	n.recv_bytes += u64(msg.payload.len)
	n.mu.unlock()
}

fn (mut n Net) run(url string) {
	mut ws := websocket.new_client(url) or {
		n.set_state(.failed, 'Địa chỉ máy chủ sai: ${url}')
		return
	}
	ws.logger.set_level(.disabled)
	ws.on_message_ref(on_frame, n)
	ws.on_error(fn (mut _ websocket.Client, err string) ! {
		eprintln('[net] error: ${err}')
	})
	ws.on_close(fn (mut _ websocket.Client, code int, reason string) ! {
		eprintln('[net] closed ${code} ${reason}')
	})
	ws.connect() or {
		n.set_state(.failed, 'Không kết nối được ${url}')
		return
	}
	n.mu.lock()
	n.ws = ws
	n.st = .open
	n.mu.unlock()
	ws.listen() or {
		eprintln('[net] ${url}: ${err}')
		n.set_state(.closed, 'Mất kết nối tới máy chủ')
		return
	}
	n.set_state(.closed, 'Máy chủ đã đóng kết nối')
}

// send writes one packet (ignored while not connected).
pub fn (mut n Net) send(p PacketWriter) {
	if n.state() != .open || n.ws == unsafe { nil } {
		return
	}
	n.ws.write(p.b, .binary_frame) or { return }
	n.mu.lock()
	n.sent_bytes += u64(p.b.len)
	n.mu.unlock()
}

// poll returns the packets that arrived since the last call.
pub fn (mut n Net) poll() [][]u8 {
	n.mu.lock()
	out := n.inbox.clone()
	n.inbox.clear()
	n.mu.unlock()
	return out
}

pub fn (mut n Net) close() {
	if n.ws != unsafe { nil } && n.state() == .open {
		n.ws.close(1000, 'bye') or {}
	}
	n.ws = unsafe { nil }
	n.set_state(.idle, '')
}
