module src

import math
import rand
import velo.core
import velo.render3d

// Fx — every visual effect of the world: one shared particle emitter per kind of burst (sparks, explosions,
// smoke, magic...) fired with emit_at, flying projectiles (fireballs, magic bullets, web), claw swipes drawn with
// trails, ground rings (shockwaves, the boss's warning circle) and light flashes.
pub struct Fx {
	core.Component
pub mut:
	emitters map[string]&render3d.Particles3D @[hide]
	shots    []Shot                           @[hide]
	swipes   []Swipe                          @[hide]
	rings    []Ring                           @[hide]
	flashes  []Flash                          @[hide]
}

struct Shot {
mut:
	node     &core.Node
	from     core.Vec3
	to       core.Vec3
	target   int // entity id to home on (0 = fixed point)
	speed    f32
	kind     u8 // skill
	color    core.Color
	trail_k  string // emitter of the trail puffs
	acc      f32
	arc      f32 // height of the arc (web, slime)
	t        f32
	dist     f32
	done     bool
}

struct Swipe {
mut:
	node   &core.Node
	caster int
	t      f32
	offset f32 // up/down offset of this claw line
	side   f32
}

struct Ring {
mut:
	node    &core.Node
	t       f32
	life    f32
	from    f32
	to      f32
	color   core.Color
	follow  int
}

struct Flash {
mut:
	node  &core.Node
	t     f32
	life  f32
	power f32
}

fn (mut f Fx) emitter(name string, p render3d.Particles3D) {
	mut n := core.Node.new(name)
	n.add_component(&render3d.Transform3D{})
	mut pc := &render3d.Particles3D{
		...p
		emitting: false
	}
	n.add_component(pc)
	f.node.add_child(mut n)
	f.emitters[name] = pc
}

pub fn (mut f Fx) start() {
	f.emitter('spark', render3d.Particles3D{
		lifetime:      0.45
		speed:         7
		speed_spread:  0.5
		spread:        70
		gravity:       core.vec3(0, -9, 0)
		drag:          2
		size_start:    0.22
		size_end:      0.02
		shape:         'spark'
		color_start:   core.rgba(255, 240, 180, 255)
		color_alt:     core.rgba(255, 170, 60, 255)
		color_end:     core.rgba(255, 80, 20, 0)
		max_particles: 600
	})
	f.emitter('explosion', render3d.Particles3D{
		preset:        'explosion'
		max_particles: 800
	})
	f.emitter('smoke', render3d.Particles3D{
		preset:        'smoke'
		max_particles: 500
		lifetime:      1.4
		size_start:    0.6
		size_end:      1.8
		speed:         1.2
		spread:        80
	})
	f.emitter('magic', render3d.Particles3D{
		preset:        'magic'
		max_particles: 800
	})
	f.emitter('dust', render3d.Particles3D{
		preset:        'dust'
		max_particles: 600
		speed:         3
		spread:        85
		emit_shape:    'ring'
		radius:        0.6
	})
	f.emitter('trail_fire', render3d.Particles3D{
		lifetime:      0.5
		speed:         0.6
		spread:        180
		size_start:    0.55
		size_end:      0.05
		color_start:   core.rgba(255, 220, 120, 255)
		color_alt:     core.rgba(255, 120, 30, 255)
		color_end:     core.rgba(200, 30, 10, 0)
		gravity:       core.vec3(0, 1.5, 0)
		max_particles: 1200
	})
	f.emitter('trail_smoke', render3d.Particles3D{
		lifetime:      0.8
		speed:         0.3
		spread:        180
		size_start:    0.35
		size_end:      0.8
		shape:         'smoke'
		additive:      false
		color_start:   core.rgba(240, 240, 240, 150)
		color_alt:     core.rgba(200, 200, 210, 150)
		color_end:     core.rgba(180, 180, 190, 0)
		max_particles: 600
	})
	f.emitter('star', render3d.Particles3D{
		lifetime:      0.9
		speed:         3
		spread:        180
		drag:          2.5
		size_start:    0.35
		size_end:      0
		shape:         'star'
		spin:          240
		color_start:   core.rgba(255, 240, 150, 255)
		color_alt:     core.rgba(255, 200, 80, 255)
		color_end:     core.rgba(255, 150, 40, 0)
		max_particles: 600
	})
	f.emitter('rise', render3d.Particles3D{
		lifetime:      1.4
		speed:         4
		spread:        12
		size_start:    0.3
		size_end:      0
		shape:         'star'
		emit_shape:    'disc'
		radius:        0.9
		color_start:   core.rgba(255, 245, 160, 255)
		color_alt:     core.rgba(255, 200, 60, 255)
		color_end:     core.rgba(255, 160, 40, 0)
		max_particles: 500
	})
	f.emitter('heal', render3d.Particles3D{
		preset:        'heal'
		max_particles: 300
	})
	f.emitter('shard', render3d.Particles3D{
		lifetime:      0.6
		speed:         5
		spread:        180
		gravity:       core.vec3(0, -6, 0)
		size_start:    0.25
		size_end:      0.02
		shape:         'square'
		spin:          500
		color_start:   core.rgba(220, 250, 255, 255)
		color_alt:     core.rgba(120, 200, 255, 255)
		color_end:     core.rgba(80, 160, 255, 0)
		max_particles: 400
	})
	f.emitter('leaf', render3d.Particles3D{
		lifetime:      0.9
		speed:         3.5
		spread:        180
		gravity:       core.vec3(0, -3, 0)
		drag:          1.5
		size_start:    0.25
		size_end:      0.05
		shape:         'square'
		spin:          360
		color_start:   core.rgba(150, 255, 110, 255)
		color_alt:     core.rgba(60, 200, 80, 255)
		color_end:     core.rgba(40, 140, 40, 0)
		max_particles: 400
	})
	f.emitter('soul', render3d.Particles3D{
		lifetime:      1.6
		speed:         1.6
		spread:        25
		size_start:    0.4
		size_end:      0.1
		emit_shape:    'sphere'
		radius:        0.4
		color_start:   core.rgba(200, 230, 255, 200)
		color_alt:     core.rgba(160, 140, 255, 200)
		color_end:     core.rgba(120, 100, 255, 0)
		max_particles: 300
	})
}

