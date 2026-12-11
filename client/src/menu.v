module src

import velo.assets
import velo.core
import velo.render

// Menus: the login screen (name, server) and the choice of the baby dragon for a new account.
@[heap]
pub struct Menus {
pub mut:
	login       &core.Node        = unsafe { nil }
	name_in     &render.TextInput = unsafe { nil }
	server_in   &render.TextInput = unsafe { nil }
	play        &render.Button    = unsafe { nil }
	status      &render.Label     = unsafe { nil }
	choose      &core.Node        = unsafe { nil }
	cards       []&core.Node
	card_btns   []&render.Button
	start       &render.Button = unsafe { nil }
	picked      int
}

fn full_screen(name string) &core.Node {
	mut n := ui_node(name, core.vec2(0, 0), core.vec2(540, 960))
	widget(mut n, render.Widget{
		align_left:   true
		align_right:  true
		align_top:    true
		align_bottom: true
		safe_area:    false
	})
	return n
}

fn centered(name string, size core.Vec2, top f32) &core.Node {
	mut n := ui_node(name, core.vec2(0, 0), size)
	widget(mut n, render.Widget{
		align_center_x: true
		align_top:      true
		top:            top
	})
	return n
}

fn text_field(mut parent core.Node, name string, pos core.Vec2, text string, hint string) &render.TextInput {
	mut box := ui_panel(mut parent, name, pos, core.vec2(400, 56), core.rgba(15, 12, 35, 210), 14)
	if mut p := box.get_component[render.Panel]() {
		p.border_color = core.rgba(255, 210, 120, 180)
		p.border_width = 2
		p.block_input = true
	}
	mut t := &render.TextInput{
		text:        text
		placeholder: hint
		size:        22
		max_length:  40
		padding:     14
	}
	box.add_component(t)
	return t
}

