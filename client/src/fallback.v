module src

import math
import velo.core
import velo.render3d

// Stand-in figures made of primitives (about 1 unit tall; EntityView scales them to the creature's height),
// used while assets/models/<name>.glb is missing, and animated in code: bobbing, wing flaps, leg swings.

fn part(mut parent core.Node, name string, mesh string, pos core.Vec3, rot core.Vec3, scale core.Vec3, color core.Color, emissive core.Color) &core.Node {
	mut n := core.Node.new(name)
	n.add_component(&render3d.Transform3D{
		position: pos
		rotation: rot
		scale:    scale
	})
	n.add_component(&render3d.MeshRenderer3D{
		mesh:     mesh
		color:    color
		emissive: emissive
		rim:      0.3
	})
	parent.add_child(mut n)
	return n
}

const black = core.rgba(25, 20, 25, 255)
const no_glow = core.rgba(0, 0, 0, 255)
const white_c = core.rgba(250, 250, 250, 255)

fn v3(x f32, y f32, z f32) core.Vec3 {
	return core.vec3(x, y, z)
}

fn eyes(mut p core.Node, y f32, z f32, gap f32, size f32, color core.Color) {
	part(mut p, 'EyeL', 'sphere', v3(-gap, y, z), v3(0, 0, 0), v3(size, size, size * 0.7), color,
		if color.r > 200 && color.g < 100 { core.rgba(160, 20, 20, 255) } else { no_glow })
	part(mut p, 'EyeR', 'sphere', v3(gap, y, z), v3(0, 0, 0), v3(size, size, size * 0.7), color,
		if color.r > 200 && color.g < 100 { core.rgba(160, 20, 20, 255) } else { no_glow })
}

