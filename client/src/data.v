module src

import velo.core

// What the client knows about dragons and monsters (numbers live on the server: server/game/data.go).

pub struct ElementInfo {
pub:
	name   string
	model  string // assets/models/<model>.glb
	desc   string
	color  core.Color // glow, bullets
	color2 core.Color
	body   core.Color // fallback model
	belly  core.Color
}

pub const elements = [
	ElementInfo{
		name:   'Rồng Lửa'
		model:  'dragon_fire'
		desc:   'Cầu lửa mạnh hơn 25%'
		color:  core.rgba(255, 150, 40, 255)
		color2: core.rgba(255, 70, 20, 255)
		body:   core.rgba(220, 70, 50, 255)
		belly:  core.rgba(255, 210, 150, 255)
	},
	ElementInfo{
		name:   'Rồng Băng'
		model:  'dragon_frost'
		desc:   'Luồng đạn làm chậm kẻ địch'
		color:  core.rgba(120, 220, 255, 255)
		color2: core.rgba(60, 140, 255, 255)
		body:   core.rgba(90, 170, 230, 255)
		belly:  core.rgba(225, 245, 255, 255)
	},
	ElementInfo{
		name:   'Rồng Lá'
		model:  'dragon_leaf'
		desc:   'Cú cào hút 15% máu'
		color:  core.rgba(140, 255, 110, 255)
		color2: core.rgba(40, 200, 90, 255)
		body:   core.rgba(80, 175, 80, 255)
		belly:  core.rgba(240, 230, 130, 255)
	},
]

pub struct MonsterInfo {
pub:
	name   string
	model  string
	height f32 // meters
	hover  f32 // flies this high
	color  core.Color
	color2 core.Color
	boss   bool
}

pub const monsters = [
	MonsterInfo{
		name:   'Cừu Bông'
		model:  'sheep'
		height: 1.0
		color:  core.rgba(245, 245, 240, 255)
		color2: core.rgba(50, 45, 45, 255)
	},
	MonsterInfo{
		name:   'Ong Độc'
		model:  'bee'
		height: 0.8
		hover:  0.8
		color:  core.rgba(250, 205, 40, 255)
		color2: core.rgba(40, 35, 30, 255)
	},
	MonsterInfo{
		name:   'Nhện Tím'
		model:  'spider'
		height: 1.0
		color:  core.rgba(130, 70, 170, 255)
		color2: core.rgba(230, 60, 90, 255)
	},
	MonsterInfo{
		name:   'Sói Xám'
		model:  'wolf'
		height: 1.3
		color:  core.rgba(130, 135, 145, 255)
		color2: core.rgba(230, 210, 120, 255)
	},
	MonsterInfo{
		name:   'Heo Rừng'
		model:  'boar'
		height: 1.4
		color:  core.rgba(140, 90, 60, 255)
		color2: core.rgba(245, 240, 220, 255)
	},
	MonsterInfo{
		name:   'Vua Sói'
		model:  'boss_wolfking'
		height: 3.2
		color:  core.rgba(70, 60, 80, 255)
		color2: core.rgba(255, 200, 60, 255)
		boss:   true
	},
]

pub const dragon_height = f32(1.15)

// height of every model the MOSS pipeline makes (its bounds run y 0..2)
pub const moss_model_height = f32(2.0)

// skills (Cast.skill)
pub const sk_claw = u8(1)
pub const sk_fireball = u8(2)
pub const sk_barrage = u8(3)
pub const sk_bite = u8(10)
pub const sk_web = u8(11)
pub const sk_slam = u8(12)
pub const sk_charge = u8(13)
pub const sk_sting = u8(14)

// cooldowns of the dragon's skills (for the HUD), seconds — as in server/game/data.go
pub const skill_cooldowns = {
	sk_claw:     f32(0.85)
	sk_fireball: f32(3.2)
	sk_barrage:  f32(5.5)
}

// entity states
pub const st_idle = u8(0)
pub const st_move = u8(1)
pub const st_attack = u8(2)
pub const st_dead = u8(3)

pub const player_speed = f32(6)
pub const world_half = f32(118)
pub const town_radius = f32(14)

pub fn monster_info(species int) MonsterInfo {
	if species >= 0 && species < monsters.len {
		return monsters[species]
	}
	return monsters[0]
}

pub fn element_info(e int) ElementInfo {
	if e >= 0 && e < elements.len {
		return elements[e]
	}
	return elements[0]
}
