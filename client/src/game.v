module src

import math
import os
import time
import velo.core
import velo.render
import velo.render3d
import velo.serialize

// Command-line / environment settings (main.v calls configure).
struct Config {
mut:
	server string
	name   string
	auto   bool // log in at once and roam by itself (demo, smoke test)
	quit   f32  // --quit-after N: close after N seconds (tests)
	fresh  bool // --new: forget the saved character and pick a new dragon
	debug  bool // --debug: show the stats overlay (F3 toggles it)
}

const cfg = &Config{}

pub fn configure(args []string) {
	mut c := unsafe { cfg }
	c.server = os.getenv('DRAGON_SERVER')
	for i, a in args {
		if a == '--server' && i + 1 < args.len {
			c.server = args[i + 1]
		} else if a == '--name' && i + 1 < args.len {
			c.name = args[i + 1]
		} else if a == '--auto' {
			c.auto = true
		} else if a == '--new' {
			c.fresh = true
		} else if a == '--debug' {
			c.debug = true
		} else if a == '--quit-after' && i + 1 < args.len {
			c.quit = args[i + 1].f32()
		}
	}
}

pub fn register_components(mut r serialize.Registry) {
	r.register[GameClient]()
	r.register[EntityView]()
	r.register[Fx]()
	r.register[FloatText]()
	r.register[Spin]()
}

enum Phase {
	login
	connecting
	choosing
	playing
}

struct Later {
	at f32
	f  fn () @[required]
}

// GameClient — the game: talks to the server, keeps the entities, moves our dragon (predicted locally and
// corrected by the server), drives the camera, the HUD and the effects.
pub struct GameClient {
	core.Component
pub mut:
	default_server string = 'ws://127.0.0.1:7350/ws'
	net            &Net        = unsafe { nil } @[hide]
	phase          Phase       @[hide]
	my_id          int         @[hide]
	element        int         @[hide]
	name           string      @[hide]
	stats          Stats       @[hide]
	ents           map[int]&EntityView @[hide]
	hud            &Hud        = unsafe { nil } @[hide]
	menus          &Menus      = unsafe { nil } @[hide]
	fx             &Fx         = unsafe { nil } @[hide]
	terrain        &render3d.Terrain3D = unsafe { nil } @[hide]
	server_x       f32         @[hide]
	server_z       f32         @[hide]
	in_x           f32         @[hide] // our input, -1..1 (x right, z forward)
	in_z           f32         @[hide]
	sent_x         i8          @[hide]
	sent_z         i8          @[hide]
	send_t         f32         @[hide]
	ping_t         f32         @[hide]
	ping_ms        int         @[hide]
	dbg_ui         &DebugOverlay = unsafe { nil } @[hide]
	clock          f32         @[hide]
	later          []Later     @[hide]
	shake_t        f32         @[hide]
	cam_pos        core.Vec3   @[hide]
	auto_t         f32         @[hide]
	auto_dir       f32         @[hide]
	dead           bool        @[hide]
	boss_id        int         @[hide]
	welcomed       bool        @[hide]
	srv_time       f64         @[hide] // estimated server time now (seconds), from the snapshots' ticks
	srv_synced     bool        @[hide]
}

// server_tick_rate: the server's ticks per second (snapshot ticks -> seconds).
const server_tick_rate = 20.0

// client_of: the scene's GameClient.
pub fn client_of(sc &core.Scene) &GameClient {
	if sc == unsafe { nil } {
		return unsafe { nil }
	}
	n := sc.find('Game') or { return unsafe { nil } }
	return n.get_component[GameClient]() or { unsafe { nil } }
}

pub fn (mut g GameClient) start() {
	g.net = new_net()
	mut sc := g.scene()
	if n := sc.find('World/Ground') {
		if t := n.get_component[render3d.Terrain3D]() {
			g.terrain = t
		}
	}
	if n := sc.find('World/Fx') {
		if f := n.get_component[Fx]() {
			g.fx = f
		}
	}
	build_world(mut sc, g.terrain)
	mut canvas := sc.find('HUD') or { panic('scene has no HUD node') }
	mut st := sc.store
	name := if cfg.name != '' { cfg.name } else { st.get_string('name', '') }
	server := if cfg.server != '' {
		cfg.server
	} else {
		st.get_string('server', g.default_server)
	}
	g.menus = build_menus(mut canvas, sc.assets, name, server)
	g.cam_pos = core.vec3(0, 14, -11)
	if cfg.auto {
		g.connect()
	}
}

