module src

import math
import velo.assets
import velo.core
import velo.render3d

// EntityView — one player or monster in the world: follows the server's positions smoothly, stands on the
// terrain, and plays the model's clips (idle, run, punch) from the server's state. Models come from
// assets/models/<name>.glb (rigged and animated by the MOSS service); while a model is missing, a figure built
// from primitives (fallback.v) stands in and is animated in code.
pub struct EntityView {
	core.Component
pub mut:
	id      int
	kind    int // 0 player, 1 monster
	species int
	level   int
	name    string
	is_me   bool
	// latest server state
	tx    f32
	tz    f32
	tyaw  f32
	hp    f32 = 1 // 0..1
	state u8
	// view
	height     f32 = 1
	hover      f32
	scale      f32 = 1
	skinned    bool
	moving     f32 // 0..1 smoothed
	speed_seen f32
	dead_time  f32
	attack_t   f32 // > 0 while showing an attack
	hurt_t     f32
	anim_t     f32
	fallen     f32 // 0..1 falling over when dead
	gone       bool // removed by the server: fade out then destroy
	gone_t     f32
	last_x     f32
	last_z     f32
	// the server's recent positions of a remote entity, oldest first, drawn interpolated (see sample_at)
	samples  [8]PosSample
	nsamples int
}

// PosSample — where the server had an entity at a server time (seconds).
struct PosSample {
	t f64
	x f32
	z f32
}

// interp_delay: remote entities are drawn this far behind the newest server time, so there are almost always two
// snapshots (10 per second) around the drawn moment and the movement is a straight line between them instead of a
// rush toward each new position. 1.5 snapshot intervals absorbs normal network jitter.
const interp_delay = 0.15

// max_extrapolate: when the snapshots stop coming (a lag spike), keep the last motion going this long, then hold.
const max_extrapolate = 0.1

// make_entity builds the node of an entity (not yet in the scene).
pub fn make_entity(db &assets.AssetDatabase, kind int, species int, is_me bool) &core.Node {
	mut n := core.Node.new(if kind == 0 { 'Player' } else { 'Monster' })
	n.add_component(&render3d.Transform3D{})
	mut v := &EntityView{
		kind:    kind
		species: species
		is_me:   is_me
	}
	mut model_name := ''
	mut fig := 'dragon'
	if kind == 0 {
		info := element_info(species)
		model_name = info.model
		v.height = dragon_height
	} else {
		info := monster_info(species)
		model_name = info.model
		v.height = info.height
		v.hover = info.hover
		fig = info.model
	}
	mut body := core.Node.new('Body')
	model_id := db.id_of('models/${model_name}.glb') or { '' }
	// MOSS models stand 2 m tall with their feet at y=0, facing +z: scale them to the creature's height
	s := if model_id != '' { v.height / moss_model_height } else { f32(1) }
	body.add_component(&render3d.Transform3D{
		scale: core.vec3(s, s, s)
	})
	if id := db.id_of('models/${model_name}.glb') {
		body.add_component(&render3d.SkinnedModel3D{
			model:    assets.ref[assets.Model](id)
			clip:     'idle'
			fade:     0.15
			rim:      0.15
			in_place: true
			shadow:   true
		})
		v.skinned = true
	} else {
		build_figure(mut body, fig, species)
	}
	n.add_child(mut body)
	// a soft white ring on the ground around the feet, as in toy-town games
	mut foot := core.Node.new('FootRing')
	r := clampf(v.height * 0.42, 0.45, 2.4)
	foot.add_component(&render3d.Transform3D{
		position: core.vec3(0, 0.04, 0)
		scale:    core.vec3(r, 1, r)
	})
	foot.add_component(&render3d.MeshRenderer3D{
		mesh:           'ring'
		color:          if is_me { core.rgba(255, 255, 255, 200) } else { core.rgba(255, 255, 255, 130) }
		blend:          'alpha'
		unlit:          true
		double_sided:   true
		cast_shadow:    false
		receive_shadow: false
	})
	n.add_child(mut foot)
	if kind == 0 {
		add_aura(mut n, species)
	} else if species < monsters.len && monsters[species].boss {
		mut aura := core.Node.new('Aura')
		aura.add_component(&render3d.Transform3D{
			position: core.vec3(0, 0.2, 0)
		})
		aura.add_component(&render3d.Particles3D{
			preset:      'magic'
			rate:        26
			emit_shape:  'ring'
			radius:      1.6
			color_start: core.rgba(255, 60, 40, 220)
			color_alt:   core.rgba(140, 30, 200, 220)
			color_end:   core.rgba(40, 0, 60, 0)
			size_start:  0.45
			speed:       1.6
		})
		aura.add_component(&render3d.PointLight3D{
			color:     core.rgba(255, 80, 60, 255)
			intensity: 1.6
			range:     7
			flicker:   0.3
		})
		n.add_child(mut aura)
	}
	n.add_component(v)
	return n
}

