package game

import (
	"log"
	"math"
	"math/rand"
	"time"

	"dragonworld/proto"
)

// Record: what is saved of a player (see store.Store).
type Record struct {
	ID        int64
	Token     string
	Name      string
	Element   int
	Evolution int
	Level     int
	Exp       int
	Gold      int
	Kills     int
	HP        float64
	X, Z      float64
}

// Saver persists player records; the world calls it from its own goroutine, so it must not block for long
// (store.Async queues the writes).
type Saver interface {
	Save(r Record)
}

// Conn: a connected client as the world sees it.
type Conn interface {
	Send(b []byte)
	Close()
}

// Body: what players and monsters share.
type Body struct {
	ID      uint16
	Kind    uint8 // 0 player, 1 monster
	Species uint8
	Level   int
	Name    string
	X, Z    float64
	Yaw     float64
	HP      float64
	MaxHP   float64
	State   uint8
	Dead    bool
	Radius  float64
	slowTil float64 // frost: slowed until this world time
}

const (
	StIdle   = 0
	StMove   = 1
	StAttack = 2
	StDead   = 3
)

func (b *Body) Dist(o *Body) float64 { return math.Hypot(o.X-b.X, o.Z-b.Z) }

func (b *Body) Face(x, z float64) {
	if dx, dz := x-b.X, z-b.Z; dx*dx+dz*dz > 1e-6 {
		b.Yaw = math.Atan2(dx, dz)
	}
}

type Player struct {
	Body
	Rec       Record
	Conn      Conn
	InX, InZ  float64
	Atk       float64
	cool      map[uint8]float64 // skill -> ready at
	gcd       float64
	lastHurt  float64
	attackTil float64
	known     map[uint16]bool
	deadAt    float64
	saveAt    float64
	statsSent bool
}

type Monster struct {
	Body
	Def       *MonsterDef
	Zone      *Zone
	HomeX     float64
	HomeZ     float64
	Target    uint16
	Atk       float64
	nextAtk   float64
	wanderX   float64
	wanderZ   float64
	wanderAt  float64
	respawnAt float64
	attackTil float64
	threat    map[uint16]float64
	summoned  bool
	minion    bool
}

type delayed struct {
	at float64
	fn func()
}

// World: the simulation. Everything runs on one goroutine (Run); other goroutines talk to it with Do.
type World struct {
	cmds     chan func(*World)
	players  map[uint16]*Player
	monsters map[uint16]*Monster
	nextID   uint16
	pending  []delayed
	now      float64
	tick     uint32
	saver    Saver
	rng      *rand.Rand
}

func NewWorld(saver Saver) *World {
	w := &World{
		cmds:     make(chan func(*World), 1024),
		players:  map[uint16]*Player{},
		monsters: map[uint16]*Monster{},
		nextID:   1,
		saver:    saver,
		rng:      rand.New(rand.NewSource(time.Now().UnixNano())),
	}
	for i := range Zones {
		z := &Zones[i]
		for k := 0; k < z.Count; k++ {
			w.spawnMonster(z, false)
		}
	}
	return w
}

// Do runs f on the world goroutine.
func (w *World) Do(f func(*World)) { w.cmds <- f }

// allocID: ids count up and wrap around, skipping ids in use, so a removed entity's id is not reused while a
// client could still have it on screen.
func (w *World) allocID() uint16 {
	for {
		id := w.nextID
		w.nextID++
		if w.nextID == 0 {
			w.nextID = 1
		}
		if id == 0 {
			continue
		}
		if _, ok := w.players[id]; ok {
			continue
		}
		if _, ok := w.monsters[id]; ok {
			continue
		}
		return id
	}
}

func (w *World) after(sec float64, fn func()) {
	w.pending = append(w.pending, delayed{w.now + sec, fn})
}

// Run ticks the world until stop is closed.
func (w *World) Run(stop <-chan struct{}) {
	dt := 1.0 / TickRate
	tk := time.NewTicker(time.Second / TickRate)
	defer tk.Stop()
	for {
		select {
		case <-stop:
			for _, p := range w.players {
				w.save(p)
			}
			return
		case f := <-w.cmds:
			f(w)
		case <-tk.C:
			// drain queued commands first, so inputs apply this tick
			for n := len(w.cmds); n > 0; n-- {
				(<-w.cmds)(w)
			}
			w.step(dt)
		}
	}
}

