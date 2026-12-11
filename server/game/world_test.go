package game

import (
	"testing"

	"dragonworld/proto"
)

type fakeConn struct{ got [][]byte }

func (f *fakeConn) Send(b []byte) { f.got = append(f.got, append([]byte(nil), b...)) }
func (f *fakeConn) Close()        {}

func (f *fakeConn) count(op byte) int {
	n := 0
	for _, b := range f.got {
		if b[0] == op {
			n++
		}
	}
	return n
}

// A dragon placed next to the sheep pasture attacks by itself and earns experience and gold.
func TestAutoSkillsKillSheep(t *testing.T) {
	w := NewWorld(nil)
	c := &fakeConn{}
	p := w.Join(c, Record{ID: 1, Name: "Test", Element: ElemFire, Level: 3, X: 0, Z: 30})
	for i := 0; i < TickRate*40; i++ {
		// walk toward the nearest sheep and stand there
		if m := w.nearestMonster(p.X, p.Z, 60); m != nil && p.Dist(&m.Body) > 2 {
			dx, dz := m.X-p.X, m.Z-p.Z
			w.Input(p, int8(clamp(dx*20, -127, 127)), int8(clamp(dz*20, -127, 127)))
		} else {
			w.Input(p, 0, 0)
		}
		w.step(1.0 / TickRate)
	}
	if c.count(proto.SCast) == 0 || c.count(proto.SDamage) == 0 {
		t.Fatalf("no attacks: casts %d damage %d", c.count(proto.SCast), c.count(proto.SDamage))
	}
	if c.count(proto.SReward) == 0 || p.Rec.Gold == 0 {
		t.Fatalf("no kill reward (kills %d)", p.Rec.Kills)
	}
	if c.count(proto.SSnapshot) < 100 {
		t.Fatalf("snapshots: %d", c.count(proto.SSnapshot))
	}
	t.Logf("kills %d level %d exp %d gold %d, %d packets", p.Rec.Kills, p.Level, p.Rec.Exp, p.Rec.Gold, len(c.got))
}

func TestLevelUp(t *testing.T) {
	w := NewWorld(nil)
	c := &fakeConn{}
	p := w.Join(c, Record{ID: 1, Name: "Test", Level: 1})
	w.reward(p, 0, ExpNext(1)+ExpNext(2), 0)
	if p.Level != 3 || p.HP != p.MaxHP || p.MaxHP != MaxHP(3) {
		t.Fatalf("level %d hp %v/%v", p.Level, p.HP, p.MaxHP)
	}
}