// add_aura: a little element glow around a dragon's feet.
fn add_aura(mut n core.Node, element int) {
	info := element_info(element)
	mut aura := core.Node.new('Aura')
	aura.add_component(&render3d.Transform3D{
		position: core.vec3(0, 0.15, 0)
	})
	mut p := &render3d.Particles3D{
		rate:        10
		lifetime:    1.1
		speed:       0.7
		spread:      30
		emit_shape:  'ring'
		radius:      0.5
		size_start:  0.16
		size_end:    0
		color_start: info.color
		color_alt:   info.color2
		color_end:   core.rgba(info.color.r, info.color.g, info.color.b, 0)
		shape:       'star'
		max_particles: 60
	}
	if element == 1 {
		p.shape = 'spark'
		p.gravity = core.vec3(0, -0.4, 0)
	}
	aura.add_component(p)
	n.add_child(mut aura)
}

fn (mut v EntityView) transform() &render3d.Transform3D {
	return render3d.transform3d(mut v.node)
}

pub fn (mut v EntityView) on_load() {
	v.fit_model()
}

// fit_model scales a loaded model to the entity's height.
fn (mut v EntityView) fit_model() {
	mut body := v.node.find('Body') or { return }
	if v.skinned {
		sk := body.get_component[render3d.SkinnedModel3D]() or { return }
		if sk.data != unsafe { nil } {
			h := sk.data.max.y - sk.data.min.y
			if h > 0.01 {
				v.scale = v.height / h
			}
			mut bt := render3d.transform3d(mut body)
			bt.scale = core.vec3(v.scale, v.scale, v.scale)
			bt.position.y = -sk.data.min.y * v.scale
		}
	} else {
		mut bt := render3d.transform3d(mut body)
		bt.scale = core.vec3(v.height, v.height, v.height)
	}
}

// snap puts the entity where the server says, without easing (first sight).
pub fn (mut v EntityView) snap(x f32, z f32, yaw f32) {
	v.tx, v.tz, v.tyaw = x, z, yaw
	mut t := v.transform()
	t.position.x = x
	t.position.z = z
	t.rotation.y = yaw
	v.last_x, v.last_z = x, z
	v.nsamples = 0
}

// add_sample stores the server's position at server time `st`. A jump of more than 8 m between two snapshots
// (respawn, teleport) starts the history over, so the entity does not slide across the map.
pub fn (mut v EntityView) add_sample(st f64, x f32, z f32) {
	v.tx, v.tz = x, z
	if v.nsamples > 0 {
		last := v.samples[v.nsamples - 1]
		if st <= last.t {
			v.samples[v.nsamples - 1] = PosSample{last.t, x, z}
			return
		}
		if (x - last.x) * (x - last.x) + (z - last.z) * (z - last.z) > 64 {
			v.nsamples = 0
		}
	}
	if v.nsamples == v.samples.len {
		for i in 1 .. v.samples.len {
			v.samples[i - 1] = v.samples[i]
		}
		v.nsamples--
	}
	v.samples[v.nsamples] = PosSample{st, x, z}
	v.nsamples++
}

// sample_at: the position at server time `rt`, interpolated between the two snapshots around it (before the
// oldest: the oldest; after the newest: the last motion carried on for at most max_extrapolate).
fn (v &EntityView) sample_at(rt f64) (f32, f32) {
	n := v.nsamples
	if n == 0 {
		return v.tx, v.tz
	}
	if n == 1 || rt <= v.samples[0].t {
		return v.samples[0].x, v.samples[0].z
	}
	for i in 1 .. n {
		b := v.samples[i]
		if rt <= b.t {
			a := v.samples[i - 1]
			k := f32((rt - a.t) / (b.t - a.t))
			return a.x + (b.x - a.x) * k, a.z + (b.z - a.z) * k
		}
	}
	a := v.samples[n - 2]
	b := v.samples[n - 1]
	span := b.t - a.t
	if span <= 0 || span > 0.5 {
		return b.x, b.z
	}
	k := f32(math.min(rt - b.t, max_extrapolate) / span)
	return b.x + (b.x - a.x) * k, b.z + (b.z - a.z) * k
}

pub fn (mut v EntityView) hit() {
	v.hurt_t = 0.25
	if v.skinned {
		mut body := v.node.find('Body') or { return }
		if mut sk := body.get_component[render3d.SkinnedModel3D]() {
			sk.hit_flash()
		}
	}
}

pub fn (mut v EntityView) attack() {
	v.attack_t = 0.5
}

