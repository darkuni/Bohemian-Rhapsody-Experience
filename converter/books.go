package main

// Bakes GAF and Spine 2D animations into flipbooks: one small mesh per frame.

import (
	"bytes"
	"compress/zlib"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"sort"
	"strconv"
	"strings"
)

type frame struct {
	v, u   [][2]float64
	c      [][4]float64
	p      []int
	i      []int32
	mu     [][2]float64
	mr     [][4]float64
	masked bool
}

func (c *conv) addBook(name string, fr []frame, fps float64, texs []any) string {
	lo, hi := []float64{1e9, 1e9}, []float64{-1e9, -1e9}
	out := []any{}
	cache := map[string]any{}
	for _, f := range fr {
		if len(f.v) == 0 {
			out = append(out, []any{})
			continue
		}
		var v, u, col, mu, mr []float32
		solid := true
		for j, p := range f.v {
			for a := 0; a < 2; a++ {
				lo[a], hi[a] = min(lo[a], p[a]), max(hi[a], p[a])
			}
			v = append(v, float32(p[0]), float32(p[1]), float32(f.p[j]))
			u = append(u, float32(f.u[j][0]), float32(f.u[j][1]))
			for _, x := range f.c[j] {
				col = append(col, float32(x))
				solid = solid && x >= .9999
			}
		}
		for j := range f.mu {
			mu = append(mu, float32(f.mu[j][0]), float32(f.mu[j][1]))
			for _, x := range f.mr[j] {
				mr = append(mr, float32(x))
			}
		}
		var b bytes.Buffer
		binary.Write(&b, binary.LittleEndian, v)
		binary.Write(&b, binary.LittleEndian, col)
		binary.Write(&b, binary.LittleEndian, u)
		binary.Write(&b, binary.LittleEndian, mu)
		if e, ok := cache[b.String()]; ok {
			out = append(out, e)
			continue
		}
		e := []any{len(f.v), c.wr(v), c.wr(u), c.wr(f.i), 0, 0, 0}
		if !solid {
			e[4] = c.wr(col)
		}
		if f.masked {
			e[5], e[6] = c.wr(mu), c.wr(mr)
		}
		cache[b.String()] = e
		out = append(out, e)
	}
	c.book[name] = M{"fps": fps, "tex": texs, "f": out, "aabb": [][]float64{lo, hi}}
	return name
}

// ---------- GAF

type gafObj struct {
	id     uint32
	z      int32
	al     float64
	m      [6]float64
	ct     []float64
	mask   uint32
	masked bool
}
type gafFrame struct {
	n    uint32
	objs []gafObj
	has  bool
}
type gafEl struct {
	p, o, s [2]float64
	w, h    float64
	a       uint32
	rot     bool
}
type gafAtlas struct {
	scale float64
	src   map[uint32]string
	el    map[uint32]gafEl
}
type gafTL struct {
	atl    []gafAtlas
	ob, mk map[uint32]uint32
	fr     []gafFrame
	n      int
}

func newTL() *gafTL           { return &gafTL{ob: map[uint32]uint32{}, mk: map[uint32]uint32{}} }
func (r *reader) fv() float64 { return float64(r.f32()) }
func (r *reader) gs() string  { return string(r.bytes(int(r.u16()))) }