fn (mut f Fx) burst(name string, pos core.Vec3, n int, dir ...core.Vec3) {
	if mut e := f.emitters[name] {
		if dir.len > 0 {
			e.emit_at(pos, n, dir[0])
		} else {
			e.emit_at(pos, n)
		}
	}
}

// burst_colored: a burst tinted for an element (sparks of a fireball are orange, of frost blue...).
fn (mut f Fx) burst_colored(name string, pos core.Vec3, n int, c1 core.Color, c2 core.Color) {
	if mut e := f.emitters[name] {
		s1, s2, s3 := e.color_start, e.color_alt, e.color_end
		e.color_start, e.color_alt = c1, c2
		e.color_end = core.rgba(c2.r, c2.g, c2.b, 0)
		e.emit_at(pos, n)
		e.color_start, e.color_alt, e.color_end = s1, s2, s3
	}
}

// ---------- projectiles ----------

// shoot launches a projectile from `from` toward entity `target` (or the point `to`).
pub fn (mut f Fx) shoot(kind u8, from core.Vec3, to core.Vec3, target int, element int) {
	info := element_info(element)
	mut n := core.Node.new('Shot')
	n.add_component(&render3d.Transform3D{
		position: from
	})
	mut s := Shot{
		node:   n
		from:   from
		to:     to
		target: target
		kind:   kind
	}
	match kind {
		sk_fireball {
			s.speed = 15
			s.trail_k = 'trail_fire'
			s.color = info.color
			n.add_component(&render3d.MeshRenderer3D{
				mesh:     'sphere'
				color:    info.color
				emissive: info.color
				unlit:    true
				blend:    'additive'
			})
			n.add_component(&render3d.PointLight3D{
				color:     info.color
				intensity: 2.2
				range:     6
				flicker:   0.4
			})
			n.add_component(&render3d.Trail3D{
				width:     0.5
				duration:  0.3
				color:     core.rgba(info.color.r, info.color.g, info.color.b, 200)
				color_end: core.rgba(info.color2.r, info.color2.g, info.color2.b, 0)
			})
			render3d.transform3d(mut n).scale = core.vec3(0.45, 0.45, 0.45)
		}
		sk_barrage {
			s.speed = 24
			s.color = info.color
			n.add_component(&render3d.MeshRenderer3D{
				mesh:     'sphere'
				color:    info.color
				emissive: info.color2
				unlit:    true
				blend:    'additive'
			})
			n.add_component(&render3d.Trail3D{
				width:     0.18
				duration:  0.18
				color:     core.rgba(255, 255, 255, 230)
				color_end: core.rgba(info.color.r, info.color.g, info.color.b, 0)
			})
			render3d.transform3d(mut n).scale = core.vec3(0.2, 0.2, 0.2)
		}
		sk_web {
			s.speed = 12
			s.arc = 1.2
			s.trail_k = 'trail_smoke'
			s.color = core.rgba(240, 240, 255, 255)
			n.add_component(&render3d.MeshRenderer3D{
				mesh:  'sphere'
				color: core.rgba(240, 240, 250, 255)
				rim:   0.6
			})
			render3d.transform3d(mut n).scale = core.vec3(0.3, 0.3, 0.3)
		}
		else {
			return
		}
	}
	f.node.add_child(mut n)
	s.dist = from.distance(to)
	f.shots << s
}