pub fn (mut v EntityView) update(dt f32) {
	mut t := v.transform()
	gc := client_of(v.scene())
	// position: remote entities ease toward the server's; our own dragon is moved by GameClient (prediction)
	if !v.is_me {
		if gc != unsafe { nil } && gc.srv_synced {
			t.position.x, t.position.z = v.sample_at(gc.srv_time - interp_delay)
		} else {
			t.position.x, t.position.z = v.tx, v.tz
		}
		// turn toward the server's yaw
		mut d := v.tyaw - t.rotation.y
		for d > 180 {
			d -= 360
		}
		for d < -180 {
			d += 360
		}
		t.rotation.y += d * f32(1 - math.exp(-12 * dt))
	}
	// how fast it actually moves (drives the run clip)
	mv := f32(math.sqrt((t.position.x - v.last_x) * (t.position.x - v.last_x) +
		(t.position.z - v.last_z) * (t.position.z - v.last_z))) / math.max(dt, 0.001)
	v.last_x, v.last_z = t.position.x, t.position.z
	v.speed_seen += (mv - v.speed_seen) * f32(1 - math.exp(-8 * dt))
	target_moving := if v.speed_seen > 0.4 { f32(1) } else { f32(0) }
	v.moving += (target_moving - v.moving) * f32(1 - math.exp(-10 * dt))
	ground := if gc != unsafe { nil } { gc.ground_at(t.position.x, t.position.z) } else { f32(0) }
	v.anim_t += dt
	if v.attack_t > 0 {
		v.attack_t -= dt
	}
	if v.hurt_t > 0 {
		v.hurt_t -= dt
	}
	dead := v.state == st_dead
	if dead {
		v.dead_time += dt
		v.fallen = f32(math.min(f32(1), v.fallen + dt * 3))
	} else {
		v.dead_time = 0
		v.fallen = f32(math.max(f32(0), v.fallen - dt * 4))
	}
	mut body := v.node.find('Body') or { return }
	mut bt := render3d.transform3d(mut body)
	// falling over (no death clip): tip the body backward and sink it after a while
	bt.rotation.x = -85 * ease_out(v.fallen)
	mut sink := f32(0)
	if v.dead_time > 1.6 && v.kind == 1 {
		sink = f32(math.min(f32(1), (v.dead_time - 1.6) / 1.2)) * v.height
	}
	mut y := ground + v.hover - sink
	if v.hover > 0 && !dead {
		y += f32(math.sin(v.anim_t * 6)) * 0.08
	}
	t.position.y = y
	if v.skinned {
		if mut sk := body.get_component[render3d.SkinnedModel3D]() {
			if sk.data != unsafe { nil } && v.scale == 1 {
				v.fit_model()
			}
			if dead {
				sk.play('idle')
				sk.speed = 0.3
			} else if v.attack_t > 0 || v.state == st_attack {
				sk.play('punch')
				sk.speed = 2.6
			} else if v.moving > 0.5 {
				sk.play('run')
				sk.speed = f32(math.clamp(v.speed_seen / 3.6, 0.6, 1.8))
			} else {
				sk.play('idle')
				sk.speed = 1
			}
		}
	} else {
		animate_figure(mut body, v, dt)
	}
	// hurt: a quick squash
	if v.hurt_t > 0 && !dead {
		k := 1 + v.hurt_t * 0.4
		base := if v.skinned { v.scale } else { v.height }
		bt.scale = core.vec3(base * k, base / k, base * k)
	} else if !v.skinned {
		bt.scale = core.vec3(v.height, v.height, v.height)
	} else if v.scale != 1 {
		bt.scale = core.vec3(v.scale, v.scale, v.scale)
	}
	// removed by the server: shrink away
	if v.gone {
		v.gone_t += dt
		k := f32(math.max(f32(0), 1 - v.gone_t / 0.35))
		t.scale = core.vec3(k, k, k)
		if v.gone_t > 0.4 {
			v.node.destroy()
		}
	}
}

fn ease_out(x f32) f32 {
	return 1 - (1 - x) * (1 - x)
}

// world_pos: where the entity stands (feet).
pub fn (v &EntityView) world_pos() core.Vec3 {
	t := v.node.get_component[render3d.Transform3D]() or { return core.Vec3{} }
	return t.position
}

pub fn (v &EntityView) yaw_deg() f32 {
	t := v.node.get_component[render3d.Transform3D]() or { return 0 }
	return t.rotation.y
}

// head_pos: just over its head (name plates, floating numbers).
pub fn (v &EntityView) head_pos() core.Vec3 {
	p := v.world_pos()
	return core.vec3(p.x, p.y + v.height + 0.35, p.z)
}

// chest_pos: where hits land.
pub fn (v &EntityView) chest_pos() core.Vec3 {
	p := v.world_pos()
	return core.vec3(p.x, p.y + v.height * 0.55, p.z)
}