func gafParse(raw []byte) ([]*gafTL, error) {
	r := &reader{b: raw, p: 4}
	major := r.u8()
	r.u8()
	r.u32()
	if raw[0] == 'C' || raw[2] == 'C' {
		z, e := zlib.NewReader(bytes.NewReader(raw[r.p:]))
		if e != nil {
			return nil, e
		}
		b, e := io.ReadAll(z)
		if e != nil {
			return nil, e
		}
		r = &reader{b: b}
	}
	root := newTL()
	all := []*gafTL{root}
	if major >= 4 {
		for k := 0; k < 2; k++ {
			for n := r.u32(); n > 0; n-- {
				r.u32()
			}
		}
	} else {
		root.n = int(r.u16())
		r.p += 24
	}
	var body func(t *gafTL, end int)
	body = func(t *gafTL, end int) {
		for r.p < end {
			tag, l := r.u16(), int(r.u32())
			p := r.p
			switch tag {
			case 1, 8, 15:
				t.atl = append(t.atl, r.gafAtlas(map[uint16]int{1: 1, 8: 2, 15: 3}[tag]))
			case 2, 3, 10, 11:
				d := t.ob
				if tag == 2 || tag == 11 {
					d = t.mk
				}
				for n := r.u32(); n > 0; n-- {
					i := r.u32()
					d[i] = r.u32()
					if tag > 9 {
						r.u16()
					}
				}
			case 4, 12:
				t.fr = r.gafFrames(tag == 12)
			case 13:
				r.u32()
				q := newTL()
				q.n = int(r.u32())
				r.p += 24
				if r.u8() != 0 {
					r.gs()
				}
				all = append(all, q)
				body(q, p+l)
			}
			r.p = p + l
		}
	}
	body(root, len(r.b))
	return all, nil
}
func (r *reader) gafAtlas(ver int) gafAtlas {
	a := gafAtlas{scale: r.fv(), src: map[uint32]string{}, el: map[uint32]gafEl{}}
	for n := r.u8(); n > 0; n-- {
		i := r.u32()
		for k, m := 0, int(r.u8()); k < m; k++ {
			s := r.gs()
			r.fv()
			if k == 0 {
				a.src[i] = s
			}
		}
	}
	for n := r.u32(); n > 0; n-- {
		var e gafEl
		e.p = [2]float64{r.fv(), r.fv()}
		e.o = [2]float64{r.fv(), r.fv()}
		s := 1.0
		if ver < 3 {
			s = r.fv()
		}
		e.w, e.h = r.fv(), r.fv()
		e.a = r.u32()
		id := r.u32()
		if ver > 1 && r.u8() != 0 {
			r.p += 16
		}
		e.s = [2]float64{s, s}
		if ver > 2 {
			e.s = [2]float64{r.fv(), r.fv()}
			e.rot = r.u8() != 0
			r.gs()
		}
		a.el[id] = e
	}
	return a
}
func (r *reader) gafFrames(v2 bool) []gafFrame {
	n := r.u32()
	out := make([]gafFrame, 0, n)
	for ; n > 0; n-- {
		f := gafFrame{n: r.u32(), has: true}
		act := false
		if v2 {
			f.has = r.u8() != 0
			act = r.u8() != 0
		}
		if f.has {
			for k := r.u32(); k > 0; k-- {
				hc, hm, he := r.u8(), r.u8(), r.u8()
				o := gafObj{id: r.u32(), z: int32(r.u32()), al: r.fv()}
				for q := range o.m {
					o.m[q] = r.fv()
				}
				if hc != 0 {
					for q := 0; q < 7; q++ {
						o.ct = append(o.ct, r.fv())
					}
				}
				if he != 0 {
					for q := r.u8(); q > 0; q-- {
						switch r.u32() {
						case 0:
							r.p += 26
						case 1:
							r.p += 8
						case 2:
							r.p += 18
						case 6:
							r.p += 80
						default:
							panic("unknown GAF filter")
						}
					}
				}
				if hm != 0 {
					o.mask, o.masked = r.u32(), true
				}
				f.objs = append(f.objs, o)
			}
		}
		if act {
			for k := r.u32(); k > 0; k-- {
				r.u32()
				r.gs()
				l := int(r.u32())
				r.p += l
			}
		}
		out = append(out, f)
	}
	return out
}

func (c *conv) texByName(n string) *object {
	if len(c.texBy) == 0 {
		for _, f := range c.lib.all() {
			for _, o := range f.list {
				if o.kind() == "Texture2D" {
					c.texBy[st(o.read()["m_Name"])] = o
				}
			}
		}
	}
	return c.texBy[n]
}