// ground_at: the terrain height under a point.
pub fn (g &GameClient) ground_at(x f32, z f32) f32 {
	if g.terrain == unsafe { nil } {
		return 0
	}
	return g.terrain.height_at(x, z)
}

pub fn (g &GameClient) entity(id int) ?&EntityView {
	if e := g.ents[id] {
		return e
	}
	return none
}

pub fn (mut g GameClient) shake(sec f32) {
	g.shake_t = f32(math.max(g.shake_t, sec))
}

fn (mut g GameClient) after(sec f32, f fn ()) {
	g.later << Later{
		at: g.clock + sec
		f:  f
	}
}

fn (mut g GameClient) connect() {
	mut m := g.menus
	mut url := m.server_in.text.trim_space()
	if url == '' {
		url = g.default_server
	}
	if !url.contains('://') {
		url = 'ws://${url}'
	}
	if url.count('/') < 3 {
		url += '/ws'
	}
	g.name = m.name_in.text.trim_space()
	mut st := g.scene().store
	st.set_string('name', g.name)
	st.set_string('server', url)
	st.save() or {}
	m.status.text = 'Đang kết nối...'
	m.play.interactable = false
	g.phase = .connecting
	g.net.connect(url)
}

fn (mut g GameClient) send_hello() {
	mut p := packet(c_hello)
	p.put_u16(proto_version)
	p.put_str(if cfg.fresh { '' } else { g.scene().store.get_string('token', '') })
	p.put_str(g.name)
	g.net.send(p)
}

pub fn (mut g GameClient) update(dt f32) {
	g.clock += dt
	if g.srv_synced {
		g.srv_time += dt
	}
	if cfg.quit > 0 && g.clock > cfg.quit {
		eprintln('[dragon] quit after ${cfg.quit}s: phase ${g.phase}, entities ${g.ents.len}, level ${g.stats.level}, kills ${g.stats.kills}, gold ${g.stats.gold}, recv ${g.net.recv_bytes} B, sent ${g.net.sent_bytes} B')
		exit(0)
	}
	// timed client effects (bullets of a barrage, the boss's slam)
	if g.later.len > 0 {
		due := g.later.filter(it.at <= g.clock)
		g.later = g.later.filter(it.at > g.clock)
		for l in due {
			l.f()
		}
	}
	match g.phase {
		.login {
			if g.menus.play.clicked || (g.menus.name_in.submitted) {
				g.connect()
			}
		}
		.connecting {
			st := g.net.state()
			if st == .open && !g.welcomed {
				g.send_hello()
				g.welcomed = true
			}
			if st == .failed || st == .closed {
				g.back_to_login(g.net.last_error())
			}
		}
		.choosing {
			if g.menus.update_choose() || (cfg.auto && g.clock > 1) {
				mut p := packet(c_choose)
				p.put_u8(u8(g.menus.picked))
				p.put_str(g.name)
				g.net.send(p)
				g.menus.choose.active = false
				g.phase = .connecting
			}
		}
		.playing {
			st := g.net.state()
			if st == .failed || st == .closed {
				g.back_to_login(g.net.last_error())
				return
			}
			g.play(dt)
		}
	}
	for pkt in g.net.poll() {
		g.handle(pkt)
	}
}

fn (mut g GameClient) back_to_login(err string) {
	eprintln('[dragon] back to login: ${err}')
	g.net.close()
	g.phase = .login
	g.welcomed = false
	for _, mut e in g.ents {
		e.node.destroy()
	}
	g.ents.clear()
	if g.hud != unsafe { nil } {
		g.hud.root.destroy()
		g.hud = unsafe { nil }
		g.dbg_ui = unsafe { nil }
	}
	g.menus.login.active = true
	g.menus.choose.active = false
	g.menus.play.interactable = true
	g.menus.status.text = if err != '' { err } else { 'Mất kết nối' }
	g.my_id = 0
}

// ---------- playing ----------