func (w *World) step(dt float64) {
	w.now += dt
	w.tick++
	// delayed hits
	if len(w.pending) > 0 {
		due := w.pending
		w.pending = nil
		for _, d := range due {
			if d.at <= w.now {
				d.fn()
			} else {
				w.pending = append(w.pending, d)
			}
		}
	}
	for _, p := range w.players {
		w.stepPlayer(p, dt)
	}
	for _, m := range w.monsters {
		w.stepMonster(m, dt)
	}
	if w.tick%SnapshotEvery == 0 {
		for _, p := range w.players {
			w.sendSnapshot(p)
		}
	}
}

// ---------- players ----------

// Join adds a player from its saved record (called on the world goroutine).
func (w *World) Join(c Conn, rec Record) *Player {
	p := &Player{
		Rec:   rec,
		Conn:  c,
		cool:  map[uint8]float64{},
		known: map[uint16]bool{},
	}
	p.ID = w.allocID()
	p.Kind = 0
	p.Species = uint8(rec.Element)
	p.Name = rec.Name
	p.Radius = 0.6
	if rec.Level < 1 {
		rec.Level = 1
		p.Rec.Level = 1
	}
	p.Level = rec.Level
	p.recalc()
	p.HP = rec.HP
	if p.HP <= 0 || p.HP > p.MaxHP {
		p.HP = p.MaxHP
	}
	p.X, p.Z = rec.X, rec.Z
	if math.Abs(p.X) > WorldHalf || math.Abs(p.Z) > WorldHalf {
		p.X, p.Z = 0, 0
	}
	p.saveAt = w.now + 30
	w.players[p.ID] = p

	m := proto.NewWriter(proto.SWelcome, 96)
	m.U16(proto.Version)
	m.U16(p.ID)
	m.Str(rec.Token)
	m.Str(rec.Name)
	m.U8(uint8(rec.Element))
	m.U8(uint8(rec.Evolution))
	m.Pos(p.X, p.Z)
	m.U32(WorldSeed)
	w.writeStats(m, p)
	c.Send(m.B)
	w.notice(p, 0, "Chào mừng "+rec.Name+" đến Thung Lũng Rồng!")
	log.Printf("join %q (#%d, db %d) lv%d", rec.Name, p.ID, rec.ID, rec.Level)
	return p
}

// Leave removes a player and saves it.
func (w *World) Leave(p *Player) {
	if _, ok := w.players[p.ID]; !ok {
		return
	}
	w.save(p)
	delete(w.players, p.ID)
	for _, m := range w.monsters {
		delete(m.threat, p.ID)
		if m.Target == p.ID {
			m.Target = 0
		}
	}
	log.Printf("leave %q (#%d)", p.Name, p.ID)
}

func (p *Player) recalc() {
	p.MaxHP = MaxHP(p.Level)
	p.Atk = Attack(p.Level)
}

func (w *World) save(p *Player) {
	r := p.Rec
	r.Level = p.Level
	r.HP = p.HP
	r.X, r.Z = p.X, p.Z
	if p.Dead {
		r.HP, r.X, r.Z = p.MaxHP, 0, 0
	}
	p.saveAt = w.now + 30
	if w.saver != nil {
		w.saver.Save(r)
	}
}

// Input sets the joystick direction (−127..127).
func (w *World) Input(p *Player, dx, dz int8) {
	x, z := float64(dx)/127, float64(dz)/127
	if l := math.Hypot(x, z); l > 1 {
		x, z = x/l, z/l
	} else if l < 0.08 {
		x, z = 0, 0
	}
	p.InX, p.InZ = x, z
}

func (w *World) Respawn(p *Player) {
	if !p.Dead || w.now-p.deadAt < 2 {
		return
	}
	p.Dead = false
	p.HP = p.MaxHP
	p.X = (w.rng.Float64() - 0.5) * 4
	p.Z = (w.rng.Float64() - 0.5) * 4
	p.State = StIdle
	w.sendStats(p)
}