func (c *conv) gafBook(a *object, s M) any {
	if a == nil {
		return nil
	}
	name := st(a.read()["m_Name"])
	if _, ok := c.book[name]; ok {
		return name
	}
	tls, e := gafParse(by(a.read()["m_AssetData"]))
	if e != nil {
		panic(e)
	}
	T := tls[0]
	if len(T.atl) == 0 {
		for _, t := range tls {
			if len(t.atl) > 0 {
				T = t
				break
			}
		}
	}
	scale, ppu := fl(s["m_Scale"]), fl(s["m_PixelsPerUnit"])
	at := T.atl[0]
	for _, x := range T.atl {
		if math.Abs(x.scale-scale) < math.Abs(at.scale-scale) {
			at = x
		}
	}
	var ids []uint32
	for i := range at.src {
		ids = append(ids, i)
	}
	sort.Slice(ids, func(i, j int) bool { return ids[i] < ids[j] })
	var texs []any
	dim := map[uint32][2]float64{}
	idx := map[uint32]int{}
	for k, i := range ids {
		idx[i] = k
		o := c.texByName(strings.ReplaceAll(at.src[i], ".png", ""))
		if o == nil {
			c.warn("%s: missing picture %s", name, at.src[i])
			continue
		}
		texs = append(texs, c.texture(ptr{o: o}))
		w, h := texSize(o)
		dim[i] = [2]float64{w, h}
	}
	num := ppu / scale
	quad := func(el gafEl, m [6]float64) (q, u [4][2]float64) {
		sx, sy := el.s[0]*ppu, el.s[1]*ppu
		l, t := -el.p[0]/sx, el.p[1]/sy
		gw, gh := el.w, el.h
		if el.rot {
			gw, gh = gh, gw
		}
		r, b := l+gw/sx, t-gh/sy
		f := func(x, y float64) [2]float64 {
			return [2]float64{m[0]*x - m[2]*y + m[4]/num, -m[1]*x + m[3]*y - m[5]/num}
		}
		q = [4][2]float64{f(l, b), f(l, t), f(r, t), f(r, b)}
		W, H := dim[el.a][0], dim[el.a][1]
		u0, v0 := el.o[0]/W, el.o[1]/H
		u1, v1 := u0+el.w/W, v0+el.h/H
		if el.rot {
			u = [4][2]float64{{u0, v0}, {u1, v0}, {u1, v1}, {u0, v1}}
		} else {
			u = [4][2]float64{{u0, v1}, {u0, v0}, {u1, v0}, {u1, v1}}
		}
		return
	}
	fm := map[uint32][]gafObj{}
	for _, f := range T.fr {
		fm[f.n] = f.objs
	}
	cur := map[uint32]gafObj{}
	var order []uint32
	var frs []frame
	for k := 1; k <= T.n; k++ {
		for _, o := range fm[uint32(k)] {
			if _, ok := cur[o.id]; !ok {
				order = append(order, o.id)
			}
			cur[o.id] = o
		}
		var f frame
		var os []gafObj
		for _, i := range order {
			os = append(os, cur[i])
			f.masked = f.masked || cur[i].masked
		}
		sort.SliceStable(os, func(i, j int) bool { return os[i].z < os[j].z })
		for _, o := range os {
			_, isMask := T.mk[o.id]
			eid, ok := T.ob[o.id]
			if o.al <= 0 || isMask || !ok {
				continue
			}
			el, ok := at.el[eid]
			if !ok {
				continue
			}
			q, u := quad(el, o.m)
			n := int32(len(f.v))
			col := [4]float64{1, 1, 1, o.al}
			if o.ct != nil {
				col = [4]float64{o.ct[1], o.ct[3], o.ct[5], o.al}
			}
			for a := 0; a < 4; a++ {
				f.v, f.u, f.c, f.p = append(f.v, q[a]), append(f.u, u[a]), append(f.c, col), append(f.p, idx[el.a])
			}
			f.i = append(f.i, n, n+1, n+2, n, n+2, n+3)
			if !f.masked {
				continue
			}
			mo, ok1 := cur[o.mask]
			me, ok2 := at.el[T.mk[o.mask]]
			if _, ok3 := T.mk[o.mask]; !o.masked || !ok1 || !ok2 || !ok3 {
				for a := 0; a < 4; a++ {
					f.mu, f.mr = append(f.mu, [2]float64{}), append(f.mr, [4]float64{})
				}
				continue
			}
			mq, mu := quad(me, mo.m)
			B := mq[1]
			X := [2]float64{mq[2][0] - B[0], mq[2][1] - B[1]}
			Y := [2]float64{mq[0][0] - B[0], mq[0][1] - B[1]}
			det := X[0]*Y[1] - Y[0]*X[1]
			if math.Abs(det) < 1e-12 {
				for a := 0; a < 4; a++ {
					f.mu, f.mr = append(f.mu, [2]float64{-9, -9}), append(f.mr, [4]float64{0, 0, 0, float64(idx[me.a])})
				}
				continue
			}
			u0, v0, du, dv := mu[1][0], mu[1][1], mu[2][0]-mu[1][0], mu[0][1]-mu[1][1]
			if me.rot {
				u0, v0, du, dv = mu[0][0], mu[0][1], mu[1][0]-mu[0][0], mu[3][1]-mu[0][1]
			}
			for _, p := range q {
				dx, dy := p[0]-B[0], p[1]-B[1]
				s0, s1 := (Y[1]*dx-Y[0]*dy)/det, (-X[1]*dx+X[0]*dy)/det
				if me.rot {
					s0, s1 = 1-s1, s0
				}
				f.mu, f.mr = append(f.mu, [2]float64{s0, s1}), append(f.mr, [4]float64{u0, v0, du, dv})
			}
		}
		frs = append(frs, f)
	}
	fps := fl(s["m_TargetFPS"])
	if fps == 0 {
		fps = 24
	}
	return c.addBook(name, frs, fps, texs)
}