fn (mut g GameClient) play(dt f32) {
	if g.dbg_ui != unsafe { nil } {
		mut d := g.dbg_ui
		d.update(mut g, dt)
	}
	mut inp := g.input()
	// joystick (or WASD / arrows on desktop). The camera looks along +z, so screen right is world -x and
	// screen up is world +z; the joystick's y grows downward.
	mut jx, mut jz := f32(0), f32(0)
	if g.hud != unsafe { nil } && g.hud.joystick.held {
		jx = -g.hud.joystick.value.x
		jz = -g.hud.joystick.value.y
	}
	jx -= inp.axis_x()
	jz -= inp.axis_y()
	if cfg.auto {
		jx, jz = g.auto_move(dt)
	}
	l := f32(math.sqrt(jx * jx + jz * jz))
	if l > 1 {
		jx /= l
		jz /= l
	}
	if g.dead {
		jx, jz = 0, 0
	}
	g.in_x, g.in_z = jx, jz
	qx := i8(math.round(jx * 127))
	qz := i8(math.round(jz * 127))
	g.send_t -= dt
	if qx != g.sent_x || qz != g.sent_z || g.send_t <= 0 {
		mut p := packet(c_input)
		p.put_i8(qx)
		p.put_i8(qz)
		g.net.send(p)
		g.sent_x, g.sent_z = qx, qz
		g.send_t = 0.25
	}
	g.ping_t -= dt
	if g.ping_t <= 0 {
		g.ping_t = 2
		mut p := packet(c_ping)
		p.put_u32(u32(time.ticks()))
		g.net.send(p)
	}
	// our dragon: predicted locally, pulled toward where the server will have it
	if mut me := g.ents[g.my_id] {
		mut t := render3d.transform3d(mut me.node)
		if !g.dead {
			t.position.x = clampf(t.position.x + jx * player_speed * dt, -world_half, world_half)
			t.position.z = clampf(t.position.z + jz * player_speed * dt, -world_half, world_half)
			if l > 0.05 {
				t.turn_toward(core.vec3(jx, 0, jz), 900 * dt)
			} else if me.attack_t > 0 {
				mut d := me.tyaw - t.rotation.y
				for d > 180 {
					d -= 360
				}
				for d < -180 {
					d += 360
				}
				t.rotation.y += d * f32(1 - math.exp(-14 * dt))
			}
		}
		lead := f32(g.ping_ms) / 2000 + 0.1
		ex := g.server_x + jx * player_speed * lead - t.position.x
		ez := g.server_z + jz * player_speed * lead - t.position.z
		if ex * ex + ez * ez > 16 {
			t.position.x, t.position.z = g.server_x, g.server_z
		} else {
			k := f32(1 - math.exp(-dt * if l > 0.05 { 2.0 } else { 5.0 }))
			t.position.x += ex * k
			t.position.z += ez * k
		}
		g.update_camera(t.position, dt)
	}
	if g.hud != unsafe { nil } {
		g.hud.update(dt, g.clock)
		g.update_plates()
		g.update_minimap()
		if g.hud.respawn.clicked || (cfg.auto && g.dead) {
			g.net.send(packet(c_respawn))
		}
	}
}

// auto_move: the demo player walks to the nearest monster and wanders when there is none.
fn (mut g GameClient) auto_move(dt f32) (f32, f32) {
	me := g.ents[g.my_id] or { return 0, 0 }
	p := me.world_pos()
	mut best := f32(1e9)
	mut to := core.Vec3{}
	for _, e in g.ents {
		if e.kind != 1 || e.state == st_dead || e.gone {
			continue
		}
		d := e.world_pos().distance(p)
		if d < best {
			best, to = d, e.world_pos()
		}
	}
	if best < 40 {
		if best < 2.2 {
			return 0, 0
		}
		d := (to - p).normalized()
		return d.x, d.z
	}
	g.auto_t -= dt
	if g.auto_t <= 0 {
		g.auto_t = 3
		g.auto_dir = f32(math.atan2(-p.x, -p.z + 40)) + f32(math.sin(g.clock)) * 0.8
	}
	return f32(math.sin(g.auto_dir)), f32(math.cos(g.auto_dir))
}

fn (mut g GameClient) update_camera(target core.Vec3, dt f32) {
	mut cam := g.scene().find('Camera') or { return }
	mut t := render3d.transform3d(mut cam)
	// a close, low third-person view (about 33 degrees down), so the creatures fill the screen
	want := core.vec3(target.x, target.y + 7.6, target.z - 9.6)
	g.cam_pos = g.cam_pos.lerp(want, f32(1 - math.exp(-6 * dt)))
	mut pos := g.cam_pos
	if g.shake_t > 0 {
		g.shake_t -= dt
		k := g.shake_t * 0.5
		pos = pos + core.vec3(f32(math.sin(g.clock * 70)) * k, f32(math.cos(g.clock * 83)) * k, 0)
	}
	t.position = pos
	// look at a point a bit above the dragon's feet
	look := core.vec3(target.x, target.y + 1.0, target.z + 1.2) - g.cam_pos
	pitch := f32(math.atan2(-look.y, math.sqrt(look.x * look.x + look.z * look.z)) * 180 / math.pi)
	t.rotation = core.vec3(-pitch, 180, 0)
	// ambient particles follow the view
	if mut amb := g.scene().find('World/Ambient') {
		render3d.transform3d(mut amb).position = core.vec3(target.x, target.y + 1.5, target.z + 4)
	}
}

