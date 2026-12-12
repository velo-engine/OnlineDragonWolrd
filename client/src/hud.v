module src

import math
import velo.assets
import velo.core
import velo.render

// Hud — the in-game screen: dragon card (name, level, HP, EXP), gold, the joystick, the three auto skills with
// their cooldowns, the boss bar, notices, name plates over creatures and floating numbers.
@[heap]
pub struct Hud {
pub mut:
	root       &core.Node = unsafe { nil }
	plates     &core.Node = unsafe { nil }
	floats     &core.Node = unsafe { nil }
	name_l     &render.Label       = unsafe { nil }
	level_l    &render.Label       = unsafe { nil }
	hp_bar     &render.ProgressBar = unsafe { nil }
	hp_l       &render.Label       = unsafe { nil }
	exp_bar    &render.ProgressBar = unsafe { nil }
	gold_l     &render.Label       = unsafe { nil }
	kills_l    &render.Label       = unsafe { nil }
	ping_l     &render.Label       = unsafe { nil }
	notice_l   &render.Label       = unsafe { nil }
	notice_t   f32
	boss_box   &core.Node          = unsafe { nil }
	boss_bar   &render.ProgressBar = unsafe { nil }
	boss_l     &render.Label       = unsafe { nil }
	joystick   &render.Joystick    = unsafe { nil }
	cd_bars    map[u8]&render.ProgressBar
	cd_labels  map[u8]&render.Label
	cd_end     map[u8]f32
	cd_glow    map[u8]&core.Node
	death      &core.Node    = unsafe { nil }
	respawn    &render.Button = unsafe { nil }
	plate_of   map[int]&core.Node
	portrait   &core.Node = unsafe { nil }
	minimap    &Minimap   = unsafe { nil }
}