fn (mut f Fx) update_shots(dt f32, gc &GameClient) {
	for mut s in f.shots {
		if s.done {
			continue
		}
		// home on the target while it lives
		if s.target != 0 && gc != unsafe { nil } {
			if ev := gc.entity(s.target) {
				s.to = ev.chest_pos()
			}
		}
		mut t := render3d.transform3d(mut s.node)
		p := t.position
		d := s.to - p
		l := d.length()
		step := s.speed * dt
		s.t += dt
		if l <= step || s.t > 3 {
			t.position = s.to
			s.done = true
			f.impact(s.kind, s.to, s.color)
			continue
		}
		mut np := p + d.mul(step / l)
		if s.arc > 0 && s.dist > 0.1 {
			// a lob: lift by a sine of the progress
			prog := f32(math.min(f32(1), s.t * s.speed / s.dist))
			base_y := s.from.y + (s.to.y - s.from.y) * prog
			np.y = base_y + f32(math.sin(prog * math.pi)) * s.arc
		}
		t.position = np
		if s.kind == sk_fireball {
			t.rotation.y += 720 * dt
		}
		if s.trail_k != '' {
			s.acc += dt * 60
			for s.acc >= 1 {
				s.acc -= 1
				f.burst(s.trail_k, np, 1)
			}
		}
	}
	// remove finished shots (their trails fade a moment first)
	mut keep := []Shot{cap: f.shots.len}
	for mut s in f.shots {
		if s.done {
			s.node.destroy()
		} else {
			keep << s
		}
	}
	f.shots = keep
}

// impact: what a projectile does when it lands.
fn (mut f Fx) impact(kind u8, at core.Vec3, color core.Color) {
	match kind {
		sk_fireball {
			f.burst('explosion', at, 40)
			f.burst('trail_fire', at, 30)
			f.burst('smoke', at, 8)
			f.burst('spark', at, 24)
			f.ring(at, 0.3, 3.0, 0.45, color, 0)
			f.flash(at, color, 3, 0.35)
			mut gc := client_of(f.scene())
			if gc != unsafe { nil } {
				gc.shake(0.25)
			}
		}
		sk_barrage {
			f.burst_colored('spark', at, 7, core.rgba(255, 255, 255, 255), color)
			if color.b > 200 {
				f.burst('shard', at, 4)
			} else if color.g > 200 && color.r < 200 {
				f.burst('leaf', at, 3)
			}
		}
		sk_web {
			f.burst('trail_smoke', at, 14)
			f.burst_colored('spark', at, 6, core.rgba(255, 255, 255, 255), core.rgba(200, 200, 220,
				255))
		}
		else {}
	}
}

// ---------- claw swipes ----------