// screen_of: a world point on the HUD canvas, and whether it is in front of the camera.
fn (g &GameClient) screen_of(p core.Vec3) (core.Vec2, bool) {
	cam_node := g.scene().find('Camera') or { return core.Vec2{}, false }
	cam := cam_node.get_component[render3d.Camera3D]() or { return core.Vec2{}, false }
	s, front := cam.world_to_screen(p)
	sc := g.scene()
	return core.vec2(sc.view_origin.x + s.x * sc.view_size.x, sc.view_origin.y + s.y * sc.view_size.y), front
}

fn (mut g GameClient) update_plates() {
	mut h := g.hud
	mut boss_seen := false
	for id, e in g.ents {
		if e.gone || e.state == st_dead {
			h.drop_plate(id)
			continue
		}
		at, front := g.screen_of(e.head_pos())
		boss := e.kind == 1 && monster_info(e.species).boss
		if boss {
			boss_seen = true
			h.boss_bar.progress = e.hp
			h.boss_l.text = 'Lv${e.level} ${e.name}'
		}
		mut pl := h.plate(id, e.name, e.level, e.kind == 1, boss, id == g.my_id)
		pl.active = front
		pl.position = at
		if hp := pl.find('HP') {
			if mut b := hp.get_component[render.ProgressBar]() {
				b.progress = e.hp
			}
		}
	}
	h.boss_box.active = boss_seen
}

// float_at: a floating text over a world point.
fn (mut g GameClient) float_at(p core.Vec3, text string, size int, color core.Color) {
	if g.hud == unsafe { nil } {
		return
	}
	at, front := g.screen_of(p)
	if front {
		g.hud.float_text(core.vec2(at.x + f32(math.sin(g.clock * 13)) * 14, at.y), text,
			size, color)
	}
}

// ---------- messages ----------

fn (mut g GameClient) handle(pkt []u8) {
	if pkt.len == 0 {
		return
	}
	mut r := reader(pkt)
	match pkt[0] {
		s_need_dragon {
			g.phase = .choosing
			g.menus.login.active = false
			g.menus.choose.active = true
		}
		s_welcome {
			g.on_welcome(mut r)
		}
		s_snapshot {
			g.on_snapshot(mut r)
		}
		s_cast {
			g.on_cast(mut r)
		}
		s_damage {
			g.on_damage(mut r)
		}
		s_death {
			id := int(r.get_u16())
			killer := int(r.get_u16())
			_ = killer
			if mut e := g.ents[id] {
				e.state = st_dead
				big := e.kind == 1 && monster_info(e.species).boss
				if !isnil(g.fx) {
					g.fx.death(e.world_pos(), big)
				}
				if big {
					g.shake(0.8)
				}
				if id == g.my_id {
					g.dead = true
					g.hud.death.active = true
				}
			}
		}
		s_stats {
			s := r.get_stats()
			if !r.bad {
				was_dead := g.dead
				g.stats = s
				if g.hud != unsafe { nil } {
					g.hud.set_stats(s, g.name)
				}
				if was_dead && s.hp > 0 {
					g.dead = false
					if g.hud != unsafe { nil } {
						g.hud.death.active = false
					}
					if mut me := g.ents[g.my_id] {
						me.state = st_idle
						g.after(0.15, fn [mut g] () {
							if mut me2 := g.ents[g.my_id] {
								if !isnil(g.fx) {
									g.fx.respawn(me2.world_pos(), g.my_id)
								}
							}
						})
					}
				}
			}
		}
		s_levelup {
			id := int(r.get_u16())
			level := int(r.get_u16())
			if mut e := g.ents[id] {
				e.level = level
				if !isnil(g.fx) {
					g.fx.level_up(e.world_pos(), id)
				}
				g.hud.drop_plate(id)
				if id == g.my_id {
					g.float_at(e.head_pos(), 'LÊN CẤP ${level}!', 34, gold)
					g.hud.notice('Rồng đã lên cấp ${level}!', 1)
				}
			}
		}
		s_pong {
			t := r.get_u32()
			g.ping_ms = int(u32(time.ticks()) - t)
			if g.hud != unsafe { nil } {
				g.hud.ping_l.text = '${g.ping_ms}ms'
			}
		}
		s_notice {
			kind := int(r.get_u8())
			text := r.get_str()
			if g.hud != unsafe { nil } {
				g.hud.notice(text, kind)
			} else {
				g.menus.status.text = text
			}
		}
		s_reward {
			_ := r.get_u16()
			exp := r.get_u32()
			gold_n := r.get_u32()
			if me := g.ents[g.my_id] {
				p := me.head_pos()
				g.float_at(core.vec3(p.x, p.y + 0.5, p.z), '+${exp} EXP', 20, core.rgba(170, 140,
					255, 255))
				if gold_n > 0 {
					g.after(0.2, fn [mut g, gold_n] () {
						if me2 := g.ents[g.my_id] {
							p2 := me2.head_pos()
							g.float_at(core.vec3(p2.x, p2.y + 0.2, p2.z), '+${gold_n} vàng', 20,
								gold)
						}
					})
				}
			}
		}
		else {}
	}
}