pub fn build_hud(mut canvas core.Node, db &assets.AssetDatabase, element int) &Hud {
	mut h := &Hud{}
	mut root := ui_node('Game', core.vec2(0, 0), core.vec2(540, 960))
	widget(mut root, render.Widget{
		align_left:   true
		align_right:  true
		align_top:    true
		align_bottom: true
		safe_area:    false
	})
	canvas.add_child(mut root)
	h.root = root
	// under everything: name plates and floating numbers
	mut plates := core.Node.new('Plates')
	h.plates = add(mut root, mut plates)
	mut floats := core.Node.new('Floats')
	h.floats = add(mut root, mut floats)

	// ---- dragon card, top left
	mut card := ui_panel(mut root, 'Card', core.vec2(0, 0), core.vec2(300, 92), core.rgba(18, 16, 38,
		190), 18)
	widget(mut card, render.Widget{
		align_left: true
		left:       10
		align_top:  true
		top:        10
	})
	info := element_info(element)
	mut ring := ui_panel(mut card, 'Ring', core.vec2(8, 8), core.vec2(76, 76), info.color2, 38)
	if p := ui_image(mut ring, db, 'Portrait', 'ui/portrait_${info.model}.png', core.vec2(4, 4),
		core.vec2(68, 68))
	{
		h.portrait = p
	} else {
		ui_label(mut ring, 'Glyph', core.vec2(0, 0), core.vec2(76, 76), info.name.runes()[5..6].string(),
			34, core.white, 'center')
	}
	h.level_l = ui_label(mut card, 'Level', core.vec2(56, 62), core.vec2(40, 26), '1', 18, gold,
		'center')
	h.name_l = ui_label(mut card, 'Name', core.vec2(94, 6), core.vec2(196, 26), '', 20, core.white,
		'left')
	h.hp_bar = ui_bar(mut card, 'HP', core.vec2(94, 36), core.vec2(196, 22), core.rgba(235, 60, 70,
		255))
	h.hp_l = ui_label(mut card, 'HPText', core.vec2(94, 36), core.vec2(196, 22), '', 15, core.white,
		'center')
	h.exp_bar = ui_bar(mut card, 'EXP', core.vec2(94, 64), core.vec2(196, 12), core.rgba(255, 200,
		60, 255))

	// ---- gold and kills, top right
	mut purse := ui_panel(mut root, 'Purse', core.vec2(0, 0), core.vec2(150, 76), core.rgba(18, 16,
		38, 190), 16)
	widget(mut purse, render.Widget{
		align_right: true
		right:       10
		align_top:   true
		top:         10
	})
	ui_panel(mut purse, 'Coin', core.vec2(12, 12), core.vec2(22, 22), gold, 11)
	h.gold_l = ui_label(mut purse, 'Gold', core.vec2(42, 8), core.vec2(100, 30), '0', 20, gold,
		'left')
	h.kills_l = ui_label(mut purse, 'Kills', core.vec2(12, 40), core.vec2(90, 26), 'Hạ: 0', 15,
		core.rgba(220, 220, 235, 255), 'left')
	h.ping_l = ui_label(mut purse, 'Ping', core.vec2(92, 40), core.vec2(52, 26), '', 13, core.rgba(150,
		230, 150, 255), 'right')

	// ---- minimap, under the purse
	h.minimap = build_minimap(mut root, info)

	// ---- notice banner
	mut nb := ui_node('Notice', core.vec2(0, 0), core.vec2(520, 40))
	widget(mut nb, render.Widget{
		align_center_x: true
		align_top:      true
		top:            270
	})
	root.add_child(mut nb)
	h.notice_l = ui_label(mut nb, 'Text', core.vec2(0, 0), core.vec2(520, 40), '', 22, core.white,
		'center')

	// ---- boss bar
	mut bb := ui_node('Boss', core.vec2(0, 0), core.vec2(360, 50))
	widget(mut bb, render.Widget{
		align_center_x: true
		align_top:      true
		top:            314
	})
	root.add_child(mut bb)
	h.boss_l = ui_label(mut bb, 'Name', core.vec2(0, 0), core.vec2(360, 24), 'Vua Sói', 20, core.rgba(255,
		120, 90, 255), 'center')
	h.boss_bar = ui_bar(mut bb, 'Bar', core.vec2(0, 26), core.vec2(360, 18), core.rgba(200, 40, 60,
		255))
	bb.active = false
	h.boss_box = bb

	// ---- joystick: the lower-left of the screen is its touch area, the stick appears under the thumb
	mut js := ui_node('Stick', core.vec2(0, 0), core.vec2(300, 420))
	widget(mut js, render.Widget{
		align_left:   true
		left:         0
		align_bottom: true
		bottom:       0
	})
	mut joy := &render.Joystick{
		radius:   62
		floating: true
		base:     'Base'
		knob:     'Base/Knob'
	}
	js.add_component(joy)
	mut base := ui_node('Base', core.vec2(150, 290), core.vec2(150, 150))
	base.get_component[render.UITransform]() or { panic('ui') }.anchor = core.vec2(0.5, 0.5)
	base.add_component(&render.Panel{
		color:        core.rgba(255, 255, 255, 40)
		radius:       75
		border_color: core.rgba(255, 255, 255, 120)
		border_width: 3
		block_input:  false
	})
	mut knob := ui_node('Knob', core.vec2(0, 0), core.vec2(70, 70))
	knob.get_component[render.UITransform]() or { panic('ui') }.anchor = core.vec2(0.5, 0.5)
	knob.add_component(&render.Panel{
		color:        core.rgba(255, 255, 255, 170)
		radius:       35
		border_color: info.color
		border_width: 3
		block_input:  false
	})
	base.add_child(mut knob)
	js.add_child(mut base)
	root.add_child(mut js)
	h.joystick = joy

	// ---- the three skills, lower right (they cast by themselves)
	mut skills := ui_node('Skills', core.vec2(0, 0), core.vec2(230, 250))
	widget(mut skills, render.Widget{
		align_right:  true
		right:        8
		align_bottom: true
		bottom:       12
	})
	root.add_child(mut skills)
	ui_label(mut skills, 'Auto', core.vec2(110, 0), core.vec2(120, 26), 'TỰ ĐỘNG', 15, core.rgba(160,
		255, 160, 255), 'center')
	specs := [
		SkillSlot{sk_fireball, 'icon_fireball', 'Cầu lửa', core.vec2(128, 34), 92},
		SkillSlot{sk_barrage, 'icon_barrage', 'Luồng đạn', core.vec2(20, 112), 80},
		SkillSlot{sk_claw, 'icon_claw', 'Cào', core.vec2(124, 150), 92},
	]
	for s in specs {
		h.skill_button(mut skills, db, s, info)
	}

	// ---- death screen
	mut death := ui_panel(mut root, 'Death', core.vec2(0, 0), core.vec2(540, 960), core.rgba(30, 0,
		10, 150), 0)
	widget(mut death, render.Widget{
		align_left:   true
		align_right:  true
		align_top:    true
		align_bottom: true
		safe_area:    false
	})
	mut dbox := ui_node('Box', core.vec2(0, 0), core.vec2(400, 220))
	widget(mut dbox, render.Widget{
		align_center_x: true
		align_center_y: true
	})
	death.add_child(mut dbox)
	ui_label(mut dbox, 'Title', core.vec2(0, 0), core.vec2(400, 60), 'Rồng đã gục ngã!', 34, core.rgba(255,
		120, 110, 255), 'center')
	ui_label(mut dbox, 'Hint', core.vec2(0, 60), core.vec2(400, 40), 'Hồi sinh ở làng để chiến tiếp', 18,
		core.white, 'center')
	h.respawn = ui_button(mut dbox, 'Respawn', core.vec2(90, 130), core.vec2(220, 64), 'HỒI SINH',
		core.rgba(220, 130, 40, 255))
	death.active = false
	h.death = death
	return h
}