// claw: three glowing claw lines sweeping in front of the caster.
pub fn (mut f Fx) claw(caster int, element int) {
	info := element_info(element)
	for i in 0 .. 3 {
		mut n := core.Node.new('Claw')
		n.add_component(&render3d.Transform3D{})
		n.add_component(&render3d.Trail3D{
			width:        0.16
			duration:     0.22
			color:        core.rgba(255, 255, 255, 240)
			color_end:    core.rgba(info.color.r, info.color.g, info.color.b, 0)
			min_distance: 0.02
		})
		f.node.add_child(mut n)
		f.swipes << Swipe{
			node:   n
			caster: caster
			offset: (f32(i) - 1) * 0.16
			side:   if rand.intn(2) or { 0 } == 0 { f32(1) } else { f32(-1) }
		}
	}
}

fn (mut f Fx) update_swipes(dt f32, gc &GameClient) {
	mut keep := []Swipe{cap: f.swipes.len}
	for mut s in f.swipes {
		s.t += dt
		if s.t > 0.45 {
			s.node.destroy()
			continue
		}
		if gc != unsafe { nil } && s.t < 0.16 {
			if ev := gc.entity(s.caster) {
				p := ev.world_pos()
				yaw := ev.yaw_deg() * math.pi / 180
				fwd := core.vec3(f32(math.sin(yaw)), 0, f32(math.cos(yaw)))
				right := core.vec3(fwd.z, 0, -fwd.x)
				k := s.t / 0.14
				// an arc from upper-left to lower-right, in front of the caster
				a := (k - 0.5) * 2.2 * s.side
				r := ev.height * 0.9
				c := core.vec3(p.x, p.y + ev.height * 0.6 + s.offset, p.z) + fwd.mul(0.7)
				pos := c + right.mul(f32(math.sin(a)) * r) + fwd.mul(f32(math.cos(a)) * r * 0.5) +
					core.vec3(0, -a * 0.25, 0)
				render3d.transform3d(mut s.node).position = pos
			}
		}
		if s.t >= 0.16 {
			if mut tr := s.node.get_component[render3d.Trail3D]() {
				tr.emitting = false
			}
		}
		keep << s
	}
	f.swipes = keep
}

// ---------- rings and flashes ----------

// ring: a flat glowing ring on the ground growing from `from` to `to` meters over `life` seconds.
pub fn (mut f Fx) ring(at core.Vec3, from f32, to f32, life f32, color core.Color, follow int) {
	mut n := core.Node.new('Ring')
	n.add_component(&render3d.Transform3D{
		position: core.vec3(at.x, at.y + 0.08, at.z)
		scale:    core.vec3(from, 1, from)
	})
	n.add_component(&render3d.MeshRenderer3D{
		mesh:         'ring'
		color:        color
		emissive:     color
		blend:        'additive'
		unlit:        true
		double_sided: true
		cast_shadow:  false
	})
	f.node.add_child(mut n)
	f.rings << Ring{
		node:   n
		life:   life
		from:   from
		to:     to
		color:  color
		follow: follow
	}
}

// warning: the boss's slam area, a red disc that fills up until the hit lands.
pub fn (mut f Fx) warning(at core.Vec3, radius f32, life f32) {
	mut n := core.Node.new('Warn')
	n.add_component(&render3d.Transform3D{
		position: core.vec3(at.x, at.y + 0.06, at.z)
		scale:    core.vec3(radius, 1, radius)
	})
	n.add_component(&render3d.MeshRenderer3D{
		mesh:         'disc'
		color:        core.rgba(255, 40, 30, 90)
		blend:        'alpha'
		unlit:        true
		double_sided: true
		cast_shadow:  false
	})
	f.node.add_child(mut n)
	f.rings << Ring{
		node:  n
		life:  life
		from:  radius
		to:    radius
		color: core.rgba(255, 40, 30, 90)
	}
	f.ring(at, 0.2, radius, life, core.rgba(255, 70, 40, 255), 0)
}

