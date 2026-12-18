package main

import (
	"bytes"
	"encoding/binary"
	"fmt"
	"image"
	"image/png"
	"math"
	"strings"
)

// pixels decodes a Unity texture (one face) to RGBA, top row first
func pixels(o *object, face int) ([]byte, int, int) {
	d := o.read()
	w, h, f := in(d["m_Width"]), in(d["m_Height"]), in(d["m_TextureFormat"])
	src := by(d["image data"])
	if n := in(d["m_ImageCount"]); n > 1 {
		src = src[len(src)/n*face:]
	}
	var p []byte
	switch f {
	case 48, 54:
		p = astc(src, w, h, 4, 4)
	case 49, 55:
		p = astc(src, w, h, 5, 5)
	case 4:
		p = append([]byte{}, src[:w*h*4]...)
	case 5: // ARGB
		p = make([]byte, w*h*4)
		for i := 0; i < w*h; i++ {
			p[i*4], p[i*4+1], p[i*4+2], p[i*4+3] = src[i*4+1], src[i*4+2], src[i*4+3], src[i*4]
		}
	case 13: // RGBA4444
		p = make([]byte, w*h*4)
		for i := 0; i < w*h; i++ {
			v := binary.LittleEndian.Uint16(src[i*2:])
			for c := 0; c < 4; c++ {
				p[i*4+c] = byte(v>>(12-4*c)&15) * 17
			}
		}
	default:
		panic(fmt.Sprintf("picture %v has an unexpected format (%d)", d["m_Name"], f))
	}
	if o.kind() != "Cubemap" { // skybox faces are already stored top row first
		flipRows(p, w, h)
	}
	return p, w, h
}

const (
	fmtRGBA8 = 5
	fmtBC7   = 22
)

// ctex writes Godot's compressed-texture file, with all smaller sizes included
func ctex(p []byte, w, h int, compress bool) []byte {
	fixAlpha(p, w, h)
	var b bytes.Buffer
	mips := 0
	for a := max(w, h); a > 1; a >>= 1 {
		mips++
	}
	kind, format := uint32(1), uint32(fmtRGBA8)
	if compress {
		kind, format = 0, fmtBC7
	}
	b.WriteString("GST2")
	for _, v := range []uint32{1, uint32(w), uint32(h), 1 << 23, 0xFFFFFFFF, 0, 0, 0, kind} {
		binary.Write(&b, binary.LittleEndian, v)
	}
	binary.Write(&b, binary.LittleEndian, [2]uint16{uint16(w), uint16(h)})
	binary.Write(&b, binary.LittleEndian, [2]uint32{uint32(mips), format})
	for {
		if compress {
			b.Write(bc7(p, w, h))
		} else {
			q := pngBytes(p, w, h)
			q = append([]byte("PNG "), q...) // Godot's own marker
			binary.Write(&b, binary.LittleEndian, uint32(len(q)))
			b.Write(q)
		}
		if w == 1 && h == 1 {
			return b.Bytes()
		}
		p, w, h = halve(p, w, h)
	}
}
func pngBytes(p []byte, w, h int) []byte {
	var b bytes.Buffer
	e := png.Encoder{CompressionLevel: png.DefaultCompression}
	if err := e.Encode(&b, &image.NRGBA{Pix: p, Stride: w * 4, Rect: image.Rect(0, 0, w, h)}); err != nil {
		panic(err)
	}
	return b.Bytes()
}

// find looks an asset up by type and name
func (l *library) find(kind, name string) *object {
	for _, f := range l.all() {
		for _, o := range f.list {
			if o.kind() == kind && st(o.read()["m_Name"]) == name {
				return o
			}
		}
	}
	panic(fmt.Sprintf("%s %q is missing from the app files", kind, name))
}

// introCards: the original opening screens
var introCards = [][2]string{{"google", "GPlay Logo"}, {"enosis", "Splash_Enosis"}, {"experiment", "Intro A_0"}, {"headphones", "Intro B_0"}, {"crest", "Queen Emblem"}, {"title", "IntroCards_TapToContinue"},
	{"trivia_A0", "Trivia A_0"}, {"trivia_A1", "Trivia A_1"}, {"trivia_B0", "Trivia B_0"}, {"trivia_C0", "Trivia C_0"}, {"trivia_C1", "Trivia C_1"}}

func (l *library) card(name string) []byte {
	s := l.find("Sprite", name).read()
	p, w, h := pixels(pp(mm(s["m_RD"])["texture"]).o, 0)
	r := mm(mm(s["m_RD"])["textureRect"]) // without the empty border
	rd := func(v float64) int { return int(math.RoundToEven(v)) }
	x0, x1 := rd(fl(r["x"])), rd(fl(r["x"])+fl(r["width"]))
	y0, y1 := rd(float64(h)-fl(r["y"])-fl(r["height"])), rd(float64(h)-fl(r["y"]))
	q := make([]byte, 0, (x1-x0)*(y1-y0)*4)
	for y := y0; y < y1; y++ {
		q = append(q, p[(y*w+x0)*4:(y*w+x1)*4]...)
	}
	return ctex(q, x1-x0, y1-y0, false)
}

// ---------- sound

// setups: header checksum -> encoder quality FMOD used
var setups = map[uint32]int{542711418: 63, 1065107905: 36}

func (l *library) sound(name string) ([]float32, int, int) {
	d := l.find("AudioClip", name).read()
	r := mm(d["m_Resource"])
	src := st(r["m_Source"])
	src = src[strings.LastIndexByte(src, '/')+1:]
	b := l.get(src)
	off := in(r["m_Offset"])
	b = b[off : off+in(r["m_Size"])]
	if string(b[:4]) != "FSB5" || binary.LittleEndian.Uint32(b[24:]) != 15 {
		panic("unexpected sound format")
	}
	u := func(i int) uint32 { return binary.LittleEndian.Uint32(b[i:]) }
	head := 60
	if u(4) == 0 {
		head = 64
	}
	v := binary.LittleEndian.Uint64(b[head:])
	rate := map[uint64]int{8: 44100, 9: 48000}[v>>1&15]
	ch := int(v>>5&1) + 1
	samples := int(v >> 34)
	crc := uint32(0)
	for p, more := head+8, v&1 == 1; more; {
		c := u(p)
		more = c&1 == 1
		if c>>25 == 11 {
			crc = u(p + 4)
		}
		p += 4 + int(c>>1&0xFFFFFF)
	}
	q, ok := setups[crc]
	if !ok {
		panic(fmt.Sprintf("unknown sound setup %d", crc))
	}
	data := b[head+int(u(12))+int(u(16)):]
	pcm, e := decodeFSB(data[:u(20)], q, ch, rate, samples, crc)
	if e != nil {
		panic(e)
	}
	return pcm, ch, rate
}

// stem is one of the 13 sound layers the player mixes as your head turns
type stem struct {
	name string
	l, r float32
	ch   int
}

var stems = []stem{{"w", 1, 1, 0},
	{"x_mp", 1, 1, 3}, {"x_mn", -1, -1, 3}, {"x_sp", 1, -1, 3}, {"x_sn", -1, 1, 3},
	{"y_mp", 1, 1, 1}, {"y_mn", -1, -1, 1}, {"y_sp", 1, -1, 1}, {"y_sn", -1, 1, 1},
	{"z_mp", 1, 1, 2}, {"z_mn", -1, -1, 2}, {"z_sp", 1, -1, 2}, {"z_sn", -1, 1, 2}}