struct SkillSlot {
	id   u8
	icon string
	name string
	pos  core.Vec2
	size f32
}

fn (mut h Hud) skill_button(mut parent core.Node, db &assets.AssetDatabase, s SkillSlot, info ElementInfo) {
	sz := core.vec2(s.size, s.size)
	mut b := ui_panel(mut parent, s.icon, s.pos, sz, core.rgba(30, 24, 50, 230), s.size / 2)
	if mut p := b.get_component[render.Panel]() {
		p.border_color = info.color
		p.border_width = 3
	}
	if _ := ui_image(mut b, db, 'Icon', 'ui/${s.icon}.png', core.vec2(4, 4), core.vec2(s.size - 8,
		s.size - 8))
	{
	} else {
		ui_label(mut b, 'Name', core.vec2(0, 0), sz, s.name, 17, info.color, 'center')
	}
	// cooldown: a dark curtain going down, and the seconds left
	mut bar := ui_bar(mut b, 'CD', core.vec2(0, 0), sz, core.rgba(0, 0, 0, 170))
	bar.back_color = core.rgba(0, 0, 0, 0)
	bar.direction = 'vertical'
	bar.radius = s.size / 2
	bar.progress = 0
	h.cd_bars[s.id] = bar
	h.cd_labels[s.id] = ui_label(mut b, 'Sec', core.vec2(0, 0), sz, '', 24, core.white, 'center')
	mut glow := ui_panel(mut b, 'Glow', core.vec2(-6, -6), core.vec2(s.size + 12, s.size + 12),
		core.rgba(0, 0, 0, 0), (s.size + 12) / 2)
	if mut p := glow.get_component[render.Panel]() {
		p.border_color = core.rgba(255, 255, 255, 0)
		p.border_width = 4
	}
	h.cd_glow[s.id] = glow
}

// cast: a skill was used (cooldown starts).
pub fn (mut h Hud) cast(skill u8, now f32) {
	cd := skill_cooldowns[skill] or { return }
	h.cd_end[skill] = now + cd
	if mut g := h.cd_glow[skill] {
		if mut p := g.get_component[render.Panel]() {
			p.border_color = core.rgba(255, 255, 255, 255)
		}
	}
}

pub fn (mut h Hud) set_stats(s Stats, name string) {
	h.name_l.text = name
	h.level_l.text = '${s.level}'
	h.hp_bar.progress = f32(math.max(0, s.hp)) / f32(s.max_hp)
	h.hp_l.text = '${math.max(0, s.hp)} / ${s.max_hp}'
	h.exp_bar.progress = f32(s.exp) / f32(s.exp_next)
	h.gold_l.text = '${s.gold}'
	h.kills_l.text = 'Hạ: ${s.kills}'
}

pub fn (mut h Hud) notice(text string, kind int) {
	h.notice_l.text = text
	h.notice_l.color = match kind {
		1 { core.rgba(255, 190, 70, 255) }
		2 { core.rgba(255, 110, 100, 255) }
		else { core.white }
	}
	h.notice_t = 4
}

