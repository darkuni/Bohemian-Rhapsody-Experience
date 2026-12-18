package main

// Unpacks compiled Unity animation clips and animator controllers.

import (
	"fmt"
	"hash/crc32"
	"math"
	"sort"
	"strings"
)

func crcs(s string) uint32 { return crc32.ChecksumIEEE([]byte(s)) }

// hashPaths remembers the hash of every object path, because compiled clips only store hashes
func (c *conv) hashPaths(trs []*object) {
	c.crc[0] = ""
	for _, t := range trs {
		path := ""
		for p := t; p != nil; p = pp(p.read()["m_Father"]).o {
			n := st(pp(p.read()["m_GameObject"]).o.read()["m_Name"])
			if path == "" {
				path = n
			} else {
				path = n + "/" + path
			}
			c.crc[crcs(path)] = path
		}
	}
}

var propNames = []string{"m_IsActive", "m_Enabled", "m_Color.r", "m_Color.g", "m_Color.b", "m_Color.a", "m_Sprite", "m_Alpha", "rotationSpeed"}
var matProps = []string{"_Color", "_Blending", "_MainTex", "_Hue", "_HueShift", "_Sat", "_Saturation", "_Val", "_Alpha", "_Tint", "_TintColor", "_AmpMultiplier", "_Sinusoidal"}

func propName(attr uint32, custom int) string {
	for _, n := range propNames {
		if crcs(n) == attr {
			return n
		}
	}
	for _, n := range matProps {
		if crcs(n)&0xFFFFFFF == attr&0xFFFFFFF {
			return "material." + n + "." + string("rgba"[attr>>28&3])
		}
	}
	return fmt.Sprintf("?%d/%d", attr, custom)
}

type skey struct {
	t, a, b, c, v float64
}
type curves struct {
	st         [][]skey
	dense      []any
	dn, frames int
	rate, beg  float64
	cons       []any
}

func (k *curves) at(i int, t float64) float64 {
	if i < len(k.st) {
		s := k.st[i]
		j := sort.Search(len(s), func(j int) bool { return s[j].t > t+1e-9 }) - 1
		if j < 0 {
			if len(s) == 0 {
				return 0
			}
			return s[0].v
		}
		q := s[j]
		if q.t < -1e30 {
			return q.v
		}
		d := t - q.t
		return ((q.a*d+q.b)*d+q.c)*d + q.v
	}
	i -= len(k.st)
	if i < k.dn {
		f := min(max((t-k.beg)*k.rate, 0), float64(k.frames-1))
		a := int(f)
		b := min(a+1, k.frames-1)
		u := f - float64(a)
		return fl(k.dense[a*k.dn+i])*(1-u) + fl(k.dense[b*k.dn+i])*u
	}
	return fl(k.cons[i-k.dn])
}