func (w *World) stepPlayer(p *Player, dt float64) {
	if p.Dead {
		p.State = StDead
		return
	}
	speed := PlayerSpeed
	if p.slowTil > w.now {
		speed *= 0.6
	}
	moving := p.InX != 0 || p.InZ != 0
	if moving {
		p.X = clamp(p.X+p.InX*speed*dt, -WorldHalf, WorldHalf)
		p.Z = clamp(p.Z+p.InZ*speed*dt, -WorldHalf, WorldHalf)
		p.Yaw = math.Atan2(p.InX, p.InZ)
		p.State = StMove
	} else {
		p.State = StIdle
	}
	if p.attackTil > w.now {
		p.State = StAttack
	}
	// regeneration out of combat; fast in town
	if w.now-p.lastHurt > 5 && p.HP < p.MaxHP {
		rate := 0.02
		if math.Hypot(p.X, p.Z) < TownRadius {
			rate = 0.08
		}
		p.HP = math.Min(p.MaxHP, p.HP+p.MaxHP*rate*dt)
		if w.tick%10 == 0 {
			w.sendStats(p)
		}
	}
	w.autoSkills(p)
	if w.now >= p.saveAt {
		w.save(p)
	}
}

// nearestMonster: the closest living monster within r of the player.
func (w *World) nearestMonster(x, z, r float64) *Monster {
	var best *Monster
	bd := r
	for _, m := range w.monsters {
		if m.Dead {
			continue
		}
		if d := math.Hypot(m.X-x, m.Z-z) - m.Radius; d < bd {
			bd, best = d, m
		}
	}
	return best
}

// autoSkills: the dragon attacks by itself when an enemy is within a skill's range.
func (w *World) autoSkills(p *Player) {
	if w.now < p.gcd {
		return
	}
	target := w.nearestMonster(p.X, p.Z, 12)
	if target == nil {
		return
	}
	dist := p.Dist(&target.Body) - target.Radius
	for i := range PlayerSkills {
		s := &PlayerSkills[i]
		if dist > s.Range || w.now < p.cool[s.ID] {
			continue
		}
		p.cool[s.ID] = w.now + s.Cooldown
		p.gcd = w.now + GlobalCooldown
		p.attackTil = w.now + 0.45
		p.Face(target.X, target.Z)
		w.castPlayer(p, s, target)
		return
	}
}

func (w *World) castPlayer(p *Player, s *PlayerSkill, t *Monster) {
	w.broadcastCast(&p.Body, s.ID, t.ID, t.X, t.Z, uint8(s.Count))
	pid, tid := p.ID, t.ID
	tx, tz := t.X, t.Z
	switch s.ID {
	case SkillClaw:
		w.after(0.15, func() {
			p, ok := w.players[pid]
			if !ok || p.Dead {
				return
			}
			// the target and everything in a 100° cone in front
			for _, m := range w.monsters {
				if m.Dead {
					continue
				}
				d := p.Dist(&m.Body) - m.Radius
				if d > s.Range+0.3 {
					continue
				}
				if m.ID != tid {
					a := math.Atan2(m.X-p.X, m.Z-p.Z) - p.Yaw
					a = math.Mod(a+3*math.Pi, 2*math.Pi) - math.Pi
					if math.Abs(a) > 0.87 {
						continue
					}
				}
				dmg := w.roll(p.Atk * s.Power)
				w.hurtMonster(m, p, dmg)
				if p.Species == ElemLeaf {
					w.heal(p, dmg.amount*0.15)
				}
			}
		})
	case SkillFireball:
		delay := math.Hypot(tx-p.X, tz-p.Z) / s.Speed
		w.after(delay, func() {
			p, ok := w.players[pid]
			if !ok {
				return
			}
			// explodes where the target is now (homing) or where it was
			if m, ok := w.monsters[tid]; ok && !m.Dead {
				tx, tz = m.X, m.Z
			}
			power := s.Power
			if p.Species == ElemFire {
				power *= 1.25
			}
			for _, m := range w.monsters {
				if !m.Dead && math.Hypot(m.X-tx, m.Z-tz)-m.Radius <= s.Splash {
					w.hurtMonster(m, p, w.roll(p.Atk*power))
				}
			}
		})
	case SkillBarrage:
		for i := 0; i < s.Count; i++ {
			fire := 0.1 * float64(i)
			w.after(fire+math.Hypot(tx-p.X, tz-p.Z)/s.Speed, func() {
				p, ok := w.players[pid]
				if !ok {
					return
				}
				m, ok := w.monsters[tid]
				if !ok || m.Dead {
					return
				}
				w.hurtMonster(m, p, w.roll(p.Atk*s.Power))
				if p.Species == ElemFrost {
					m.slowTil = w.now + 2
				}
			})
		}
	}
}

