module src

import velo.assets
import velo.core
import velo.render

// Small builders for UI made in code. Positions are the node's position inside its parent (screen units).

const gold = core.rgba(255, 210, 80, 255)
const outline_dark = core.rgba(20, 14, 30, 230)

fn ui_node(name string, pos core.Vec2, size core.Vec2) &core.Node {
	mut n := core.Node.new(name)
	n.position = pos
	n.add_component(&render.UITransform{
		size:   size
		anchor: core.vec2(0, 0)
	})
	return n
}

fn add(mut parent core.Node, mut n core.Node) &core.Node {
	parent.add_child(mut n)
	return n
}

fn ui_panel(mut parent core.Node, name string, pos core.Vec2, size core.Vec2, color core.Color, radius f32) &core.Node {
	mut n := ui_node(name, pos, size)
	n.add_component(&render.Panel{
		color:        color
		radius:       radius
		border_color: core.rgba(255, 255, 255, 40)
		border_width: 1
		block_input:  false
	})
	return add(mut parent, mut n)
}

fn ui_label(mut parent core.Node, name string, pos core.Vec2, size core.Vec2, text string, font_size int, color core.Color, align string) &render.Label {
	mut n := ui_node(name, pos, size)
	mut l := &render.Label{
		text:          text
		size:          font_size
		color:         color
		align:         align
		valign:        'middle'
		outline_color: outline_dark
		outline_width: 2
		shrink:        true
	}
	n.add_component(l)
	add(mut parent, mut n)
	return l
}

fn ui_bar(mut parent core.Node, name string, pos core.Vec2, size core.Vec2, fill core.Color) &render.ProgressBar {
	mut n := ui_node(name, pos, size)
	mut b := &render.ProgressBar{
		progress:   1
		fill_color: fill
		back_color: core.rgba(10, 8, 20, 170)
		radius:     size.y / 2
	}
	n.add_component(b)
	add(mut parent, mut n)
	return b
}

// ui_image: a picture from assets (by path) fitted in `size`, or nothing (none) when the file is missing.
fn ui_image(mut parent core.Node, db &assets.AssetDatabase, name string, path string, pos core.Vec2, size core.Vec2) ?&core.Node {
	id := db.id_of(path) or { return none }
	mut n := core.Node.new(name)
	n.position = core.vec2(pos.x + size.x / 2, pos.y + size.y / 2)
	n.add_component(&render.Sprite{
		texture: assets.ref[assets.Texture](id)
		size:    size
	})
	return add(mut parent, mut n)
}

fn ui_button(mut parent core.Node, name string, pos core.Vec2, size core.Vec2, text string, color core.Color) &render.Button {
	mut n := ui_node(name, pos, size)
	n.add_component(&render.Panel{
		color:        color
		radius:       size.y / 2
		border_color: core.rgba(255, 255, 255, 140)
		border_width: 2
	})
	mut b := &render.Button{}
	n.add_component(b)
	add(mut parent, mut n)
	ui_label(mut n, 'Text', core.vec2(0, 0), size, text, 26, core.white, 'center')
	return b
}

fn widget(mut n core.Node, w render.Widget) {
	n.add_component(&render.Widget{
		...w
	})
}

// FloatText — a number or word that rises and fades, then removes its node.
pub struct FloatText {
	core.Component
pub mut:
	rise f32 = 46
	life f32 = 0.9
	t    f32
	base core.Vec2
}

pub fn (mut f FloatText) start() {
	f.base = f.node.position
}

pub fn (mut f FloatText) update(dt f32) {
	f.t += dt
	k := f.t / f.life
	if k >= 1 {
		f.node.destroy()
		return
	}
	// pop up, then drift
	f.node.position = core.vec2(f.base.x, f.base.y - f.rise * ease_out(k))
	sc := if k < 0.15 { 0.6 + k / 0.15 * 0.6 } else { 1.2 - f32(0.2) * ((k - 0.15) / 0.85) }
	f.node.scale = core.vec2(sc, sc)
	if mut l := f.node.get_component[render.Label]() {
		a := if k < 0.6 { f32(255) } else { 255 * (1 - (k - 0.6) / 0.4) }
		l.color = core.rgba(l.color.r, l.color.g, l.color.b, u8(a))
		l.outline_color = core.rgba(20, 14, 30, u8(a * 0.9))
	}
}