pub fn (mut h Hud) update(dt f32, now f32) {
	if h.notice_t > 0 {
		h.notice_t -= dt
		a := if h.notice_t > 0.6 { f32(255) } else { f32(math.max(f32(0), h.notice_t / 0.6)) * 255 }
		h.notice_l.color = core.rgba(h.notice_l.color.r, h.notice_l.color.g, h.notice_l.color.b,
			u8(a))
		h.notice_l.outline_color = core.rgba(20, 14, 30, u8(a * 0.9))
	}
	for id, mut bar in h.cd_bars {
		cd := skill_cooldowns[id] or { 1 }
		left := (h.cd_end[id] or { 0 }) - now
		if left > 0 {
			bar.progress = left / cd
			if mut l := h.cd_labels[id] {
				l.text = if left >= 1 { '${int(math.ceil(left))}' } else { '' }
			}
		} else {
			bar.progress = 0
			if mut l := h.cd_labels[id] {
				l.text = ''
			}
		}
		if mut g := h.cd_glow[id] {
			if mut p := g.get_component[render.Panel]() {
				a := f32(p.border_color.a) - dt * 900
				p.border_color = core.rgba(255, 255, 255, u8(math.max(f32(0), a)))
			}
		}
	}
}

// float_text shows a rising text at a screen point.
pub fn (mut h Hud) float_text(at core.Vec2, text string, size int, color core.Color) {
	mut n := ui_node('Float', at, core.vec2(0, 0))
	n.add_component(&render.Label{
		text:          text
		size:          size
		color:         color
		align:         'center'
		valign:        'middle'
		outline_color: outline_dark
		outline_width: 2.5
	})
	n.add_component(&FloatText{})
	h.floats.add_child(mut n)
}

// plate: the name plate of an entity (made on first use). Dragons get two lines, a title earned by level over
// "LvN · name" (yellow for your own dragon); monsters get "LvN · name" over a health bar.
pub fn (mut h Hud) plate(id int, name string, level int, hostile bool, boss bool, me bool) &core.Node {
	if p := h.plate_of[id] {
		return p
	}
	w := if boss { f32(120) } else { f32(76) }
	mut n := ui_node('Plate', core.vec2(0, 0), core.vec2(w, 30))
	if t := n.get_component[render.UITransform]() {
		mut tt := unsafe { t }
		tt.anchor = core.vec2(0.5, 1)
	}
	line := 'Lv${level} · ${name}'
	if !hostile {
		ui_label(mut n, 'Title', core.vec2(-w / 2 - 40, -40), core.vec2(w + 80, 18), level_title(level),
			13, core.rgba(255, 255, 255, 255), 'center')
		ui_label(mut n, 'Name', core.vec2(-w / 2 - 40, -22), core.vec2(w + 80, 18), line, 13, if me {
			core.rgba(255, 214, 70, 255)
		} else {
			core.rgba(255, 255, 255, 255)
		}, 'center')
		if !me {
			mut bar := ui_bar(mut n, 'HP', core.vec2(-w / 3, -4), core.vec2(w * 2 / 3, 5), core.rgba(80,
				220, 110, 255))
			_ = bar
		}
	} else {
		ui_label(mut n, 'Name', core.vec2(-w / 2 - 30, -30), core.vec2(w + 60, 18), line, if boss {
			17
		} else {
			13
		}, core.rgba(255, 236, 220, 255), 'center')
		mut bar := ui_bar(mut n, 'HP', core.vec2(-w / 2, -12), core.vec2(w, if boss { 10 } else { 7 }),
			core.rgba(230, 60, 60, 255))
		_ = bar
	}
	h.plates.add_child(mut n)
	h.plate_of[id] = n
	return n
}

// level_title: the rank shown over a dragon's name.
fn level_title(level int) string {
	return match true {
		level < 5 { 'Rồng Non' }
		level < 10 { 'Rồng Tập Bay' }
		level < 20 { 'Chiến Binh Rồng' }
		level < 30 { 'Hiệp Sĩ Rồng' }
		else { 'Rồng Huyền Thoại' }
	}
}

pub fn (mut h Hud) drop_plate(id int) {
	if mut p := h.plate_of[id] {
		p.destroy()
		h.plate_of.delete(id)
	}
}