type hit struct {
	amount float64
	crit   bool
}

func (w *World) roll(base float64) hit {
	v := base * (0.9 + 0.2*w.rng.Float64())
	if w.rng.Float64() < 0.1 {
		return hit{v * 1.6, true}
	}
	return hit{v, false}
}

func (w *World) heal(p *Player, amount float64) {
	if amount < 1 || p.Dead {
		return
	}
	p.HP = math.Min(p.MaxHP, p.HP+amount)
	w.broadcastDamage(&p.Body, p.ID, amount, 2)
	w.sendStats(p)
}

func (w *World) hurtMonster(m *Monster, p *Player, h hit) {
	if m.Dead {
		return
	}
	m.HP -= h.amount
	if m.threat == nil {
		m.threat = map[uint16]float64{}
	}
	m.threat[p.ID] += h.amount
	if m.Target == 0 {
		m.Target = p.ID
	}
	var flags uint8
	if h.crit {
		flags = 1
	}
	w.broadcastDamage(&m.Body, p.ID, h.amount, flags)
	if m.HP <= 0 {
		w.killMonster(m, p)
	} else if m.Def.Boss && !m.summoned && m.HP < m.MaxHP*0.5 {
		m.summoned = true
		w.noticeAll(1, "Vua Sói gọi bầy sói tới!")
		for k := 0; k < 3; k++ {
			mm := w.spawnMonsterAt(MonWolf, m.X+(w.rng.Float64()-0.5)*8, m.Z+(w.rng.Float64()-0.5)*8, m.Zone)
			mm.minion = true
			mm.Target = p.ID
		}
	}
}

func (w *World) killMonster(m *Monster, killer *Player) {
	m.HP = 0
	m.Dead = true
	m.State = StDead
	m.Target = 0
	w.broadcastDeath(&m.Body, killer.ID)
	// everyone who hurt it shares the reward (the killer gets a little more)
	total := 0.0
	for _, v := range m.threat {
		total += v
	}
	exp := float64(m.Def.Exp) * (1 + 0.15*float64(m.Level-1))
	gold := float64(m.Def.Gold) * (1 + 0.1*float64(m.Level-1))
	for id, v := range m.threat {
		p, ok := w.players[id]
		if !ok {
			continue
		}
		share := v / math.Max(total, 1)
		if id == killer.ID {
			share = math.Min(1, share+0.1)
		}
		// less from monsters far below the player's level
		gap := p.Level - m.Level
		k := 1.0
		if gap > 4 {
			k = math.Max(0.2, 1-0.15*float64(gap-4))
		}
		e := int(math.Ceil(exp * share * k))
		g := int(math.Ceil(gold * share))
		if id == killer.ID {
			p.Rec.Kills++
		}
		w.reward(p, m.ID, e, g)
	}
	m.threat = nil
	if m.minion {
		w.after(1.5, func() { w.removeMonster(m) })
		return
	}
	m.respawnAt = w.now + m.Def.Respawn
	if m.Def.Boss {
		w.noticeAll(1, killer.Name+" đã hạ gục "+m.Def.Name+"!")
	}
}

func (w *World) removeMonster(m *Monster) {
	delete(w.monsters, m.ID)
}