func (c *conv) clipOf(p ptr) any {
	if p.o == nil {
		return nil
	}
	y := p.o.read()
	name := st(y["m_Name"])
	if _, ok := c.clip[name]; ok {
		return name
	}
	mc := mm(y["m_MuscleClip"])
	cl := dat(mc["m_Clip"])
	var k curves
	sc := mm(cl["m_StreamedClip"])
	k.st = make([][]skey, in(sc["curveCount"]))
	d := li(sc["data"])
	fb := func(i int) float64 { return float64(math.Float32frombits(uint32(d[i].(int64)))) }
	for i := 0; i < len(d); {
		t, n := fb(i), in(d[i+1])
		i += 2
		for ; n > 0; n-- {
			x := in(d[i])
			k.st[x] = append(k.st[x], skey{t, fb(i + 1), fb(i + 2), fb(i + 3), fb(i + 4)})
			i += 5
		}
	}
	dc := mm(cl["m_DenseClip"])
	k.dense, k.dn, k.frames, k.rate, k.beg = li(dc["m_SampleArray"]), in(dc["m_CurveCount"]), in(dc["m_FrameCount"]), fl(dc["m_SampleRate"]), fl(dc["m_BeginTime"])
	k.cons = li(mm(cl["m_ConstantClip"])["data"])
	t0, t1 := fl(mc["m_StartTime"]), fl(mc["m_StopTime"])
	L := max(t1-t0, 1e-3)
	fps := 30.0
	if L >= 60 {
		fps = 20
	}
	N := max(2, int(math.RoundToEven(L*fps))+1)
	ts := make([]float64, N)
	for i := range ts {
		ts[i] = t0 + (t1-t0)*float64(i)/float64(N-1)
	}
	tr := []any{}
	var late []any
	type grp struct {
		path, base, script string
		cid                int
		ch                 map[byte]int
	}
	var gs []*grp
	smp := func(i, n int) [][]float64 {
		a := make([][]float64, N)
		for j, t := range ts {
			for q := 0; q < n; q++ {
				a[j] = append(a[j], k.at(i+q, t))
			}
		}
		return a
	}
	add := func(kind, path string, a [][]float64, eps float64, extra any) []any {
		ks := reduce(a, eps)
		var T, V []float32
		for _, j := range ks {
			T = append(T, float32(ts[j]-t0))
			for _, x := range a[j] {
				V = append(V, float32(x))
			}
		}
		return []any{kind, path, c.wr(T), c.wr(V), len(ks), extra}
	}
	flip := func(a [][]float64) {
		for i := 1; i < N; i++ {
			s := 0.0
			for q := 0; q < 4; q++ {
				s += a[i][q] * a[i-1][q]
			}
			if s < 0 {
				for q := range a[i] {
					a[i][q] *= -1
				}
			}
		}
	}
	bc := mm(y["m_ClipBindingConstant"])
	ci := 0
	var R, P, S []any
	for _, b := range li(bc["genericBindings"]) {
		b := mm(b)
		path, ok := c.crc[uint32(b["path"].(int64))]
		if !ok {
			path = fmt.Sprintf("path_%d", b["path"])
		}
		attr, cid := uint32(b["attribute"].(int64)), in(b["classID"])
		if cid == 4 {
			switch attr {
			case 1, 3:
				a := smp(ci, 3)
				ci += 3
				if attr == 3 {
					S = append(S, add("s", path, a, .0008, nil))
				} else {
					for _, x := range a {
						x[2] = -x[2]
					}
					P = append(P, add("p", path, a, .0008, nil))
				}
			case 2:
				a := smp(ci, 4)
				ci += 4
				for _, x := range a {
					x[0], x[1] = -x[0], -x[1]
					n := max(math.Sqrt(x[0]*x[0]+x[1]*x[1]+x[2]*x[2]+x[3]*x[3]), 1e-9)
					for q := range x {
						x[q] /= n
					}
				}
				flip(a)
				R = append(R, add("r", path, a, .0006, nil))
			case 4:
				a := smp(ci, 3)
				ci += 3
				for i, e := range a {
					h := math.Pi / 360
					sx, cx := math.Sincos(e[0] * h)
					sy, cy := math.Sincos(e[1] * h)
					sz, cz := math.Sincos(e[2] * h)
					a[i] = []float64{-(cy*sx*cz + sy*cx*sz), -(sy*cx*cz - cy*sx*sz), cy*cx*sz - sy*sx*cz, cy*cx*cz + sy*sx*sz}
				}
				flip(a)
				R = append(R, add("r", path, a, .0006, nil))
			}
			continue
		}
		if in(b["isPPtrCurve"]) == 1 {
			mp := li(bc["pptrCurveMapping"])
			T, V := []float64{}, []any{}
			for _, q := range k.st[ci] {
				t := q.t - t0
				if q.t < -1e30 {
					t = 0
				} else if q.t > 1e30 {
					continue
				}
				s := c.sprite(pp(mp[int(q.v)]))
				if len(T) > 0 && T[len(T)-1] == t {
					V[len(V)-1] = s
					continue
				}
				T, V = append(T, t), append(V, s)
			}
			late = append(late, []any{"sp", path, T, V, 0, nil})
			ci++
			continue
		}
		n := propName(attr, in(b["customType"]))
		if n[0] == '?' {
			c.warn("clip %s: unknown property %s", name, n)
			ci++
			continue
		}
		sc := ""
		if s := pp(b["script"]).o; s != nil {
			sc = st(s.read()["m_ClassName"])
		}
		base, ch := n, byte(0)
		if i := strings.LastIndexByte(n, '.'); i > 0 && len(n)-i == 2 {
			base, ch = n[:i], n[i+1]
		}
		if base == "material._Blending" {
			ch = 0
		}
		var g *grp
		for _, x := range gs {
			if x.path == path && x.base == base && x.cid == cid && x.script == sc {
				g = x
			}
		}
		if g == nil {
			g = &grp{path, base, sc, cid, map[byte]int{}}
			gs = append(gs, g)
		}
		g.ch[ch] = ci
		ci++
	}
	tr = append(append(append(tr, R...), P...), S...)
	for _, g := range gs {
		if i, ok := g.ch[0]; ok {
			tr = append(tr, add("f", g.path, smp(i, 1), .002, []any{g.base, g.cid, g.script}))
			continue
		}
		a := make([][]float64, N)
		for j := range a {
			a[j] = []float64{1, 1, 1, 1}
		}
		has := ""
		for q, h := range "rgba" {
			if i, ok := g.ch[byte(h)]; ok {
				has += string(h)
				for j, t := range ts {
					a[j][q] = k.at(i, t)
				}
			}
		}
		tr = append(tr, add("c", g.path, a, .003, []any{g.base, g.cid, g.script, has}))
	}
	tr = append(tr, late...)
	ev := []any{}
	for _, e := range li(y["m_Events"]) {
		e := mm(e)
		ev = append(ev, []any{fl(e["time"]) - t0, e["functionName"], e["floatParameter"], e["intParameter"]})
	}
	c.clip[name] = M{"len": L, "loop": mc["m_LoopTime"], "tr": tr, "ev": ev}
	return name
}

