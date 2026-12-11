module src

import velo.core
import velo.render
import velo.render3d

// Debug stats overlay: FPS, frame time, 3D draw calls and triangles, the player's model size, entities, nodes,
// ping and network traffic. Toggle with F3, the small "DBG" button, or start with --debug.

struct DebugState {
mut:
	renderer &render3d.Renderer3D = unsafe { nil }
}

const dbg = &DebugState{}

// set_renderer: main.v hands over the 3D renderer so the overlay can read its counters.
pub fn set_renderer(r &render3d.Renderer3D) {
	mut d := unsafe { dbg }
	d.renderer = r
}

@[heap]
pub struct DebugOverlay {
pub mut:
	root   &core.Node    = unsafe { nil }
	panel  &core.Node    = unsafe { nil }
	toggle &render.Button = unsafe { nil }
	lines  []&render.Label
	shown  bool
	// smoothing / rates, refreshed twice a second
	acc_t     f32
	acc_n     int
	worst_ms  f32
	fps       f32
	avg_ms    f32
	last_recv u64
	last_sent u64
	down_bps  f32
	up_bps    f32
}

const debug_lines = 9

fn build_debug(mut hud_root core.Node, shown bool) &DebugOverlay {
	mut d := &DebugOverlay{
		shown: shown
	}
	mut root := ui_node('Debug', core.vec2(0, 0), core.vec2(300, 260))
	widget(mut root, render.Widget{
		align_left: true
		left:       10
		align_top:  true
		top:        112
	})
	hud_root.add_child(mut root)
	d.root = root
	d.toggle = ui_button(mut root, 'Toggle', core.vec2(0, 0), core.vec2(54, 28), 'DBG', core.rgba(40,
		40, 60, 200))
	d.panel = ui_panel(mut root, 'Panel', core.vec2(0, 34), core.vec2(300, 8 + debug_lines * 22),
		core.rgba(0, 0, 0, 170), 8)
	for i in 0 .. debug_lines {
		d.lines << ui_label(mut d.panel, 'L${i}', core.vec2(10, 4 + i * 22), core.vec2(284, 22),
			'', 14, core.rgba(255, 240, 120, 255), 'left')
	}
	d.panel.active = d.shown
	return d
}

fn (mut d DebugOverlay) update(mut g GameClient, dt f32) {
	inp := g.input()
	if inp.was_pressed(.f3) || d.toggle.clicked {
		d.shown = !d.shown
		d.panel.active = d.shown
	}
	ms := dt * 1000
	d.acc_t += dt
	d.acc_n++
	if ms > d.worst_ms {
		d.worst_ms = ms
	}
	if d.acc_t < 0.5 {
		return
	}
	d.fps = f32(d.acc_n) / d.acc_t
	d.avg_ms = d.acc_t * 1000 / f32(d.acc_n)
	d.down_bps = f32(g.net.recv_bytes - d.last_recv) / d.acc_t
	d.up_bps = f32(g.net.sent_bytes - d.last_sent) / d.acc_t
	d.last_recv, d.last_sent = g.net.recv_bytes, g.net.sent_bytes
	worst := d.worst_ms
	d.acc_t, d.acc_n, d.worst_ms = 0, 0, 0
	if !d.shown {
		return
	}
	r := dbg.renderer
	draws := if r != unsafe { nil } { r.draw_calls } else { 0 }
	tris := if r != unsafe { nil } { r.triangles } else { 0 }
	culled := if r != unsafe { nil } { r.culled } else { 0 }
	sh_draws := if r != unsafe { nil } { r.shadow_draw_calls } else { 0 }
	sh_tris := if r != unsafe { nil } { r.shadow_triangles } else { 0 }
	terrain_tris := if g.terrain != unsafe { nil } { g.terrain.resolution * g.terrain.resolution * 2 } else { 0 }
	// the models on screen: count each loaded skinned model and its triangles
	mut me_tris, mut models, mut skinned := 0, map[string]int{}, 0
	for id, e in g.ents {
		body := e.node.find('Body') or { continue }
		sk := body.get_component[render3d.SkinnedModel3D]() or { continue }
		if sk.data == unsafe { nil } {
			continue
		}
		mut n := 0
		for m in sk.data.meshes {
			n += m.indices.len / 3
		}
		skinned++
		models[sk.data.name] = n
		if id == g.my_id {
			me_tris = n
		}
	}
	mut sc := g.scene()
	vals := [
		'FPS ${d.fps:.0}   ${d.avg_ms:.1} ms (max ${worst:.1})',
		'Draw calls ${draws}   tris ${k(tris)}   bỏ qua ${culled}',
		'Bóng: ${sh_draws} draw   ${k(sh_tris)} tris',
		'  terrain ${k(terrain_tris)}   others ${k(tris - terrain_tris)}',
		'Rồng của bạn: ${if me_tris > 0 { k(me_tris) + ' tris' } else { 'hình khối (chưa có model)' }}',
		'Skinned ${skinned}   model khác nhau ${models.len}',
		'Entities ${g.ents.len}   nodes ${sc.node_count()}',
		'Ping ${g.ping_ms} ms',
		'Mạng: xuống ${d.down_bps / 1024:.2} KB/s, lên ${d.up_bps:.0} B/s',
	]
	for i, v in vals {
		d.lines[i].text = v
	}
}

fn k(n int) string {
	if n >= 10000 {
		return '${f32(n) / 1000:.0}k'
	}
	if n >= 1000 {
		return '${f32(n) / 1000:.1}k'
	}
	return n.str()
}