// ---------- Spine

type region struct {
	p                                int
	x, y, w, h, ow, oh, ox, oy, W, H float64
	rot                              bool
}

func spineAtlas(t string) map[string]region {
	out := map[string]region{}
	page := -1
	head := true
	var W, H float64
	cur := ""
	for _, l := range strings.Split(strings.ReplaceAll(t, "\r", ""), "\n") {
		s := strings.TrimSpace(l)
		if s == "" {
			head = true
			continue
		}
		if head {
			page++
			head, cur = false, ""
			continue
		}
		k, v, ok := strings.Cut(s, ":")
		if !ok {
			cur = s
			out[cur] = region{p: page, W: W, H: H}
			continue
		}
		var n [2]float64
		for i, x := range strings.SplitN(v, ",", 2) {
			n[i], _ = strconv.ParseFloat(strings.TrimSpace(x), 64)
		}
		if cur == "" {
			if k == "size" {
				W, H = n[0], n[1]
			}
			continue
		}
		r := out[cur]
		switch k {
		case "rotate":
			r.rot = strings.TrimSpace(v) == "true"
		case "xy":
			r.x, r.y = n[0], n[1]
		case "size":
			r.w, r.h = n[0], n[1]
		case "orig":
			r.ow, r.oh = n[0], n[1]
		case "offset":
			r.ox, r.oy = n[0], n[1]
		}
		out[cur] = r
	}
	return out
}
func def(m M, k string, d float64) float64 {
	if v, ok := m[k]; ok {
		return fl(v)
	}
	return d
}
func bez(k M, t float64) float64 {
	c, ok := k["curve"]
	if !ok {
		return t
	}
	if s, ok := c.(string); ok {
		if s == "stepped" {
			return 0
		}
		return t
	}
	q := li(c)
	x1, y1, x2, y2 := fl(q[0]), fl(q[1]), fl(q[2]), fl(q[3])
	lo, hi := 0., 1.
	for i := 0; i < 18; i++ {
		m := (lo + hi) / 2
		if 3*(1-m)*(1-m)*m*x1+3*(1-m)*m*m*x2+m*m*m < t {
			lo = m
		} else {
			hi = m
		}
	}
	m := (lo + hi) / 2
	return 3*(1-m)*(1-m)*m*y1 + 3*(1-m)*m*m*y2 + m*m*m
}
func seg(ks []any, t float64) (M, M, float64, bool) {
	tm := func(i int) float64 { return def(mm(ks[i]), "time", 0) }
	if t < tm(0) {
		return nil, nil, 0, false
	}
	for i := 0; i < len(ks)-1; i++ {
		if t < tm(i+1) {
			return mm(ks[i]), mm(ks[i+1]), bez(mm(ks[i]), (t-tm(i))/(tm(i+1)-tm(i))), true
		}
	}
	l := mm(ks[len(ks)-1])
	return l, l, 0, true
}
func hexCol(s string) (c [4]float64) {
	for i := range c {
		v, _ := strconv.ParseUint(s[i*2:i*2+2], 16, 8)
		c[i] = float64(v) / 255
	}
	return
}
func lastTime(v any) float64 {
	r := 0.
	switch x := v.(type) {
	case M:
		r = def(x, "time", 0)
		for _, e := range x {
			r = max(r, lastTime(e))
		}
	case []any:
		for _, e := range x {
			r = max(r, lastTime(e))
		}
	}
	return r
}

