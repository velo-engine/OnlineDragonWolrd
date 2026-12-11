module src

import math
import velo.core
import velo.render

// Minimap — the whole world in a small square at the top right: the village, the roads, the hunting grounds and
// the boss arena (fixed), plus the creatures we see (red: monsters, blue: other dragons) and our dragon with
// the way it faces. The camera looks along +z, so on the map (like on screen) right is world -x and up is +z.

const mm_map = f32(132) // the map's side in screen units
const mm_pad = f32(6)
const mm_scale = mm_map / (2 * world_half)

@[heap]
pub struct Minimap {
pub mut:
	root  &core.Node    = unsafe { nil }
	dots  &core.Node    = unsafe { nil }
	me    &core.Node    = unsafe { nil }
	dir   &core.Node    = unsafe { nil }
	pos_l &render.Label = unsafe { nil }
	of    map[int]&core.Node
}

// mm_point: a world point on the map, inside the map node.
fn mm_point(x f32, z f32) core.Vec2 {
	return core.vec2(mm_map / 2 - x * mm_scale, mm_map / 2 - z * mm_scale)
}

// mm_dot: a round dot centered on `at`.
fn mm_dot(mut parent core.Node, name string, at core.Vec2, size f32, color core.Color, border core.Color) &core.Node {
	mut n := ui_node(name, at, core.vec2(size, size))
	if mut t := n.get_component[render.UITransform]() {
		t.anchor = core.vec2(0.5, 0.5)
	}
	n.add_component(&render.Panel{
		color:        color
		radius:       size / 2
		border_color: border
		border_width: if border.a > 0 { 1 } else { 0 }
		block_input:  false
	})
	return add(mut parent, mut n)
}

pub fn build_minimap(mut root core.Node, info ElementInfo) &Minimap {
	mut m := &Minimap{}
	mut box := ui_panel(mut root, 'Minimap', core.vec2(0, 0), core.vec2(mm_map + mm_pad * 2,

		mm_map + mm_pad * 2 + 20), core.rgba(18, 16, 38, 190), 16)
	widget(mut box, render.Widget{
		align_right: true
		right:       10
		align_top:   true
		top:         94
	})
	m.root = box
	mut mp := ui_panel(mut box, 'Map', core.vec2(mm_pad, mm_pad), core.vec2(mm_map, mm_map), core.rgba(52,
		96, 58, 220), 10)
	// roads from the village to every hunting ground (dots every few meters)
	road := core.rgba(196, 160, 110, 200)
	for z in zone_centers {
		e := z.mul(0.85)
		steps := int(e.length() / 5)
		for i in 1 .. steps {
			k := f32(i) / f32(steps)
			mm_dot(mut mp, 'Road', mm_point(e.x * k, e.y * k), 2.5, road, core.rgba(0, 0, 0, 0))
		}
	}
	// hunting grounds, the boss arena, the village crystal
	for i, z in zone_centers {
		if i == zone_centers.len - 1 {
			continue
		}
		mm_dot(mut mp, 'Zone', mm_point(z.x, z.y), 18 * mm_scale, core.rgba(120, 90, 60, 150), core.rgba(0,
			0, 0, 0))
	}
	boss := zone_centers.last()
	mm_dot(mut mp, 'Arena', mm_point(boss.x, boss.y), 28 * mm_scale, core.rgba(170, 60, 50, 170), core.rgba(255,
		120, 90, 200))
	mm_dot(mut mp, 'Village', mm_point(0, 0), 22 * mm_scale, core.rgba(170, 140, 255, 230), core.rgba(255,
		255, 255, 200))
	// creatures, then our dragon on top
	mut dots := core.Node.new('Dots')
	m.dots = add(mut mp, mut dots)
	m.dir = mm_dot(mut mp, 'Facing', mm_point(0, 0), 5, core.white, core.rgba(0, 0, 0, 0))
	m.me = mm_dot(mut mp, 'Me', mm_point(0, 0), 10, info.color, core.white)
	m.pos_l = ui_label(mut box, 'Pos', core.vec2(0, mm_map + mm_pad + 1), core.vec2(mm_map +
		mm_pad * 2, 18), '', 13, core.rgba(220, 220, 235, 255), 'center')
	return m
}

// update_minimap moves the dots to where the creatures are now.
fn (mut g GameClient) update_minimap() {
	if g.hud == unsafe { nil } || g.hud.minimap == unsafe { nil } {
		return
	}
	mut m := g.hud.minimap
	// drop the dots of creatures we no longer see
	mut stale := []int{}
	for id, _ in m.of {
		e := g.ents[id] or {
			stale << id
			continue
		}
		if e.gone {
			stale << id
		}
	}
	for id in stale {
		if mut d := m.of[id] {
			d.destroy()
		}
		m.of.delete(id)
	}
	for id, e in g.ents {
		p := e.world_pos()
		if id == g.my_id {
			m.me.position = mm_point(p.x, p.z)
			yaw := e.yaw_deg() * math.pi / 180
			fx, fz := f32(math.sin(yaw)), f32(math.cos(yaw))
			m.dir.position = core.vec2(m.me.position.x - fx * 8, m.me.position.y - fz * 8)
			m.pos_l.text = '${int(math.round(p.x))}, ${int(math.round(p.z))}'
			continue
		}
		mut d := m.of[id] or {
			boss := e.kind == 1 && monster_info(e.species).boss
			color, size := if e.kind == 0 {
				core.rgba(90, 170, 255, 255), f32(6)
			} else if boss {
				core.rgba(255, 90, 40, 255), f32(9)
			} else {
				core.rgba(235, 60, 60, 255), f32(4)
			}
			n := mm_dot(mut m.dots, 'Dot', core.vec2(0, 0), size, color, if boss {
				core.white
			} else {
				core.rgba(0, 0, 0, 0)
			})
			m.of[id] = n
			n
		}
		d.active = e.state != st_dead
		d.position = mm_point(p.x, p.z)
	}
}
