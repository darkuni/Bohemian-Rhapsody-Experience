package main

// Reads Unity 5.3 serialized files. The files carry no type information, so the field
// layouts (names and types only) are embedded in schema.json.gz.

import (
	"bytes"
	"compress/gzip"
	_ "embed"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"strings"
)

//go:embed schema.json.gz
var schemaGz []byte

type node struct {
	typ, name string
	align     bool
	kids      []*node
}
type M = map[string]any

func (n *node) UnmarshalJSON(b []byte) error {
	var r []json.RawMessage
	if e := json.Unmarshal(b, &r); e != nil {
		return e
	}
	var a int
	json.Unmarshal(r[0], &n.typ)
	json.Unmarshal(r[1], &n.name)
	json.Unmarshal(r[2], &a)
	n.align = a == 1
	if len(r) > 3 {
		return json.Unmarshal(r[3], &n.kids)
	}
	return nil
}

var dbg bool
var schema map[string]*node

func loadSchema() {
	z, _ := gzip.NewReader(bytes.NewReader(schemaGz))
	b, _ := io.ReadAll(z)
	if e := json.Unmarshal(b, &schema); e != nil {
		panic(e)
	}
	for k, n := range schema {
		if strings.HasPrefix(k, "mb:") {
			n.kids[1].align = true // m_Enabled is padded
		}
	}
}

var classNames = map[int]string{1: "GameObject", 4: "Transform", 20: "Camera", 21: "Material", 23: "MeshRenderer", 28: "Texture2D", 33: "MeshFilter", 43: "Mesh", 48: "Shader", 49: "TextAsset", 74: "AnimationClip", 82: "AudioSource", 83: "AudioClip", 89: "Cubemap", 91: "AnimatorController", 95: "Animator", 104: "RenderSettings", 114: "MonoBehaviour", 115: "MonoScript", 137: "SkinnedMeshRenderer", 198: "ParticleSystem", 212: "SpriteRenderer", 213: "Sprite", 224: "RectTransform", 225: "CanvasGroup"}

type object struct {
	f          *sfile
	id         int64
	off, size  int
	class      int
	val        M
	script     string
	assetClass string
}
type sfile struct {
	name string
	b    []byte
	obj  map[int64]*object
	list []*object
	ext  []string
	lib  *library
}

// ptr is a resolved reference: file name (for built-ins) plus object
type ptr struct {
	o    *object
	file string
	id   int64
}
type library struct {
	files map[string]*sfile
	get   func(string) []byte
	names []string
}

// all opens every asset file in the app
func (l *library) all() []*sfile {
	var r []*sfile
	for _, n := range l.names {
		if strings.Contains(n, ".resource") || strings.HasPrefix(n, "unity") || n == "Managed" || n == "Resources" || strings.HasSuffix(n, ".xml") || strings.HasSuffix(n, ".png") {
			continue
		}
		if f := l.open(n); f != nil {
			r = append(r, f)
		}
	}
	return r
}

func (l *library) open(name string) *sfile {
	key := strings.ToLower(name)
	if f, ok := l.files[key]; ok {
		return f
	}
	b := l.get(name)
	if b == nil {
		l.files[key] = nil
		return nil
	}
	f := parseSerialized(name, b)
	f.lib = l
	l.files[key] = f
	return f
}

type reader struct {
	b []byte
	p int
	f *sfile
}

func (r *reader) al()         { r.p = (r.p + 3) &^ 3 }
func (r *reader) u8() byte    { v := r.b[r.p]; r.p++; return v }
func (r *reader) u16() uint16 { v := binary.LittleEndian.Uint16(r.b[r.p:]); r.p += 2; return v }
func (r *reader) u32() uint32 { v := binary.LittleEndian.Uint32(r.b[r.p:]); r.p += 4; return v }
func (r *reader) u64() uint64 { v := binary.LittleEndian.Uint64(r.b[r.p:]); r.p += 8; return v }
func (r *reader) f32() float32 {
	return math.Float32frombits(r.u32())
}
func (r *reader) cstr() string {
	i := bytes.IndexByte(r.b[r.p:], 0)
	s := string(r.b[r.p : r.p+i])
	r.p += i + 1
	return s
}
func (r *reader) bytes(n int) []byte { v := r.b[r.p : r.p+n]; r.p += n; return v }

func parseSerialized(name string, b []byte) *sfile {
	f := &sfile{name: name, b: b, obj: map[int64]*object{}}
	if v := binary.BigEndian.Uint32(b[8:]); v != 15 {
		panic(fmt.Sprintf("%s: unexpected file version %d (is this the right app version?)", name, v))
	}
	data := int(binary.BigEndian.Uint32(b[12:]))
	r := &reader{b: b, p: 20}
	r.cstr()
	r.u32()
	if r.u8() != 0 {
		panic(name + ": unexpected type information")
	}
	for n := r.u32(); n > 0; n-- {
		if int32(r.u32()) < 0 {
			r.p += 16
		}
		r.p += 16
	}
	for n := r.u32(); n > 0; n-- {
		r.al()
		o := &object{f: f, id: int64(r.u64())}
		o.off = data + int(r.u32())
		o.size = int(r.u32())
		r.u32()
		o.class = int(r.u16())
		r.u16()
		r.u8()
		f.obj[o.id] = o
		f.list = append(f.list, o)
	}
	for n := r.u32(); n > 0; n-- {
		r.u32()
		r.al()
		r.p += 8
	}
	for n := r.u32(); n > 0; n-- {
		r.cstr()
		r.p += 20
		f.ext = append(f.ext, r.cstr())
	}
	return f
}

