module src

import math

// The binary protocol of docs/PROTOCOL.md (the server side is server/proto/proto.go). Little-endian; every
// packet is one websocket binary frame starting with its opcode.

pub const proto_version = 1

// client -> server
pub const c_hello = u8(1)
pub const c_choose = u8(2)
pub const c_input = u8(3)
pub const c_respawn = u8(4)
pub const c_ping = u8(5)

// server -> client
pub const s_welcome = u8(1)
pub const s_snapshot = u8(2)
pub const s_cast = u8(3)
pub const s_damage = u8(4)
pub const s_death = u8(5)
pub const s_stats = u8(6)
pub const s_levelup = u8(7)
pub const s_pong = u8(8)
pub const s_notice = u8(9)
pub const s_need_dragon = u8(10)
pub const s_reward = u8(11)

// PacketWriter builds one packet.
pub struct PacketWriter {
pub mut:
	b []u8
}

pub fn packet(op u8) PacketWriter {
	mut w := PacketWriter{
		b: []u8{cap: 32}
	}
	w.b << op
	return w
}

pub fn (mut w PacketWriter) put_u8(v u8) {
	w.b << v
}

pub fn (mut w PacketWriter) put_i8(v i8) {
	w.b << u8(v)
}

pub fn (mut w PacketWriter) put_u16(v u16) {
	w.b << u8(v)
	w.b << u8(v >> 8)
}

pub fn (mut w PacketWriter) put_u32(v u32) {
	w.b << u8(v)
	w.b << u8(v >> 8)
	w.b << u8(v >> 16)
	w.b << u8(v >> 24)
}

pub fn (mut w PacketWriter) put_str(s string) {
	n := if s.len > 255 { 255 } else { s.len }
	w.b << u8(n)
	for i in 0 .. n {
		w.b << s[i]
	}
}

// PacketReader reads fields in order; reading past the end sets `bad` and returns zeros.
pub struct PacketReader {
	b []u8
mut:
	off int
pub mut:
	bad bool
}

pub fn reader(b []u8) PacketReader {
	return PacketReader{
		b:   b
		off: 1 // after the opcode
	}
}

fn (mut r PacketReader) need(n int) bool {
	if r.bad || r.off + n > r.b.len {
		r.bad = true
		return false
	}
	return true
}

pub fn (mut r PacketReader) get_u8() u8 {
	if !r.need(1) {
		return 0
	}
	v := r.b[r.off]
	r.off++
	return v
}

pub fn (mut r PacketReader) get_u16() u16 {
	if !r.need(2) {
		return 0
	}
	v := u16(r.b[r.off]) | (u16(r.b[r.off + 1]) << 8)
	r.off += 2
	return v
}

pub fn (mut r PacketReader) get_i16() i16 {
	return i16(r.get_u16())
}

pub fn (mut r PacketReader) get_u32() u32 {
	if !r.need(4) {
		return 0
	}
	v := u32(r.b[r.off]) | (u32(r.b[r.off + 1]) << 8) | (u32(r.b[r.off + 2]) << 16) | (u32(r.b[r.off + 3]) << 24)
	r.off += 4
	return v
}

pub fn (mut r PacketReader) get_i32() i32 {
	return i32(r.get_u32())
}

pub fn (mut r PacketReader) get_str() string {
	n := int(r.get_u8())
	if !r.need(n) {
		return ''
	}
	s := r.b[r.off..r.off + n].bytestr()
	r.off += n
	return s
}

// get_pos: a position in meters (sent as centimeters).
pub fn (mut r PacketReader) get_pos() (f32, f32) {
	x := f32(r.get_i16()) / 100
	z := f32(r.get_i16()) / 100
	return x, z
}

// get_yaw: an angle in degrees (sent in 256 steps).
pub fn (mut r PacketReader) get_yaw() f32 {
	return f32(r.get_u8()) * 360.0 / 256.0
}

// Stats — the player's own numbers.
pub struct Stats {
pub mut:
	level    int = 1
	exp      int
	exp_next int = 1
	gold     int
	hp       int
	max_hp   int = 1
	atk      int
	kills    int
}

pub fn (mut r PacketReader) get_stats() Stats {
	return Stats{
		level:    int(r.get_u16())
		exp:      int(r.get_u32())
		exp_next: int(math.max(1, int(r.get_u32())))
		gold:     int(r.get_u32())
		hp:       int(r.get_i32())
		max_hp:   int(math.max(1, int(r.get_i32())))
		atk:      int(r.get_u16())
		kills:    int(r.get_u32())
	}
}