pub fn build_figure(mut body core.Node, fig string, species int) {
	match fig {
		'dragon' {
			info := element_info(species)
			c, b := info.body, info.belly
			part(mut body, 'Torso', 'sphere', v3(0, 0.38, 0), v3(0, 0, 0), v3(0.5, 0.56, 0.46), c, no_glow)
			part(mut body, 'Belly', 'sphere', v3(0, 0.36, 0.12), v3(0, 0, 0), v3(0.36, 0.44, 0.3), b, no_glow)
			mut head := part(mut body, 'Head', 'sphere', v3(0, 0.82, 0.05), v3(0, 0, 0), v3(0.5, 0.44, 0.46),
				c, no_glow)
			_ = head
			part(mut body, 'Snout', 'sphere', v3(0, 0.76, 0.27), v3(0, 0, 0), v3(0.26, 0.18, 0.2), b, no_glow)
			eyes(mut body, 0.88, 0.25, 0.11, 0.09, black)
			part(mut body, 'HornL', 'cone', v3(-0.12, 1.05, -0.02), v3(-20, 0, 15), v3(0.07, 0.16, 0.07), b, no_glow)
			part(mut body, 'HornR', 'cone', v3(0.12, 1.05, -0.02), v3(-20, 0, -15), v3(0.07, 0.16, 0.07), b, no_glow)
			part(mut body, 'WingL', 'cone', v3(-0.28, 0.58, -0.2), v3(0, 30, 70), v3(0.18, 0.42, 0.05), info.color2,
				no_glow)
			part(mut body, 'WingR', 'cone', v3(0.28, 0.58, -0.2), v3(0, -30, -70), v3(0.18, 0.42, 0.05), info.color2,
				no_glow)
			part(mut body, 'Tail', 'cone', v3(0, 0.22, -0.38), v3(-75, 0, 0), v3(0.13, 0.42, 0.13), c, no_glow)
			part(mut body, 'TailTip', 'sphere', v3(0, 0.12, -0.6), v3(0, 0, 0), v3(0.1, 0.1, 0.1), info.color,
				info.color2)
			part(mut body, 'LegL', 'capsule', v3(-0.15, 0.1, 0), v3(0, 0, 0), v3(0.12, 0.13, 0.12), c, no_glow)
			part(mut body, 'LegR', 'capsule', v3(0.15, 0.1, 0), v3(0, 0, 0), v3(0.12, 0.13, 0.12), c, no_glow)
			part(mut body, 'ArmL', 'capsule', v3(-0.24, 0.45, 0.12), v3(40, 0, 20), v3(0.07, 0.11, 0.07), c, no_glow)
			part(mut body, 'ArmR', 'capsule', v3(0.24, 0.45, 0.12), v3(40, 0, -20), v3(0.07, 0.11, 0.07), c, no_glow)
		}
		'sheep' {
			part(mut body, 'Wool', 'sphere', v3(0, 0.5, 0), v3(0, 0, 0), v3(0.62, 0.5, 0.7), white_c, no_glow)
			part(mut body, 'Head', 'sphere', v3(0, 0.62, 0.42), v3(0, 0, 0), v3(0.26, 0.3, 0.28), black, no_glow)
			eyes(mut body, 0.68, 0.55, 0.08, 0.05, white_c)
			part(mut body, 'HornL', 'torus', v3(-0.14, 0.72, 0.38), v3(0, 90, 0), v3(0.1, 0.1, 0.1), core.rgba(200,
				180, 140, 255), no_glow)
			part(mut body, 'HornR', 'torus', v3(0.14, 0.72, 0.38), v3(0, 90, 0), v3(0.1, 0.1, 0.1), core.rgba(200,
				180, 140, 255), no_glow)
			for i, p in [v3(-0.2, 0.12, 0.22), v3(0.2, 0.12, 0.22), v3(-0.2, 0.12, -0.22), v3(0.2, 0.12, -0.22)] {
				part(mut body, 'Leg${i}', 'cylinder', p, v3(0, 0, 0), v3(0.08, 0.24, 0.08), black, no_glow)
			}
		}
		'bee' {
			y, ylw := core.rgba(250, 205, 40, 255), core.rgba(250, 205, 40, 255)
			_ = ylw
			part(mut body, 'Body', 'sphere', v3(0, 0.45, -0.08), v3(0, 0, 0), v3(0.36, 0.36, 0.5), y, no_glow)
			part(mut body, 'Stripe1', 'torus', v3(0, 0.45, -0.05), v3(90, 0, 0), v3(0.33, 0.33, 0.33), black, no_glow)
			part(mut body, 'Stripe2', 'torus', v3(0, 0.45, -0.25), v3(90, 0, 0), v3(0.28, 0.28, 0.28), black, no_glow)
			part(mut body, 'Head', 'sphere', v3(0, 0.55, 0.28), v3(0, 0, 0), v3(0.28, 0.28, 0.28), black, no_glow)
			eyes(mut body, 0.6, 0.38, 0.09, 0.07, core.rgba(230, 40, 40, 255))
			part(mut body, 'Stinger', 'cone', v3(0, 0.4, -0.55), v3(-90, 0, 0), v3(0.07, 0.2, 0.07), black, no_glow)
			mut wl := part(mut body, 'WingL', 'disc', v3(-0.22, 0.75, -0.05), v3(0, 0, 25), v3(0.3, 1, 0.18),
				core.rgba(220, 240, 255, 170), core.rgba(60, 60, 80, 255))
			mut wr := part(mut body, 'WingR', 'disc', v3(0.22, 0.75, -0.05), v3(0, 0, -25), v3(0.3, 1, 0.18),
				core.rgba(220, 240, 255, 170), core.rgba(60, 60, 80, 255))
			for w in [wl, wr] {
				if mut mr := w.get_component[render3d.MeshRenderer3D]() {
					mr.blend = 'alpha'
					mr.double_sided = true
				}
			}
		}
		'spider' {
			pc := core.rgba(130, 70, 170, 255)
			part(mut body, 'Abdomen', 'sphere', v3(0, 0.42, -0.3), v3(0, 0, 0), v3(0.5, 0.42, 0.55), pc, no_glow)
			part(mut body, 'Thorax', 'sphere', v3(0, 0.36, 0.15), v3(0, 0, 0), v3(0.36, 0.3, 0.36), pc, no_glow)
			part(mut body, 'Mark', 'sphere', v3(0, 0.62, -0.32), v3(0, 0, 0), v3(0.2, 0.08, 0.24), core.rgba(230,
				60, 90, 255), core.rgba(90, 10, 20, 255))
			eyes(mut body, 0.42, 0.32, 0.07, 0.06, core.rgba(255, 50, 60, 255))
			for side in [f32(-1), 1] {
				for k in 0 .. 4 {
					z := 0.3 - f32(k) * 0.16
					part(mut body, 'Leg${int(side)}${k}', 'cylinder', v3(side * 0.34, 0.28, z), v3(0, 0,
						side * 55), v3(0.04, 0.32, 0.04), core.rgba(70, 35, 90, 255), no_glow)
				}
			}
		}
		'wolf', 'boss_wolfking' {
			boss := fig == 'boss_wolfking'
			c := if boss { core.rgba(70, 60, 80, 255) } else { core.rgba(130, 135, 145, 255) }
			light := if boss { core.rgba(120, 100, 120, 255) } else { core.rgba(210, 210, 215, 255) }
			part(mut body, 'Torso', 'capsule', v3(0, 0.5, -0.05), v3(90, 0, 0), v3(0.3, 0.42, 0.3), c, no_glow)
			part(mut body, 'Head', 'sphere', v3(0, 0.75, 0.45), v3(0, 0, 0), v3(0.32, 0.3, 0.34), c, no_glow)
			part(mut body, 'Snout', 'cone', v3(0, 0.7, 0.66), v3(90, 0, 0), v3(0.12, 0.2, 0.1), light, no_glow)
			eyes(mut body, 0.82, 0.6, 0.09, 0.06, if boss { core.rgba(255, 40, 30, 255) } else { core.rgba(250,
					210, 60, 255) })
			part(mut body, 'EarL', 'cone', v3(-0.12, 0.97, 0.4), v3(0, 0, 10), v3(0.08, 0.16, 0.06), c, no_glow)
			part(mut body, 'EarR', 'cone', v3(0.12, 0.97, 0.4), v3(0, 0, -10), v3(0.08, 0.16, 0.06), c, no_glow)
			part(mut body, 'Tail', 'cone', v3(0, 0.6, -0.55), v3(-120, 0, 0), v3(0.1, 0.35, 0.1), light, no_glow)
			for i, p in [v3(-0.16, 0.15, 0.25), v3(0.16, 0.15, 0.25), v3(-0.16, 0.15, -0.3), v3(0.16, 0.15, -0.3)] {
				part(mut body, 'Leg${i}', 'cylinder', p, v3(0, 0, 0), v3(0.08, 0.3, 0.08), c, no_glow)
			}
			if boss {
				part(mut body, 'Crown', 'torus', v3(0, 1.05, 0.42), v3(0, 0, 0), v3(0.18, 0.3, 0.18), core.rgba(255,
					200, 60, 255), core.rgba(120, 80, 0, 255))
				part(mut body, 'SpikeL', 'cone', v3(-0.32, 0.85, 0.05), v3(0, 0, 40), v3(0.1, 0.25, 0.1),
					core.rgba(200, 190, 180, 255), no_glow)
				part(mut body, 'SpikeR', 'cone', v3(0.32, 0.85, 0.05), v3(0, 0, -40), v3(0.1, 0.25, 0.1),
					core.rgba(200, 190, 180, 255), no_glow)
			}
		}
		'boar' {
			c := core.rgba(140, 90, 60, 255)
			part(mut body, 'Torso', 'sphere', v3(0, 0.5, 0), v3(0, 0, 0), v3(0.55, 0.48, 0.75), c, no_glow)
			part(mut body, 'Mane', 'cone', v3(0, 0.88, 0), v3(-10, 0, 0), v3(0.1, 0.25, 0.5), core.rgba(70, 45,
				30, 255), no_glow)
			part(mut body, 'Head', 'sphere', v3(0, 0.52, 0.55), v3(0, 0, 0), v3(0.34, 0.32, 0.34), c, no_glow)
			part(mut body, 'Snout', 'cylinder', v3(0, 0.46, 0.8), v3(90, 0, 0), v3(0.13, 0.08, 0.11),
				core.rgba(220, 150, 140, 255), no_glow)
			eyes(mut body, 0.62, 0.72, 0.1, 0.05, black)
			part(mut body, 'TuskL', 'cone', v3(-0.12, 0.5, 0.82), v3(-60, 0, 0), v3(0.04, 0.16, 0.04),
				white_c, no_glow)
			part(mut body, 'TuskR', 'cone', v3(0.12, 0.5, 0.82), v3(-60, 0, 0), v3(0.04, 0.16, 0.04),
				white_c, no_glow)
			for i, p in [v3(-0.22, 0.12, 0.3), v3(0.22, 0.12, 0.3), v3(-0.22, 0.12, -0.3), v3(0.22, 0.12, -0.3)] {
				part(mut body, 'Leg${i}', 'cylinder', p, v3(0, 0, 0), v3(0.1, 0.24, 0.1), core.rgba(90, 60,
					40, 255), no_glow)
			}
		}
		else {
			part(mut body, 'Blob', 'sphere', v3(0, 0.5, 0), v3(0, 0, 0), v3(0.5, 0.5, 0.5), core.rgba(200,
				200, 200, 255), no_glow)
		}
	}
}

