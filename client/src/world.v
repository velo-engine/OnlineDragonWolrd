module src

import math
import rand
import rand.pcg32
import velo.assets
import velo.core
import velo.render3d

// The world's look, built on the client from fixed seeds (the server only knows the flat map): the terrain's
// textures and roads, the village at the center, trees, rocks and mushrooms around the hunting zones, the sky,
// and particles in the air.

// zone centers, as in server/game/data.go (for roads and keeping props off the paths)
const zone_centers = [
	core.vec2(0, 30),
	core.vec2(-28, 8),
	core.vec2(32, 18),
	core.vec2(22, -30),
	core.vec2(62, 10),
	core.vec2(50, -58),
	core.vec2(-10, 68),
	core.vec2(-62, 52),
	core.vec2(-66, -10),
	core.vec2(-40, -62),
	core.vec2(0, -90),
]

// Spin — turns a node around y (crystals, banners).
pub struct Spin {
	core.Component
pub mut:
	speed f32 = 40
	bob   f32
	t     f32 @[hide]
	base  f32 @[hide]
}

pub fn (mut s Spin) start() {
	s.base = render3d.transform3d(mut s.node).position.y
}

pub fn (mut s Spin) update(dt f32) {
	s.t += dt
	mut t := render3d.transform3d(mut s.node)
	t.rotation.y += s.speed * dt
	if s.bob > 0 {
		t.position.y = s.base + f32(math.sin(s.t * 2)) * s.bob
	}
}

fn tex_ref(db &assets.AssetDatabase, path string) assets.AssetRef[assets.Texture] {
	id := db.id_of(path) or { return assets.AssetRef[assets.Texture]{} }
	return assets.ref[assets.Texture](id)
}

pub fn build_world(mut sc core.Scene, terrain &render3d.Terrain3D) {
	db := sc.assets
	// sky: the generated panorama when there is one, else the painted sky of the scene
	if mut skyn := sc.find('Sky') {
		if mut sky := skyn.get_component[render3d.Skybox3D]() {
			sky.texture = tex_ref(db, 'textures/sky_pano.png')
		}
	}
	mut world := sc.find('World') or { return }
	if terrain != unsafe { nil } {
		mut t := unsafe { terrain }
		t.layer0 = tex_ref(db, 'textures/tex_grass.png')
		t.layer1 = tex_ref(db, 'textures/tex_dirt.png')
		t.layer2 = tex_ref(db, 'textures/tex_rock.png')
		t.layer3 = tex_ref(db, 'textures/tex_sand.png')
		// the village square and the roads to every hunting ground
		t.paint(0, 0, 11, 1, 1)
		for z in zone_centers {
			t.paint_line(0, 0, z.x * 0.85, z.y * 0.85, 3.2, 1, 0.9)
			t.paint(z.x, z.y, 7, 1, 0.5)
		}
		// the boss arena: scorched sand
		t.paint(0, -90, 14, 3, 1)
	}
	mut props := core.Node.new('Props')
	world.add_child(mut props)
	build_village(mut props, terrain)
	scatter(mut props, db, terrain)
	// air: fireflies and pollen around the camera
	mut amb := core.Node.new('Ambient')
	amb.add_component(&render3d.Transform3D{})
	amb.add_component(&render3d.Particles3D{
		preset:        'fireflies'
		box:           core.vec3(34, 5, 40)
		emit_shape:    'box'
		rate:          14
		max_particles: 160
	})
	world.add_child(mut amb)
}

fn ground(terrain &render3d.Terrain3D, x f32, z f32) f32 {
	if terrain == unsafe { nil } {
		return 0
	}
	return terrain.height_at(x, z)
}

fn mesh_node(name string, mesh string, pos core.Vec3, rot core.Vec3, scale core.Vec3, color core.Color) &core.Node {
	mut n := core.Node.new(name)
	n.add_component(&render3d.Transform3D{
		position: pos
		rotation: rot
		scale:    scale
	})
	n.add_component(&render3d.MeshRenderer3D{
		mesh:  mesh
		color: color
	})
	return n
}