fn (mut g GameClient) on_welcome(mut r PacketReader) {
	ver := r.get_u16()
	g.my_id = int(r.get_u16())
	token := r.get_str()
	g.name = r.get_str()
	g.element = int(r.get_u8())
	_ := r.get_u8() // evolution stage (for the evolution feature)
	x, z := r.get_pos()
	_ := r.get_u32() // world seed
	g.stats = r.get_stats()
	if r.bad || ver != proto_version {
		g.back_to_login('Phiên bản không khớp với máy chủ')
		return
	}
	mut st := g.scene().store
	st.set_string('token', token)
	st.save() or {}
	g.server_x, g.server_z = x, z
	g.menus.login.active = false
	g.menus.choose.active = false
	mut sc := g.scene()
	mut canvas := sc.find('HUD') or { return }
	g.hud = build_hud(mut canvas, sc.assets, g.element)
	g.dbg_ui = build_debug(mut g.hud.root, cfg.debug || (g.dbg_ui != unsafe { nil } && g.dbg_ui.shown))
	g.hud.set_stats(g.stats, g.name)
	g.phase = .playing
	g.dead = false
	g.cam_pos = core.vec3(x, 14, z - 11)
	if !isnil(g.fx) {
		g.after(0.3, fn [mut g] () {
			if me := g.ents[g.my_id] {
				g.fx.respawn(me.world_pos(), g.my_id)
			}
		})
	}
}

fn (mut g GameClient) on_snapshot(mut r PacketReader) {
	st := f64(r.get_u32()) / server_tick_rate
	// the server clock: runs with the frames, pulled gently toward each snapshot's time (so network jitter does
	// not shake it) and reset on a big difference (first snapshot, reconnect, another server)
	if !g.srv_synced || math.abs(st - g.srv_time) > 1 {
		g.srv_time = st
		g.srv_synced = true
	} else {
		g.srv_time += (st - g.srv_time) * 0.1
	}
	n := int(r.get_u16())
	mut sc := g.scene()
	mut parent := sc.find('World/Entities') or { return }
	for _ in 0 .. n {
		id := int(r.get_u16())
		flags := r.get_u8()
		x, z := r.get_pos()
		yaw := r.get_yaw()
		hp := f32(r.get_u8()) / 255
		state := r.get_u8()
		mut kind, mut species, mut level, mut name := 0, 0, 0, ''
		if flags & 1 != 0 {
			kind = int(r.get_u8())
			species = int(r.get_u8())
			level = int(r.get_u16())
			name = r.get_str()
		}
		if r.bad {
			return
		}
		mut e := g.ents[id] or {
			if flags & 1 == 0 {
				continue
			}
			mut node := make_entity(sc.assets, kind, species, id == g.my_id)
			mut ev := node.get_component[EntityView]() or { continue }
			ev.id = id
			ev.level = level
			ev.name = name
			parent.add_child(mut node)
			ev.snap(x, z, yaw)
			ev.state = state
			g.ents[id] = ev
			ev
		}
		if flags & 1 != 0 {
			e.level = level
			e.name = name
		}
		if id == g.my_id {
			g.server_x, g.server_z = x, z
			e.tyaw = yaw
		} else {
			e.add_sample(st, x, z)
			e.tyaw = yaw
		}
		if e.state == st_dead && state != st_dead && id != g.my_id && !isnil(g.fx) {
			g.fx.respawn(e.world_pos(), id)
		}
		e.hp = hp
		e.state = state
	}
	gone := int(r.get_u16())
	for _ in 0 .. gone {
		id := int(r.get_u16())
		if mut e := g.ents[id] {
			if id != g.my_id {
				e.gone = true
				g.ents.delete(id)
				g.hud.drop_plate(id)
			}
		}
	}
}