// animate_figure: the stand-in's moves — bob and lean while moving, lunge when attacking, wings flap.
pub fn animate_figure(mut body core.Node, v &EntityView, dt f32) {
	t := v.anim_t
	run := v.moving
	mut bt := render3d.transform3d(mut body)
	if v.fallen > 0 {
		return
	}
	bt.position.y = f32(math.abs(math.sin(t * 11))) * 0.12 * run + f32(math.sin(t * 2.2)) * 0.015
	bt.rotation.x = 8 * run
	if v.attack_t > 0 {
		k := f32(math.sin((0.5 - v.attack_t) / 0.5 * math.pi))
		bt.position.z = k * 0.25
		bt.rotation.x += k * 18
	} else {
		bt.position.z = 0
	}
	flap := f32(math.sin(t * if v.hover > 0 { f32(40) } else { f32(9) }))
	for name, side in {
		'WingL': f32(1)
		'WingR': -1
	} {
		if mut w := body.find(name) {
			mut wt := render3d.transform3d(mut w)
			if v.hover > 0 {
				wt.rotation.z = side * (25 + 30 * flap)
			} else {
				wt.rotation.z = side * (70 + 15 * flap * (0.3 + run))
			}
		}
	}
	// legs swing
	swing := f32(math.sin(t * 12)) * 30 * run
	for i in 0 .. 4 {
		if mut l := body.find('Leg${i}') {
			mut lt := render3d.transform3d(mut l)
			lt.rotation.x = if i % 2 == 0 { swing } else { -swing }
		}
	}
	for name, sgn in {
		'LegL': f32(1)
		'LegR': -1
	} {
		if mut l := body.find(name) {
			mut lt := render3d.transform3d(mut l)
			lt.rotation.x = sgn * swing
		}
	}
	if mut tail := body.find('Tail') {
		mut tt := render3d.transform3d(mut tail)
		tt.rotation.y = f32(math.sin(t * 4)) * 15
	}
}
