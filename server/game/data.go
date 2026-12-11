package game

import "math"

// World layout: a square of ±WorldHalf meters around the town at the origin.
const (
	WorldHalf     = 118.0
	WorldSeed     = 20261211
	TickRate      = 20
	SnapshotEvery = 2  // ticks: 10 snapshots per second
	ViewRadius    = 45 // meters: entities farther away are not sent
	PlayerSpeed   = 6.0
	TownRadius    = 14.0 // no monsters here, respawn point
)

// Elements of the baby dragons (Choose.element).
const (
	ElemFire  = 0
	ElemFrost = 1
	ElemLeaf  = 2
)

var ElementNames = []string{"Lửa", "Băng", "Lá"}

// Skill ids (Cast.skill).
const (
	SkillClaw     = 1
	SkillFireball = 2
	SkillBarrage  = 3
	SkillBite     = 10
	SkillWeb      = 11
	SkillSlam     = 12
	SkillCharge   = 13
	SkillSting    = 14
)

// PlayerSkill: a skill the dragon casts by itself when an enemy is in range.
type PlayerSkill struct {
	ID       uint8
	Range    float64
	Cooldown float64
	Power    float64 // × attack
	Speed    float64 // projectile m/s (0 = instant)
	Count    int     // projectiles
	Splash   float64
}

var PlayerSkills = []PlayerSkill{
	{ID: SkillFireball, Range: 11, Cooldown: 3.2, Power: 2.2, Speed: 15, Count: 1, Splash: 2.6},
	{ID: SkillBarrage, Range: 8.5, Cooldown: 5.5, Power: 0.55, Speed: 24, Count: 6},
	{ID: SkillClaw, Range: 2.8, Cooldown: 0.85, Power: 1.0},
}

const GlobalCooldown = 0.3

// Monster species (Entity.species when kind = 1).
const (
	MonSheep = iota
	MonBee
	MonSpider
	MonWolf
	MonBoar
	MonWolfKing
)

type MonsterDef struct {
	Name        string
	Model       string // client/assets/models/<Model>.glb
	Level       [2]int
	HP          float64 // at level 1, ×(1 + 0.25 × (level − 1))
	Atk         float64 // at level 1, ×(1 + 0.18 × (level − 1))
	Speed       float64
	Aggro       float64 // 0 = only fights back
	Reach       float64
	AttackCD    float64
	Skill       uint8
	ProjSpeed   float64 // ranged attacks: m/s
	Exp         int
	Gold        int
	Respawn     float64 // seconds
	Boss        bool
	Leash       float64
	Radius      float64 // body size, for spacing
}

var Monsters = []MonsterDef{
	MonSheep:    {Name: "Cừu Bông", Model: "sheep", Level: [2]int{1, 3}, HP: 40, Atk: 4, Speed: 2.4, Aggro: 0, Reach: 1.6, AttackCD: 1.6, Skill: SkillBite, Exp: 8, Gold: 2, Respawn: 8, Leash: 20, Radius: 0.6},
	MonBee:      {Name: "Ong Độc", Model: "bee", Level: [2]int{2, 5}, HP: 35, Atk: 7, Speed: 4.2, Aggro: 9, Reach: 1.5, AttackCD: 1.1, Skill: SkillSting, Exp: 12, Gold: 3, Respawn: 9, Leash: 24, Radius: 0.5},
	MonSpider:   {Name: "Nhện Tím", Model: "spider", Level: [2]int{4, 8}, HP: 70, Atk: 9, Speed: 3.0, Aggro: 11, Reach: 7, AttackCD: 2.0, Skill: SkillWeb, ProjSpeed: 12, Exp: 20, Gold: 5, Respawn: 10, Leash: 26, Radius: 0.7},
	MonWolf:     {Name: "Sói Xám", Model: "wolf", Level: [2]int{6, 12}, HP: 110, Atk: 13, Speed: 4.6, Aggro: 13, Reach: 1.8, AttackCD: 1.3, Skill: SkillBite, Exp: 32, Gold: 8, Respawn: 12, Leash: 30, Radius: 0.7},
	MonBoar:     {Name: "Heo Rừng", Model: "boar", Level: [2]int{9, 15}, HP: 200, Atk: 17, Speed: 3.4, Aggro: 8, Reach: 2.0, AttackCD: 2.2, Skill: SkillCharge, Exp: 48, Gold: 12, Respawn: 14, Leash: 28, Radius: 0.9},
	MonWolfKing: {Name: "Vua Sói", Model: "boss_wolfking", Level: [2]int{20, 20}, HP: 2600, Atk: 34, Speed: 4.0, Aggro: 16, Reach: 3.0, AttackCD: 1.8, Skill: SkillBite, Exp: 900, Gold: 300, Respawn: 180, Boss: true, Leash: 32, Radius: 1.6},
}

// Spawn zones: monsters of one kind wander around a center.
type Zone struct {
	Species int
	X, Z    float64
	Radius  float64
	Count   int
}

var Zones = []Zone{
	{MonSheep, 0, 30, 12, 8},
	{MonSheep, -28, 8, 10, 6},
	{MonBee, 32, 18, 12, 8},
	{MonBee, 22, -30, 10, 6},
	{MonSpider, 62, 10, 16, 9},
	{MonSpider, 50, -58, 14, 7},
	{MonWolf, -10, 68, 16, 9},
	{MonWolf, -62, 52, 14, 8},
	{MonBoar, -66, -10, 16, 8},
	{MonBoar, -40, -62, 14, 7},
	{MonWolfKing, 0, -90, 2, 1},
}

// Player progression.
func MaxHP(level int) float64  { return 120 + 22*float64(level-1) }
func Attack(level int) float64 { return 12 + 3.2*float64(level-1) }
func ExpNext(level int) int    { return int(math.Round(40 * math.Pow(float64(level), 1.55))) }

func MonsterHP(d *MonsterDef, level int) float64 { return d.HP * (1 + 0.25*float64(level-1)) }
func MonsterAtk(d *MonsterDef, level int) float64 {
	return d.Atk * (1 + 0.18*float64(level-1))
}