func (o *object) kind() string { return classNames[o.class] }

// read decodes the object once and caches it
func (o *object) read() M {
	if o.val != nil {
		return o.val
	}
	k := o.kind()
	r := &reader{b: o.f.b[o.off : o.off+o.size], f: o.f}
	if o.class == 114 {
		// m_GameObject (12) m_Enabled (4) m_Script (12)
		h := &reader{b: r.b, p: 16, f: o.f}
		s := h.pptr()
		if s.o == nil {
			o.val = M{}
			return o.val
		}
		sc := s.o.read()
		o.script = sc["m_ClassName"].(string)
		k = o.script
		if ns, _ := sc["m_Namespace"].(string); ns != "" {
			k = ns + "." + k
		}
		k = "mb:" + k
	}
	n := schema[k]
	if n == nil {
		panic("no layout for " + k)
	}
	func() {
		defer func() {
			if e := recover(); e != nil {
				panic(fmt.Sprintf("%s %d (%s): %v", o.f.name, o.id, k, e))
			}
		}()
		o.val = r.value(n).(M)
	}()
	if dbg && r.p != len(r.b) {
		fmt.Println("leftover", o.f.name, o.id, k, r.p, len(r.b))
	}
	return o.val
}
func (r *reader) pptr() ptr {
	fi := int32(r.u32())
	id := int64(r.u64())
	if id == 0 {
		return ptr{}
	}
	if fi == 0 {
		return ptr{o: r.f.obj[id], file: r.f.name, id: id}
	}
	if fi < 0 || int(fi) > len(r.f.ext) {
		return ptr{} // trailing fields some plugin versions add; none of them are used
	}
	n := r.f.ext[fi-1]
	if i := strings.LastIndexByte(n, '/'); i >= 0 {
		n = n[i+1:]
	}
	p := ptr{file: n, id: id}
	if n == "unity default resources" || n == "unity_builtin_extra" {
		return p
	}
	if sf := r.f.lib.open(n); sf != nil {
		p.o = sf.obj[id]
	}
	return p
}
func (r *reader) value(n *node) (v any) {
	al := n.align
	switch n.typ {
	case "SInt8":
		v = int64(int8(r.u8()))
	case "UInt8", "char", "bool":
		v = int64(r.u8())
	case "short", "SInt16":
		v = int64(int16(r.u16()))
	case "UInt16", "unsigned short":
		v = int64(r.u16())
	case "int", "SInt32":
		v = int64(int32(r.u32()))
	case "unsigned int", "UInt32", "Type*":
		v = int64(r.u32())
	case "long long", "SInt64":
		v = int64(r.u64())
	case "UInt64", "unsigned long long":
		v = int64(r.u64())
	case "float":
		v = r.f32()
	case "double":
		v = math.Float64frombits(r.u64())
	case "string":
		v = string(r.bytes(int(r.u32())))
		al = true
	case "TypelessData":
		v = r.bytes(int(r.u32()))
	default:
		if strings.HasPrefix(n.typ, "PPtr<") {
			v = r.pptr()
			break
		}
		if len(n.kids) == 1 && n.kids[0].typ == "Array" {
			a := n.kids[0]
			if a.align {
				al = true
			}
			c := int(int32(r.u32()))
			e := a.kids[1]
			if e.align && len(e.kids) == 0 { // aligned once, after the whole array
				e = &node{typ: e.typ, name: e.name}
				al = true
			}
			if e.typ == "UInt8" || e.typ == "char" {
				v = r.bytes(c)
				break
			}
			l := make([]any, c)
			for i := range l {
				l[i] = r.value(e)
			}
			v = l
			break
		}
		m := make(M, len(n.kids))
		for _, k := range n.kids {
			m[k.name] = r.value(k)
		}
		v = m
	}
	if al {
		r.al()
	}
	return v
}

// small accessors
func fl(v any) float64 {
	switch x := v.(type) {
	case float32:
		return float64(x)
	case float64:
		return x
	case int64:
		return float64(x)
	}
	return 0
}
func in(v any) int    { x, _ := v.(int64); return int(x) }
func st(v any) string { x, _ := v.(string); return x }
func pp(v any) ptr    { x, _ := v.(ptr); return x }
func li(v any) []any  { x, _ := v.([]any); return x }
func mm(v any) M      { x, _ := v.(M); return x }
func by(v any) []byte { x, _ := v.([]byte); return x }
func dat(v any) M     { return mm(mm(v)["data"]) }
func fs(m M, ks string) []any {
	r := []any{}
	for _, c := range ks {
		r = append(r, m[string(c)])
	}
	return r
}