fn build_village(mut props core.Node, terrain &render3d.Terrain3D) {
	y0 := ground(terrain, 0, 0)
	// the dragon crystal: where dragons come back to life
	mut crystal := core.Node.new('Crystal')
	crystal.add_component(&render3d.Transform3D{
		position: core.vec3(0, y0, 0)
	})
	mut gem := mesh_node('Gem', 'cone', core.vec3(0, 2.6, 0), core.vec3(0, 0, 0), core.vec3(0.9,
		2.2, 0.9), core.rgba(150, 120, 255, 255))
	if mut m := gem.get_component[render3d.MeshRenderer3D]() {
		m.emissive = core.rgba(90, 50, 200, 255)
		m.rim = 1
		m.pbr = true
		m.metallic = 0.2
		m.roughness = 0.15
	}
	gem.add_component(&Spin{
		speed: 30
		bob:   0.25
	})
	crystal.add_child(mut gem)
	mut gem2 := mesh_node('GemTop', 'cone', core.vec3(0, 1.4, 0), core.vec3(180, 0, 0),
		core.vec3(0.9, 1.0, 0.9), core.rgba(150, 120, 255, 255))
	if mut m := gem2.get_component[render3d.MeshRenderer3D]() {
		m.emissive = core.rgba(90, 50, 200, 255)
		m.rim = 1
	}
	crystal.add_child(mut gem2)
	crystal.add_child(mut mesh_node('Base', 'cylinder', core.vec3(0, 0.2, 0), core.vec3(0, 0, 0),
		core.vec3(3, 0.4, 3), core.rgba(170, 160, 150, 255)))
	mut sparks := core.Node.new('Sparks')
	sparks.add_component(&render3d.Transform3D{
		position: core.vec3(0, 1.2, 0)
	})
	sparks.add_component(&render3d.Particles3D{
		preset: 'portal'
		rate:   30
		radius: 1.8
	})
	sparks.add_component(&render3d.PointLight3D{
		color:     core.rgba(170, 130, 255, 255)
		intensity: 2.2
		range:     9
		flicker:   0.15
	})
	crystal.add_child(mut sparks)
	props.add_child(mut crystal)
	// huts around the square
	for i in 0 .. 5 {
		a := f32(i) / 5 * 2 * math.pi + 0.6
		x := f32(math.sin(a)) * 9.5
		z := f32(math.cos(a)) * 9.5
		// leave the roads (north, south...) open
		mut hut := core.Node.new('Hut${i}')
		hut.add_component(&render3d.Transform3D{
			position: core.vec3(x, ground(terrain, x, z), z)
			rotation: core.vec3(0, a * 180 / math.pi + 180, 0)
		})
		hut.add_child(mut mesh_node('Wall', 'cylinder', core.vec3(0, 1.1, 0), core.vec3(0, 0, 0),
			core.vec3(2.6, 2.2, 2.6), core.rgba(225, 200, 160, 255)))
		hut.add_child(mut mesh_node('Roof', 'cone', core.vec3(0, 3.0, 0), core.vec3(0, 0, 0),
			core.vec3(3.4, 1.8, 3.4), if i % 2 == 0 {
			core.rgba(200, 80, 60, 255)
		} else {
			core.rgba(90, 120, 200, 255)
		}))
		hut.add_child(mut mesh_node('Door', 'cube', core.vec3(0, 0.7, 1.28), core.vec3(0, 0, 0),
			core.vec3(0.8, 1.4, 0.1), core.rgba(110, 70, 40, 255)))
		props.add_child(mut hut)
	}
	// torches on the square
	for i in 0 .. 4 {
		a := f32(i) / 4 * 2 * math.pi + math.pi / 4
		x := f32(math.sin(a)) * 5.5
		z := f32(math.cos(a)) * 5.5
		mut torch := core.Node.new('Torch${i}')
		torch.add_component(&render3d.Transform3D{
			position: core.vec3(x, ground(terrain, x, z), z)
		})
		torch.add_child(mut mesh_node('Pole', 'cylinder', core.vec3(0, 0.8, 0), core.vec3(0, 0, 0),
			core.vec3(0.14, 1.6, 0.14), core.rgba(100, 70, 45, 255)))
		mut fire := core.Node.new('Fire')
		fire.add_component(&render3d.Transform3D{
			position: core.vec3(0, 1.75, 0)
		})
		fire.add_component(&render3d.Particles3D{
			preset:     'fire'
			rate:       26
			size_start: 0.4
		})
		fire.add_component(&render3d.Particles3D{
			preset: 'embers'
			rate:   4
		})
		if i % 2 == 0 {
			fire.add_component(&render3d.PointLight3D{
				color:     core.rgba(255, 160, 70, 255)
				intensity: 1.6
				range:     7
				flicker:   0.5
			})
		}
		torch.add_child(mut fire)
		props.add_child(mut torch)
	}
}

// prop_model: a rigid model from assets/models/<name>.glb, or none.
fn prop_model(db &assets.AssetDatabase, name string) ?assets.AssetRef[assets.Model] {
	id := db.id_of('models/${name}.glb')?
	return assets.ref[assets.Model](id)
}

