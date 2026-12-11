// Package proto: the binary wire format shared with the V client (docs/PROTOCOL.md, client/src/proto.v).
// Every packet is one websocket binary frame: an opcode byte, then little-endian fields.
package proto

import (
	"encoding/binary"
	"errors"
	"math"
)

const Version = 1

// client -> server
const (
	CHello   = 1
	CChoose  = 2
	CInput   = 3
	CRespawn = 4
	CPing    = 5
)

// server -> client
const (
	SWelcome    = 1
	SSnapshot   = 2
	SCast       = 3
	SDamage     = 4
	SDeath      = 5
	SStats      = 6
	SLevelUp    = 7
	SPong       = 8
	SNotice     = 9
	SNeedDragon = 10
	SReward     = 11
)

// Writer appends little-endian fields to a byte slice.
type Writer struct{ B []byte }

func NewWriter(op byte, capacity int) *Writer {
	w := &Writer{B: make([]byte, 0, capacity)}
	w.B = append(w.B, op)
	return w
}

func (w *Writer) U8(v uint8)   { w.B = append(w.B, v) }
func (w *Writer) I8(v int8)    { w.B = append(w.B, byte(v)) }
func (w *Writer) U16(v uint16) { w.B = binary.LittleEndian.AppendUint16(w.B, v) }
func (w *Writer) I16(v int16)  { w.U16(uint16(v)) }
func (w *Writer) U32(v uint32) { w.B = binary.LittleEndian.AppendUint32(w.B, v) }
func (w *Writer) I32(v int32)  { w.U32(uint32(v)) }

func (w *Writer) Str(s string) {
	if len(s) > 255 {
		s = s[:255]
	}
	w.U8(uint8(len(s)))
	w.B = append(w.B, s...)
}

// Pos writes a world position (meters) as centimeters.
func (w *Writer) Pos(x, z float64) {
	w.I16(Cm(x))
	w.I16(Cm(z))
}

// Yaw writes an angle (radians, 0 = +z) in 256 steps.
func (w *Writer) Yaw(rad float64) {
	turn := rad / (2 * math.Pi)
	turn -= math.Floor(turn)
	w.U8(uint8(int(math.Round(turn*256)) & 255))
}

func Cm(m float64) int16 {
	v := math.Round(m * 100)
	if v > 32767 {
		v = 32767
	} else if v < -32768 {
		v = -32768
	}
	return int16(v)
}

var ErrShort = errors.New("packet too short")

// Reader reads fields in order; the first missing byte sets Err and every later read returns zero.
type Reader struct {
	B   []byte
	off int
	Err error
}

func NewReader(b []byte) *Reader { return &Reader{B: b} }

func (r *Reader) need(n int) bool {
	if r.Err != nil || r.off+n > len(r.B) {
		r.Err = ErrShort
		return false
	}
	return true
}

func (r *Reader) U8() uint8 {
	if !r.need(1) {
		return 0
	}
	v := r.B[r.off]
	r.off++
	return v
}

func (r *Reader) I8() int8 { return int8(r.U8()) }

func (r *Reader) U16() uint16 {
	if !r.need(2) {
		return 0
	}
	v := binary.LittleEndian.Uint16(r.B[r.off:])
	r.off += 2
	return v
}

func (r *Reader) I16() int16 { return int16(r.U16()) }

func (r *Reader) U32() uint32 {
	if !r.need(4) {
		return 0
	}
	v := binary.LittleEndian.Uint32(r.B[r.off:])
	r.off += 4
	return v
}

func (r *Reader) I32() int32 { return int32(r.U32()) }

func (r *Reader) Str() string {
	n := int(r.U8())
	if !r.need(n) {
		return ""
	}
	s := string(r.B[r.off : r.off+n])
	r.off += n
	return s
}

func (r *Reader) Pos() (float64, float64) {
	x := float64(r.I16()) / 100
	z := float64(r.I16()) / 100
	return x, z
}