pub fn build_menus(mut canvas core.Node, db &assets.AssetDatabase, name string, server string) &Menus {
	mut m := &Menus{}
	// ---------- login ----------
	mut login := full_screen('Login')
	canvas.add_child(mut login)
	m.login = login
	mut bg := ui_panel(mut login, 'Bg', core.vec2(0, 0), core.vec2(540, 960), core.rgba(40, 70, 120,
		255), 0)
	widget(mut bg, render.Widget{
		align_left:   true
		align_right:  true
		align_top:    true
		align_bottom: true
		safe_area:    false
	})
	if mut art := ui_image(mut login, db, 'Art', 'ui/menu_bg.png', core.vec2(0, 0), core.vec2(540,
		960))
	{
		widget(mut art, render.Widget{
			align_center_x: true
			align_center_y: true
			safe_area:      false
		})
	}
	mut head := centered('Head', core.vec2(520, 200), 90)
	login.add_child(mut head)
	mut title := ui_label(mut head, 'Title', core.vec2(0, 0), core.vec2(520, 90), 'DRAGON WORLD',
		58, gold, 'center')
	title.outline_color = core.rgba(90, 30, 10, 255)
	title.outline_width = 4
	ui_label(mut head, 'Sub', core.vec2(0, 86), core.vec2(520, 40), 'Thung Lũng Rồng Con', 26,
		core.white, 'center')

	mut form := centered('Form', core.vec2(400, 360), 520)
	login.add_child(mut form)
	ui_label(mut form, 'NameL', core.vec2(4, 0), core.vec2(400, 28), 'Tên của bạn', 18, core.white,
		'left')
	m.name_in = text_field(mut form, 'NameBox', core.vec2(0, 30), name, 'Rồng Con')
	ui_label(mut form, 'ServerL', core.vec2(4, 96), core.vec2(400, 28), 'Máy chủ', 18, core.white,
		'left')
	m.server_in = text_field(mut form, 'ServerBox', core.vec2(0, 126), server, 'ws://127.0.0.1:7350/ws')
	m.server_in.size = 17
	m.play = ui_button(mut form, 'Play', core.vec2(60, 210), core.vec2(280, 72), 'VÀO GAME',
		core.rgba(230, 120, 40, 255))
	m.status = ui_label(mut form, 'Status', core.vec2(0, 292), core.vec2(400, 50), '', 17, core.rgba(255,
		230, 200, 255), 'center')

	// ---------- choose a dragon ----------
	mut ch := full_screen('Choose')
	canvas.add_child(mut ch)
	m.choose = ch
	mut cbg := ui_panel(mut ch, 'Bg', core.vec2(0, 0), core.vec2(540, 960), core.rgba(20, 24, 50,
		240), 0)
	widget(mut cbg, render.Widget{
		align_left:   true
		align_right:  true
		align_top:    true
		align_bottom: true
		safe_area:    false
	})
	mut top := centered('Top', core.vec2(520, 110), 40)
	ch.add_child(mut top)
	ui_label(mut top, 'Title', core.vec2(0, 0), core.vec2(520, 56), 'Chọn Rồng Con', 40, gold,
		'center')
	ui_label(mut top, 'Sub', core.vec2(0, 56), core.vec2(520, 40), 'Rồng sẽ tiến hóa khi lớn lên', 19,
		core.rgba(210, 220, 255, 255), 'center')
	mut list := centered('Cards', core.vec2(500, 640), 160)
	ch.add_child(mut list)
	for i, info in elements {
		mut card := ui_panel(mut list, 'Card${i}', core.vec2(0, f32(i) * 205), core.vec2(500, 190),
			core.rgba(35, 32, 70, 235), 22)
		if mut p := card.get_component[render.Panel]() {
			p.border_color = info.color2
			p.border_width = 2
			p.block_input = true
		}
		mut btn := &render.Button{}
		card.add_component(btn)
		mut art := ui_panel(mut card, 'Art', core.vec2(14, 14), core.vec2(162, 162), info.color2, 30)
		if _ := ui_image(mut art, db, 'Pic', 'ui/portrait_${info.model}.png', core.vec2(4, 4),
			core.vec2(154, 154))
		{
		} else {
			ui_label(mut art, 'Glyph', core.vec2(0, 0), core.vec2(162, 162), info.name.runes()[5..6].string(),
				72, core.white, 'center')
		}
		ui_label(mut card, 'Name', core.vec2(192, 18), core.vec2(290, 40), info.name, 30, info.color,
			'left')
		ui_label(mut card, 'Desc', core.vec2(192, 64), core.vec2(290, 30), info.desc, 18, core.white,
			'left')
		ui_label(mut card, 'Skills', core.vec2(192, 104), core.vec2(290, 60), 'Cào · Cầu lửa · Luồng đạn',
			16, core.rgba(200, 200, 230, 255), 'left')
		m.cards << card
		m.card_btns << btn
	}
	mut bottom := ui_node('Bottom', core.vec2(0, 0), core.vec2(300, 80))
	widget(mut bottom, render.Widget{
		align_center_x: true
		align_bottom:   true
		bottom:         40
	})
	ch.add_child(mut bottom)
	m.start = ui_button(mut bottom, 'Start', core.vec2(0, 0), core.vec2(300, 76), 'BẮT ĐẦU', core.rgba(230,
		120, 40, 255))
	ch.active = false
	m.pick(0)
	return m
}

// pick highlights card i.
pub fn (mut m Menus) pick(i int) {
	m.picked = i
	for k, mut c in m.cards {
		if mut p := c.get_component[render.Panel]() {
			info := elements[k]
			if k == i {
				p.color = core.rgba(70, 60, 120, 245)
				p.border_color = core.rgba(255, 230, 140, 255)
				p.border_width = 4
			} else {
				p.color = core.rgba(35, 32, 70, 235)
				p.border_color = info.color2
				p.border_width = 2
			}
		}
	}
}

// update: card taps. Returns true when START was pressed.
pub fn (mut m Menus) update_choose() bool {
	for i, b in m.card_btns {
		if b.clicked {
			m.pick(i)
		}
	}
	return m.start.clicked
}