func (w *World) reward(p *Player, from uint16, exp, gold int) {
	p.Rec.Exp += exp
	p.Rec.Gold += gold
	m := proto.NewWriter(proto.SReward, 12)
	m.U16(from)
	m.U32(uint32(exp))
	m.U32(uint32(gold))
	p.Conn.Send(m.B)
	leveled := false
	for p.Rec.Exp >= ExpNext(p.Level) {
		p.Rec.Exp -= ExpNext(p.Level)
		p.Level++
		leveled = true
	}
	if leveled {
		p.Rec.Level = p.Level
		p.recalc()
		p.HP = p.MaxHP
		lm := proto.NewWriter(proto.SLevelUp, 5)
		lm.U16(p.ID)
		lm.U16(uint16(p.Level))
		w.broadcastNear(p.X, p.Z, lm.B)
		w.save(p)
	}
	w.sendStats(p)
}

// ---------- monsters ----------

func (w *World) spawnMonster(z *Zone, _ bool) *Monster {
	a := w.rng.Float64() * 2 * math.Pi
	r := math.Sqrt(w.rng.Float64()) * z.Radius
	return w.spawnMonsterAt(z.Species, z.X+math.Sin(a)*r, z.Z+math.Cos(a)*r, z)
}

func (w *World) spawnMonsterAt(species int, x, z float64, zone *Zone) *Monster {
	d := &Monsters[species]
	m := &Monster{Def: d, Zone: zone}
	m.ID = w.allocID()
	m.Kind = 1
	m.Species = uint8(species)
	m.Name = d.Name
	m.Radius = d.Radius
	m.HomeX, m.HomeZ = x, z
	m.X, m.Z = x, z
	m.Yaw = w.rng.Float64() * 2 * math.Pi
	w.resetMonster(m)
	w.monsters[m.ID] = m
	if d.Boss {
		w.noticeAll(1, d.Name+" đã xuất hiện ở phía Nam!")
	}
	return m
}

func (w *World) resetMonster(m *Monster) {
	d := m.Def
	m.Level = d.Level[0] + w.rng.Intn(d.Level[1]-d.Level[0]+1)
	m.MaxHP = MonsterHP(d, m.Level)
	m.HP = m.MaxHP
	m.Atk = MonsterAtk(d, m.Level)
	m.Dead = false
	m.State = StIdle
	m.Target = 0
	m.threat = nil
	m.summoned = false
	m.wanderAt = w.now + w.rng.Float64()*4
}

func (w *World) stepMonster(m *Monster, dt float64) {
	d := m.Def
	if m.Dead {
		if !m.minion && m.respawnAt > 0 && w.now >= m.respawnAt {
			m.respawnAt = 0
			// back at a random point of its zone, as a new monster for the clients
			w.removeMonster(m)
			nm := w.spawnMonster(m.Zone, true)
			_ = nm
		}
		return
	}
	speed := d.Speed
	if m.slowTil > w.now {
		speed *= 0.6
	}
	// pick a target: the one that hurt it most, or the nearest player in aggro range
	var target *Player
	if m.Target != 0 {
		if p, ok := w.players[m.Target]; ok && !p.Dead {
			target = p
		} else {
			m.Target = 0
		}
	}
	if target == nil && d.Aggro > 0 {
		best := d.Aggro
		for _, p := range w.players {
			if p.Dead || math.Hypot(p.X, p.Z) < TownRadius {
				continue
			}
			if dd := p.Dist(&m.Body); dd < best {
				best, target = dd, p
			}
		}
		if target != nil {
			m.Target = target.ID
		}
	}
	homeDist := math.Hypot(m.X-m.HomeX, m.Z-m.HomeZ)
	if target != nil && (homeDist > d.Leash || math.Hypot(target.X, target.Z) < TownRadius-2) {
		// too far from home, or the player ran into town: give up and go back, healed
		target = nil
		m.Target = 0
		m.threat = nil
		m.HP = m.MaxHP
		m.wanderX, m.wanderZ = m.HomeX, m.HomeZ
		m.wanderAt = w.now + 6
	}
	m.State = StIdle
	if target != nil {
		dist := m.Dist(&target.Body)
		if dist > d.Reach {
			w.moveToward(m, target.X, target.Z, speed*1.1, dt)
			m.State = StMove
		} else {
			m.Face(target.X, target.Z)
			if w.now >= m.nextAtk {
				m.nextAtk = w.now + d.AttackCD
				m.attackTil = w.now + 0.6
				w.monsterAttack(m, target)
			}
		}
		if d.Boss {
			w.bossSkills(m, target)
		}
	} else {
		if w.now >= m.wanderAt {
			a := w.rng.Float64() * 2 * math.Pi
			r := w.rng.Float64() * 8
			m.wanderX = m.HomeX + math.Sin(a)*r
			m.wanderZ = m.HomeZ + math.Cos(a)*r
			m.wanderAt = w.now + 3 + w.rng.Float64()*5
		}
		if math.Hypot(m.wanderX-m.X, m.wanderZ-m.Z) > 0.4 && m.wanderX != 0 {
			w.moveToward(m, m.wanderX, m.wanderZ, speed*0.45, dt)
			m.State = StMove
		}
	}
	if m.attackTil > w.now {
		m.State = StAttack
	}
}