// reduce keeps only the samples that straight lines cannot reproduce
func reduce(a [][]float64, eps float64) []int {
	N := len(a)
	mx := 0.0
	for q := range a[0] {
		lo, hi := a[0][q], a[0][q]
		for _, x := range a {
			lo, hi = min(lo, x[q]), max(hi, x[q])
		}
		mx = max(mx, hi-lo)
	}
	if mx < eps {
		return []int{0}
	}
	keep := []int{0}
	for i := 0; i < N-1; {
		j := i + 1
		for j+1 < N && j-i < 40 {
			bad := false
			for m := i; m < j+2 && !bad; m++ {
				u := float64(m-i) / float64(j+1-i)
				for q := range a[i] {
					if math.Abs(a[i][q]+(a[j+1][q]-a[i][q])*u-a[m][q]) > eps {
						bad = true
						break
					}
				}
			}
			if bad {
				break
			}
			j++
		}
		keep = append(keep, j)
		i = j
	}
	return keep
}

func (c *conv) controller(p ptr) any {
	if p.o == nil {
		return nil
	}
	y := p.o.read()
	name := st(y["m_Name"])
	if _, ok := c.ctrl[name]; ok {
		return name
	}
	c.ctrl[name] = nil
	tos := map[int64]string{}
	for _, e := range li(y["m_TOS"]) {
		tos[mm(e)["first"].(int64)] = st(mm(e)["second"])
	}
	k := mm(y["m_Controller"])
	ls := []any{}
	clips := li(y["m_AnimationClips"])
	for _, l := range li(k["m_LayerArray"]) {
		l := dat(l)
		sm := dat(li(k["m_StateMachineArray"])[in(l["m_StateMachineIndex"])])
		if len(li(sm["m_AnyStateTransitionConstantArray"])) > 0 {
			c.warn("controller %s: any-state transitions are not used", name)
		}
		sts := []any{}
		for i, s := range li(sm["m_StateConstantArray"]) {
			s := dat(s)
			tr := []any{}
			for _, t := range li(s["m_TransitionConstantArray"]) {
				t := dat(t)
				ex := any(int64(-1))
				if in(t["m_HasExitTime"]) != 0 {
					ex = t["m_ExitTime"]
				}
				cond := []any{}
				for _, q := range li(t["m_ConditionConstantArray"]) {
					q := dat(q)
					cond = append(cond, []any{tos[q["m_EventID"].(int64)], q["m_ConditionMode"]})
				}
				to := in(t["m_DestinationState"])
				if to >= len(li(sm["m_StateConstantArray"])) {
					continue
				}
				tr = append(tr, M{"to": to + 1, "exit": ex, "dur": t["m_TransitionDuration"], "fixed": t["m_HasFixedDuration"], "cond": cond})
			}
			var cl any
			if bt := li(s["m_BlendTreeConstantArray"]); len(bt) > 0 {
				if ns := li(dat(bt[0])["m_NodeArray"]); len(ns) > 0 {
					if id := dat(ns[0])["m_ClipID"].(int64); id < int64(len(clips)) {
						cl = c.clipOf(pp(clips[id]))
					}
				}
			}
			sts = append(sts, M{"id": i + 1, "name": tos[s["m_NameID"].(int64)], "clip": cl, "speed": s["m_Speed"], "tr": tr})
		}
		ls = append(ls, M{"st": sts, "d": in(sm["m_DefaultState"]) + 1, "add": l["(int&)m_LayerBlendingMode"], "w": l["m_DefaultWeight"]})
	}
	c.ctrl[name] = ls
	return name
}
