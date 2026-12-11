package proto

import "testing"

func TestRoundTrip(t *testing.T) {
	w := NewWriter(SCast, 16)
	w.U16(513)
	w.I8(-5)
	w.Str("Rồng Lửa")
	w.Pos(-12.345, 117.9)
	w.I32(-7)
	w.Yaw(3.14159265)
	r := NewReader(w.B[1:])
	if w.B[0] != SCast || r.U16() != 513 || r.I8() != -5 || r.Str() != "Rồng Lửa" {
		t.Fatal("bad header fields")
	}
	x, z := r.Pos()
	if x != -12.35 && x != -12.34 || z != 117.9 {
		t.Fatalf("pos %v %v", x, z)
	}
	if r.I32() != -7 || r.U8() != 128 || r.Err != nil {
		t.Fatal("bad tail")
	}
	r.U8()
	if r.Err == nil {
		t.Fatal("reading past the end must fail")
	}
}