func (w *World) moveToward(m *Monster, x, z, speed, dt float64) {
	dx, dz := x-m.X, z-m.Z
	l := math.Hypot(dx, dz)
	if l < 1e-4 {
		return
	}
	step := math.Min(l, speed*dt)
	nx, nz := m.X+dx/l*step, m.Z+dz/l*step
	// keep monsters out of the town and inside the world
	if math.Hypot(nx, nz) < TownRadius {
		return
	}
	m.X = clamp(nx, -WorldHalf, WorldHalf)
	m.Z = clamp(nz, -WorldHalf, WorldHalf)
	m.Yaw = math.Atan2(dx, dz)
}

func (w *World) monsterAttack(m *Monster, p *Player) {
	d := m.Def
	w.broadcastCast(&m.Body, d.Skill, p.ID, p.X, p.Z, 1)
	mid, pid := m.ID, p.ID
	delay := 0.35
	if d.ProjSpeed > 0 {
		delay = m.Dist(&p.Body) / d.ProjSpeed
	}
	w.after(delay, func() {
		m, ok := w.monsters[mid]
		p, ok2 := w.players[pid]
		if !ok || !ok2 || m.Dead || p.Dead {
			return
		}
		// melee misses if the player got away
		if d.ProjSpeed == 0 && m.Dist(&p.Body) > d.Reach+1.2 {
			return
		}
		w.hurtPlayer(p, m, w.roll(m.Atk))
		if d.Skill == SkillWeb {
			p.slowTil = w.now + 1.5
		}
	})
}

func (w *World) bossSkills(m *Monster, p *Player) {
	if w.now < m.wanderAt || m.Dist(&p.Body) > 9 {
		return
	}
	// ground slam: a warning circle, then damage in it
	m.wanderAt = w.now + 7
	tx, tz := p.X, p.Z
	w.broadcastCast(&m.Body, SkillSlam, p.ID, tx, tz, 1)
	m.attackTil = w.now + 1.0
	mid := m.ID
	w.after(1.0, func() {
		m, ok := w.monsters[mid]
		if !ok || m.Dead {
			return
		}
		for _, q := range w.players {
			if !q.Dead && math.Hypot(q.X-tx, q.Z-tz) < 4.5 {
				w.hurtPlayer(q, m, w.roll(m.Atk*1.8))
			}
		}
	})
}

func (w *World) hurtPlayer(p *Player, m *Monster, h hit) {
	p.HP -= h.amount
	p.lastHurt = w.now
	var flags uint8
	if h.crit {
		flags = 1
	}
	w.broadcastDamage(&p.Body, m.ID, h.amount, flags)
	if p.HP <= 0 {
		p.HP = 0
		p.Dead = true
		p.deadAt = w.now
		p.State = StDead
		p.InX, p.InZ = 0, 0
		w.broadcastDeath(&p.Body, m.ID)
		for _, mm := range w.monsters {
			if mm.Target == p.ID {
				mm.Target = 0
			}
			delete(mm.threat, p.ID)
		}
		w.notice(p, 2, "Rồng của bạn đã gục ngã! Bấm Hồi sinh để về làng.")
	}
	w.sendStats(p)
}

// ---------- messages ----------

func (w *World) writeStats(m *proto.Writer, p *Player) {
	m.U16(uint16(p.Level))
	m.U32(uint32(p.Rec.Exp))
	m.U32(uint32(ExpNext(p.Level)))
	m.U32(uint32(p.Rec.Gold))
	m.I32(int32(math.Ceil(p.HP)))
	m.I32(int32(p.MaxHP))
	m.U16(uint16(p.Atk))
	m.U32(uint32(p.Rec.Kills))
}