pub fn (mut f Fx) flash(at core.Vec3, color core.Color, power f32, life f32) {
	mut n := core.Node.new('Flash')
	n.add_component(&render3d.Transform3D{
		position: core.vec3(at.x, at.y + 1, at.z)
	})
	n.add_component(&render3d.PointLight3D{
		color:     color
		intensity: power
		range:     8
	})
	f.node.add_child(mut n)
	f.flashes << Flash{
		node:  n
		life:  life
		power: power
	}
}

fn (mut f Fx) update_rings(dt f32, gc &GameClient) {
	mut keep := []Ring{cap: f.rings.len}
	for mut r in f.rings {
		r.t += dt
		if r.t >= r.life {
			r.node.destroy()
			continue
		}
		k := r.t / r.life
		mut t := render3d.transform3d(mut r.node)
		s := r.from + (r.to - r.from) * ease_out(k)
		t.scale = core.vec3(s, 1, s)
		if r.follow != 0 && gc != unsafe { nil } {
			if ev := gc.entity(r.follow) {
				p := ev.world_pos()
				t.position = core.vec3(p.x, p.y + 0.08, p.z)
			}
		}
		if mut m := r.node.get_component[render3d.MeshRenderer3D]() {
			a := f32(r.color.a) * (1 - k * k)
			m.color = core.rgba(r.color.r, r.color.g, r.color.b, u8(a))
			if m.blend == 'additive' {
				m.color = core.rgba(u8(f32(r.color.r) * (1 - k)), u8(f32(r.color.g) * (1 - k)),
					u8(f32(r.color.b) * (1 - k)), 255)
				m.emissive = m.color
			}
		}
		keep << r
	}
	f.rings = keep
	mut kf := []Flash{cap: f.flashes.len}
	for mut fl in f.flashes {
		fl.t += dt
		if fl.t >= fl.life {
			fl.node.destroy()
			continue
		}
		if mut l := fl.node.get_component[render3d.PointLight3D]() {
			l.intensity = fl.power * (1 - fl.t / fl.life)
		}
		kf << fl
	}
	f.flashes = kf
}

pub fn (mut f Fx) update(dt f32) {
	gc := client_of(f.scene())
	f.update_shots(dt, gc)
	f.update_swipes(dt, gc)
	f.update_rings(dt, gc)
}

// ---------- effects for game events ----------

pub fn (mut f Fx) hit_spark(at core.Vec3, crit bool) {
	f.burst('spark', at, if crit { 22 } else { 9 })
	if crit {
		f.burst('star', at, 8)
		f.ring(at, 0.2, 1.4, 0.3, core.rgba(255, 230, 120, 255), 0)
	}
}

pub fn (mut f Fx) level_up(at core.Vec3, follow int) {
	f.burst('rise', at, 70)
	f.burst('star', core.vec3(at.x, at.y + 1, at.z), 40)
	f.ring(at, 0.3, 4.5, 0.9, core.rgba(255, 220, 90, 255), follow)
	f.ring(at, 0.2, 2.5, 0.6, core.rgba(255, 255, 200, 255), follow)
	f.flash(at, core.rgba(255, 220, 120, 255), 4, 1.0)
}

pub fn (mut f Fx) death(at core.Vec3, big bool) {
	f.burst('smoke', at, if big { 30 } else { 10 })
	f.burst('soul', core.vec3(at.x, at.y + 0.5, at.z), if big { 40 } else { 10 })
	if big {
		f.burst('explosion', at, 60)
		f.ring(at, 0.5, 8, 1.2, core.rgba(255, 120, 60, 255), 0)
		f.flash(at, core.rgba(255, 140, 80, 255), 5, 1.2)
	}
}

pub fn (mut f Fx) slam(at core.Vec3) {
	f.burst('dust', at, 60)
	f.burst('explosion', at, 30)
	f.burst('spark', at, 30)
	f.ring(at, 0.5, 5.5, 0.6, core.rgba(255, 150, 80, 255), 0)
	f.flash(at, core.rgba(255, 120, 60, 255), 4, 0.5)
}

pub fn (mut f Fx) respawn(at core.Vec3, follow int) {
	f.burst('magic', at, 50)
	f.burst('rise', at, 30)
	f.ring(at, 2.5, 0.3, 0.7, core.rgba(160, 120, 255, 255), follow)
}