func (c *conv) spineBook(a *object, anim string) any {
	if a == nil {
		return nil
	}
	v := a.read()
	name := "sp_" + st(v["m_Name"]) + "_" + anim
	if _, ok := c.book[name]; ok {
		return name
	}
	as := pp(li(v["atlasAssets"])[0]).o.read()
	text := func(p ptr) []byte { return raw(p.o.read()["m_Script"]) }
	atl := spineAtlas(string(text(pp(as["atlasFile"]))))
	var j M
	if e := json.Unmarshal(text(pp(v["skeletonJSON"])), &j); e != nil {
		panic(e)
	}
	var texs []any
	for _, m := range li(as["materials"]) {
		k := c.mat(pp(m)).(string)
		texs = append(texs, mm(mm(c.mats[k])["tex"])["_MainTex"].([]any)[0])
	}
	frs, fps := spineBake(j, atl, anim, 30, fl(v["scale"]))
	return c.addBook(name, frs, fps, texs)
}

func spineBake(j M, atl map[string]region, anim string, fps, scale float64) ([]frame, float64) {
	A := mm(mm(j["animations"])[anim])
	dur := lastTime(any(A))
	if A == nil {
		dur = 0
	}
	n := max(1, int(math.RoundToEven(dur*fps)))
	var out []frame
	bones, slots := li(j["bones"]), li(j["slots"])
	skin := mm(mm(j["skins"])["default"])
	for k := 0; k < n; k++ {
		t := 0.
		if n > 1 {
			t = float64(k) / float64(n) * dur
		}
		W := map[string][6]float64{}
		for _, b := range bones {
			b := mm(b)
			x, y, r, sx, sy := def(b, "x", 0), def(b, "y", 0), def(b, "rotation", 0), def(b, "scaleX", 1), def(b, "scaleY", 1)
			T := mm(mm(A["bones"])[st(b["name"])])
			mix := func(tl, f string, d float64) (float64, bool) {
				ks := li(T[tl])
				if len(ks) == 0 {
					return 0, false
				}
				p, q, u, ok := seg(ks, t)
				if !ok {
					return 0, false
				}
				if tl == "rotate" {
					e := math.Mod(def(q, f, 0)-def(p, f, 0)+180, 360)
					if e < 0 {
						e += 360
					}
					return def(p, f, 0) + (e-180)*u, true
				}
				return def(p, f, d) + (def(q, f, d)-def(p, f, d))*u, true
			}
			if d, ok := mix("rotate", "angle", 0); ok {
				r += d
			}
			if d, ok := mix("translate", "x", 0); ok {
				x += d
				d, _ = mix("translate", "y", 0)
				y += d
			}
			if d, ok := mix("scale", "x", 1); ok {
				sx *= d
				d, _ = mix("scale", "y", 1)
				sy *= d
			}
			s, co := math.Sincos(r * math.Pi / 180)
			la, lb, lc, ld := co*sx, -s*sy, s*sx, co*sy
			if pn := st(b["parent"]); pn != "" {
				p := W[pn]
				W[st(b["name"])] = [6]float64{p[0]*la + p[1]*lc, p[0]*lb + p[1]*ld, p[2]*la + p[3]*lc, p[2]*lb + p[3]*ld, p[0]*x + p[1]*y + p[4], p[2]*x + p[3]*y + p[5]}
			} else {
				W[st(b["name"])] = [6]float64{la, lb, lc, ld, x, y}
			}
		}
		order := make([]int, len(slots))
		for i := range order {
			order[i] = i
		}
		do := li(A["drawOrder"])
		if do == nil {
			do = li(A["draworder"])
		}
		var last M
		for _, d := range do {
			if def(mm(d), "time", 0) <= t {
				last = mm(d)
			}
		}
		if of := li(last["offsets"]); len(of) > 0 {
			N := len(order)
			nw := make([]int, N)
			for i := range nw {
				nw[i] = -1
			}
			var un []int
			oi := 0
			for _, o := range of {
				si := 0
				for i, s := range slots {
					if mm(s)["name"] == mm(o)["slot"] {
						si = i
					}
				}
				for oi != si {
					un = append(un, oi)
					oi++
				}
				nw[oi+int(def(mm(o), "offset", 0))] = oi
				oi++
			}
			for ; oi < N; oi++ {
				un = append(un, oi)
			}
			for i := N - 1; i >= 0; i-- {
				if nw[i] == -1 {
					nw[i] = un[len(un)-1]
					un = un[:len(un)-1]
				}
			}
			order = nw
		}
		var f frame
		for _, si := range order {
			sl := mm(slots[si])
			sn := st(sl["name"])
			an := st(sl["attachment"])
			col := [4]float64{1, 1, 1, 1}
			if s := st(sl["color"]); s != "" {
				col = hexCol(s)
			}
			T := mm(mm(A["slots"])[sn])
			for _, k := range li(T["attachment"]) {
				if def(mm(k), "time", 0) <= t {
					an = st(mm(k)["name"])
				}
			}
			if ks := li(T["color"]); len(ks) > 0 {
				if p, q, u, ok := seg(ks, t); ok {
					a, b := hexCol(st(p["color"])), hexCol(st(q["color"]))
					for i := range col {
						col[i] = a[i] + (b[i]-a[i])*u
					}
				}
			}
			at := mm(mm(skin[sn])[an])
			if an == "" || at == nil {
				continue
			}
			rn := an
			if s := st(at["path"]); s != "" {
				rn = s
			} else if s := st(at["name"]); s != "" {
				rn = s
			}
			rg, ok := atl[rn]
			if !ok {
				continue
			}
			if s := st(at["color"]); s != "" {
				for i, x := range hexCol(s) {
					col[i] *= x
				}
			}
			m := W[st(sl["bone"])]
			var loc, uv [][2]float64
			var tri []int32
			ty := st(at["type"])
			switch ty {
			case "", "region":
				s, co := math.Sincos(def(at, "rotation", 0) * math.Pi / 180)
				sx, sy, w, h := def(at, "scaleX", 1), def(at, "scaleY", 1), fl(at["width"]), fl(at["height"])
				kx, ky := w/rg.ow*sx, h/rg.oh*sy
				x0, y0 := -w/2*sx+rg.ox*kx, -h/2*sy+rg.oy*ky
				x1, y1 := x0+rg.w*kx, y0+rg.h*ky
				for _, p := range [4][2]float64{{x0, y0}, {x0, y1}, {x1, y1}, {x1, y0}} {
					loc = append(loc, [2]float64{p[0]*co - p[1]*s + def(at, "x", 0), p[0]*s + p[1]*co + def(at, "y", 0)})
				}
				pw, ph := rg.w, rg.h
				if rg.rot {
					pw, ph = ph, pw
				}
				u0, v0, u1, v1 := rg.x/rg.W, rg.y/rg.H, (rg.x+pw)/rg.W, (rg.y+ph)/rg.H
				uv = [][2]float64{{u0, v1}, {u0, v0}, {u1, v0}, {u1, v1}}
				if rg.rot {
					uv = [][2]float64{{u1, v1}, {u0, v1}, {u0, v0}, {u1, v0}}
				}
				tri = []int32{0, 1, 2, 0, 2, 3}
			case "mesh":
				vs := li(at["vertices"])
				uvs := li(at["uvs"])
				if len(vs) != len(uvs) {
					panic(fmt.Sprintf("weighted Spine mesh %s", an))
				}
				d := make([]float64, len(vs))
				for i, x := range vs {
					d[i] = fl(x)
				}
				if ks := li(mm(mm(mm(A["deform"])["default"])[sn])[an]); len(ks) > 0 {
					if p, q, u, ok := seg(ks, t); ok {
						ex := func(k M) []float64 {
							o := make([]float64, len(vs))
							for i, x := range li(k["vertices"]) {
								o[int(def(k, "offset", 0))+i] = fl(x)
							}
							return o
						}
						a, b := ex(p), ex(q)
						for i := range d {
							d[i] += a[i] + (b[i]-a[i])*u
						}
					}
				}
				for i := 0; i < len(d); i += 2 {
					loc = append(loc, [2]float64{d[i], d[i+1]})
					u, v := fl(uvs[i]), fl(uvs[i+1])
					if rg.rot {
						uv = append(uv, [2]float64{(rg.x + v*rg.h) / rg.W, (rg.y + rg.w - u*rg.w) / rg.H})
					} else {
						uv = append(uv, [2]float64{(rg.x + u*rg.w) / rg.W, (rg.y + v*rg.h) / rg.H})
					}
				}
				for _, x := range li(at["triangles"]) {
					tri = append(tri, int32(fl(x)))
				}
			default:
				continue
			}
			o := int32(len(f.v))
			for i, p := range loc {
				f.v = append(f.v, [2]float64{(m[0]*p[0] + m[1]*p[1] + m[4]) * scale, (m[2]*p[0] + m[3]*p[1] + m[5]) * scale})
				f.u, f.c, f.p = append(f.u, uv[i]), append(f.c, col), append(f.p, rg.p)
			}
			for _, x := range tri {
				f.i = append(f.i, o+x)
			}
		}
		out = append(out, f)
	}
	if dur > 0 {
		fps = float64(n) / dur
	}
	return out, fps
}