func (w *World) sendStats(p *Player) {
	m := proto.NewWriter(proto.SStats, 32)
	w.writeStats(m, p)
	p.Conn.Send(m.B)
}

func (w *World) notice(p *Player, kind uint8, text string) {
	m := proto.NewWriter(proto.SNotice, 2+len(text))
	m.U8(kind)
	m.Str(text)
	p.Conn.Send(m.B)
}

func (w *World) noticeAll(kind uint8, text string) {
	for _, p := range w.players {
		w.notice(p, kind, text)
	}
}

func (w *World) broadcastNear(x, z float64, b []byte) {
	for _, p := range w.players {
		if math.Hypot(p.X-x, p.Z-z) <= ViewRadius+5 {
			p.Conn.Send(b)
		}
	}
}

func (w *World) broadcastCast(b *Body, skill uint8, target uint16, tx, tz float64, count uint8) {
	m := proto.NewWriter(proto.SCast, 12)
	m.U16(b.ID)
	m.U8(skill)
	m.U16(target)
	m.Pos(tx, tz)
	m.U8(count)
	w.broadcastNear(b.X, b.Z, m.B)
}

func (w *World) broadcastDamage(b *Body, source uint16, amount float64, flags uint8) {
	m := proto.NewWriter(proto.SDamage, 10)
	m.U16(b.ID)
	m.U16(source)
	m.U32(uint32(math.Max(1, math.Round(amount))))
	m.U8(flags)
	w.broadcastNear(b.X, b.Z, m.B)
}

func (w *World) broadcastDeath(b *Body, killer uint16) {
	m := proto.NewWriter(proto.SDeath, 5)
	m.U16(b.ID)
	m.U16(killer)
	w.broadcastNear(b.X, b.Z, m.B)
}

func (w *World) writeEntity(m *proto.Writer, b *Body, intro bool) {
	m.U16(b.ID)
	var flags uint8
	if intro {
		flags |= 1
	}
	m.U8(flags)
	m.Pos(b.X, b.Z)
	m.Yaw(b.Yaw)
	hp := 0.0
	if b.MaxHP > 0 {
		hp = b.HP / b.MaxHP
	}
	m.U8(uint8(math.Round(clamp(hp, 0, 1) * 255)))
	m.U8(b.State)
	if intro {
		m.U8(b.Kind)
		m.U8(b.Species)
		m.U16(uint16(b.Level))
		m.Str(b.Name)
	}
}

func (w *World) sendSnapshot(p *Player) {
	m := proto.NewWriter(proto.SSnapshot, 512)
	m.U32(w.tick)
	countAt := len(m.B)
	m.U16(0)
	n := 0
	seen := make(map[uint16]bool, len(p.known)+8)
	add := func(b *Body) {
		intro := !p.known[b.ID]
		w.writeEntity(m, b, intro)
		seen[b.ID] = true
		n++
	}
	for _, q := range w.players {
		if q == p || math.Hypot(q.X-p.X, q.Z-p.Z) <= ViewRadius {
			add(&q.Body)
		}
	}
	for _, mo := range w.monsters {
		if math.Hypot(mo.X-p.X, mo.Z-p.Z) <= ViewRadius {
			add(&mo.Body)
		}
	}
	m.B[countAt] = byte(n)
	m.B[countAt+1] = byte(n >> 8)
	gone := 0
	goneAt := len(m.B)
	m.U16(0)
	for id := range p.known {
		if !seen[id] {
			m.U16(id)
			gone++
		}
	}
	m.B[goneAt] = byte(gone)
	m.B[goneAt+1] = byte(gone >> 8)
	p.known = seen
	p.Conn.Send(m.B)
}

// Pong answers a ping.
func (w *World) Pong(p *Player, t uint32) {
	m := proto.NewWriter(proto.SPong, 5)
	m.U32(t)
	p.Conn.Send(m.B)
}

func clamp(v, lo, hi float64) float64 { return math.Max(lo, math.Min(hi, v)) }