fn (mut g GameClient) on_cast(mut r PacketReader) {
	caster := int(r.get_u16())
	skill := r.get_u8()
	target := int(r.get_u16())
	tx, tz := r.get_pos()
	count := int(r.get_u8())
	if r.bad || isnil(g.fx) {
		return
	}
	mut c := g.ents[caster] or { return }
	c.attack()
	if c.kind == 0 {
		c.tyaw = f32(math.atan2(tx - c.tx, tz - c.tz) * 180 / math.pi)
	}
	element := if c.kind == 0 { c.species } else { 0 }
	if caster == g.my_id && g.hud != unsafe { nil } {
		g.hud.cast(skill, g.clock)
	}
	ty := g.ground_at(tx, tz)
	target_pos := if t := g.ents[target] { t.chest_pos() } else { core.vec3(tx, ty + 0.6, tz) }
	mut fx := g.fx
	match skill {
		sk_claw {
			fx.claw(caster, element)
			if t := g.ents[target] {
				g.after(0.15, fn [mut fx, t, element] () {
					info := element_info(element)
					fx.burst_colored('spark', t.chest_pos(), 12, core.white, info.color)
				})
			}
		}
		sk_fireball {
			from := c.chest_pos() + core.vec3(0, 0.3, 0)
			fx.shoot(sk_fireball, from, target_pos, target, element)
			fx.burst_colored('spark', from, 10, core.rgba(255, 240, 200, 255), element_info(element).color)
		}
		sk_barrage {
			for i in 0 .. count {
				g.after(f32(i) * 0.1, fn [mut g, caster, target, target_pos, element] () {
					if cc := g.ents[caster] {
						yaw := cc.yaw_deg() * math.pi / 180
						side := f32(math.sin(g.clock * 40)) * 0.35
						from := cc.chest_pos() + core.vec3(f32(math.cos(yaw)) * side, 0.25, -f32(math.sin(yaw)) * side)
						g.fx.shoot(sk_barrage, from, target_pos, target, element)
					}
				})
			}
		}
		sk_web {
			fx.shoot(sk_web, c.chest_pos(), target_pos, target, 0)
		}
		sk_slam {
			at := core.vec3(tx, ty, tz)
			fx.warning(at, 4.5, 1.0)
			g.after(1.0, fn [mut g, at] () {
				g.fx.slam(at)
				g.shake(0.5)
			})
		}
		sk_charge {
			fx.burst('dust', c.world_pos(), 18)
		}
		else {}
	}
}

fn (mut g GameClient) on_damage(mut r PacketReader) {
	target := int(r.get_u16())
	source := int(r.get_u16())
	amount := r.get_u32()
	flags := r.get_u8()
	if r.bad {
		return
	}
	mut t := g.ents[target] or { return }
	p := t.head_pos()
	if flags & 2 != 0 {
		g.float_at(p, '+${amount}', 20, core.rgba(120, 255, 140, 255))
		if !isnil(g.fx) {
			g.fx.burst('heal', t.world_pos(), 6)
		}
		return
	}
	t.hit()
	crit := flags & 1 != 0
	if !isnil(g.fx) {
		g.fx.hit_spark(t.chest_pos(), crit)
	}
	if target == g.my_id {
		g.float_at(p, '-${amount}', 22, core.rgba(255, 90, 80, 255))
		g.shake(0.12)
	} else if source == g.my_id {
		if crit {
			g.float_at(p, '${amount}!', 32, core.rgba(255, 170, 40, 255))
		} else {
			g.float_at(p, '${amount}', 22, core.white)
		}
	} else {
		g.float_at(p, '${amount}', 16, core.rgba(210, 210, 220, 255))
	}
}

fn clampf(v f32, lo f32, hi f32) f32 {
	return if v < lo { lo } else if v > hi { hi } else { v }
}