fn near_road(x f32, z f32) bool {
	if x * x + z * z < 15 * 15 {
		return true
	}
	p := core.vec2(x, z)
	for c in zone_centers {
		e := c.mul(0.85)
		// distance from the segment 0 -> e
		l2 := e.x * e.x + e.y * e.y
		k := clampf((p.x * e.x + p.y * e.y) / l2, 0, 1)
		q := e.mul(k)
		if p.distance(q) < 3.5 || p.distance(c) < 9 {
			return true
		}
	}
	return false
}

// scatter places trees, rocks and mushrooms (fixed seed: every player sees the same forest).
fn scatter(mut props core.Node, db &assets.AssetDatabase, terrain &render3d.Terrain3D) {
	mut rng := &rand.PRNG(pcg32.PCG32RNG{})
	rng.seed([u32(20261211), 0, 7, 0])
	tree := prop_model(db, 'tree')
	pine := prop_model(db, 'pine')
	rock := prop_model(db, 'rock')
	shroom := prop_model(db, 'mushroom')
	mut placed := 0
	for placed < 140 {
		x := (rng.f32() * 2 - 1) * 112
		z := (rng.f32() * 2 - 1) * 112
		if near_road(x, z) {
			continue
		}
		placed++
		y := ground(terrain, x, z)
		pick := rng.f32()
		yaw := rng.f32() * 360
		s := 0.8 + rng.f32() * 0.6
		mut n := core.Node.new('Prop')
		n.add_component(&render3d.Transform3D{
			position: core.vec3(x, y - 0.05, z)
			rotation: core.vec3(0, yaw, 0)
			scale:    core.vec3(s, s, s)
		})
		if pick < 0.55 {
			// a tree: model, or trunk + leaves
			m := if pick < 0.3 { tree } else { pine }
			if ref := m {
				n.add_component(&render3d.MeshRenderer3D{
					model: ref
				})
				render3d.transform3d(mut n).scale = core.vec3(s * 4, s * 4, s * 4)
			} else if pick < 0.3 {
				n.add_child(mut mesh_node('Trunk', 'cylinder', core.vec3(0, 1, 0), core.vec3(0, 0,
					0), core.vec3(0.45, 2, 0.45), core.rgba(120, 80, 50, 255)))
				n.add_child(mut mesh_node('Crown', 'sphere', core.vec3(0, 2.8, 0), core.vec3(0, 0,
					0), core.vec3(2.4, 2.1, 2.4), core.rgba(70, 160, 70, 255)))
				n.add_child(mut mesh_node('Crown2', 'sphere', core.vec3(0.5, 3.6, 0.2), core.vec3(0,
					0, 0), core.vec3(1.5, 1.4, 1.5), core.rgba(95, 185, 80, 255)))
			} else {
				n.add_child(mut mesh_node('Trunk', 'cylinder', core.vec3(0, 0.6, 0), core.vec3(0, 0,
					0), core.vec3(0.4, 1.2, 0.4), core.rgba(110, 75, 45, 255)))
				for k in 0 .. 3 {
					n.add_child(mut mesh_node('Layer', 'cone', core.vec3(0, 1.6 + f32(k) * 1.1,
						0), core.vec3(0, 0, 0), core.vec3(2.4 - f32(k) * 0.6, 1.8, 2.4 - f32(k) * 0.6),
						core.rgba(40, 110 + u8(k * 15), 70, 255)))
				}
			}
		} else if pick < 0.85 {
			if ref := rock {
				n.add_component(&render3d.MeshRenderer3D{
					model: ref
				})
				render3d.transform3d(mut n).scale = core.vec3(s * 1.6, s * 1.6, s * 1.6)
			} else {
				n.add_child(mut mesh_node('Rock', 'sphere', core.vec3(0, 0.3, 0), core.vec3(10, 0,
					5), core.vec3(1.4, 0.9, 1.1), core.rgba(130, 128, 125, 255)))
			}
		} else {
			if ref := shroom {
				n.add_component(&render3d.MeshRenderer3D{
					model: ref
				})
				render3d.transform3d(mut n).scale = core.vec3(s * 1.2, s * 1.2, s * 1.2)
			} else {
				n.add_child(mut mesh_node('Stem', 'cylinder', core.vec3(0, 0.4, 0), core.vec3(0, 0,
					0), core.vec3(0.3, 0.8, 0.3), core.rgba(240, 230, 210, 255)))
				mut cap := mesh_node('Cap', 'sphere', core.vec3(0, 0.85, 0), core.vec3(0, 0, 0),
					core.vec3(1.1, 0.55, 1.1), core.rgba(220, 60, 60, 255))
				if mut m := cap.get_component[render3d.MeshRenderer3D]() {
					m.emissive = core.rgba(60, 10, 10, 255)
				}
				n.add_child(mut cap)
			}
		}
		props.add_child(mut n)
	}
}
