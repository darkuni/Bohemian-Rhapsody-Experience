package main

// Turns the original Unity scene into the plain data the player reads: scene.json + geo.bin.

import (
	"bytes"
	"encoding/binary"
	"fmt"
	"math"
	"regexp"
	"strings"
)

type conv struct {
	lib    *library
	scene  *sfile
	geo    bytes.Buffer
	tex    map[*object]string
	texOrd []*object
	mats   M
	mesh   M
	spr    M
	book   M
	clip   M
	ctrl   M
	pre    M
	texBy  map[string]*object
	crc    map[uint32]string
	warn   func(string, ...any)
}

func (c *conv) wr(v any) []int {
	o := c.geo.Len()
	binary.Write(&c.geo, binary.LittleEndian, v)
	n := c.geo.Len() - o
	for c.geo.Len()%4 != 0 {
		c.geo.WriteByte(0)
	}
	return []int{o, n}
}
func v3(p M) []float64 { return []float64{fl(p["x"]), fl(p["y"]), -fl(p["z"])} }
func qt(q M) []float64 {
	return []float64{-fl(q["x"]), -fl(q["y"]), fl(q["z"]), fl(q["w"])}
}

func raw(v any) []byte {
	if s, ok := v.(string); ok {
		return []byte(s)
	}
	return by(v)
}

var bad = regexp.MustCompile(`[^\w-]`)

func (c *conv) texture(p ptr) any {
	if p.o == nil {
		return nil
	}
	k := p.o.kind()
	if k != "Texture2D" && k != "Cubemap" {
		return nil
	}
	if n, ok := c.tex[p.o]; ok {
		return n
	}
	n := fmt.Sprintf("%s_%d", bad.ReplaceAllString(st(p.o.read()["m_Name"]), "_"), len(c.tex))
	c.tex[p.o] = n
	c.texOrd = append(c.texOrd, p.o)
	return n
}
func texSize(o *object) (float64, float64) {
	return fl(o.read()["m_Width"]), fl(o.read()["m_Height"])
}

var shaderName = regexp.MustCompile(`Shader\s+"([^"]+)"`)

func (c *conv) shader(p ptr) string {
	if p.o != nil {
		d := p.o.read()
		if m := shaderName.FindStringSubmatch(st(d["m_Script"])); m != nil {
			return m[1]
		}
		return st(d["m_Name"])
	}
	return fmt.Sprintf("builtin%d", p.id)
}
func key(o *object) string { return fmt.Sprintf("%s|%.6s.%d", st(o.read()["m_Name"]), o.f.name, o.id) }

func (c *conv) mat(p ptr) any {
	if p.o == nil {
		if p.id == 10754 || p.id == 10301 {
			return "sprite"
		}
		return nil
	}
	k := key(p.o)
	if _, ok := c.mats[k]; ok {
		return k
	}
	y := p.o.read()
	ps := mm(y["m_SavedProperties"])
	t, f, co := M{}, M{}, M{}
	m := M{"name": y["m_Name"], "shader": c.shader(pp(y["m_Shader"])), "q": y["m_CustomRenderQueue"], "tex": t, "f": f, "c": co}
	c.mats[k] = m
	for _, e := range li(ps["m_TexEnvs"]) {
		x := mm(mm(e)["second"])
		s, o := mm(x["m_Scale"]), mm(x["m_Offset"])
		t[st(mm(mm(e)["first"])["name"])] = []any{c.texture(pp(x["m_Texture"])), s["x"], s["y"], o["x"], o["y"]}
	}
	for _, e := range li(ps["m_Floats"]) {
		f[st(mm(mm(e)["first"])["name"])] = mm(e)["second"]
	}
	for _, e := range li(ps["m_Colors"]) {
		co[st(mm(mm(e)["first"])["name"])] = fs(mm(mm(e)["second"]), "rgba")
	}
	return k
}

type rawMesh struct {
	v, uv, col [][4]float64
	idx        []uint16
	sub        [][2]int
}

func readMesh(m M) rawMesh {
	var r rawMesh
	vd := mm(m["m_VertexData"])
	n := in(vd["m_VertexCount"])
	data := by(vd["m_DataSize"])
	ch := li(vd["m_Channels"])
	type chn struct{ s, o, f, d int }
	cs := make([]chn, len(ch))
	stride := map[int]int{}
	top := -1
	for i, x := range ch {
		x := mm(x)
		k := chn{in(x["stream"]), in(x["offset"]), in(x["format"]), in(x["dimension"]) & 15}
		cs[i] = k
		if k.d == 0 {
			continue
		}
		e := k.o + 4
		if k.f != 2 {
			e = k.o + k.d*map[int]int{0: 4, 1: 2, 11: 4}[k.f]
		}
		stride[k.s] = max(stride[k.s], e)
		top = max(top, k.s)
	}
	off := map[int]int{}
	o := 0
	for s := 0; s <= top; s++ {
		if stride[s] == 0 {
			continue
		}
		off[s] = o
		o = (o + n*stride[s] + 15) &^ 15
	}
	get := func(i int) [][4]float64 {
		if i >= len(cs) || cs[i].d == 0 {
			return nil
		}
		k := cs[i]
		out := make([][4]float64, n)
		for j := range out {
			p := off[k.s] + k.o + j*stride[k.s]
			d := k.d
			if k.f == 2 {
				d = 4
			}
			for q := 0; q < d && q < 4; q++ {
				switch k.f {
				case 0:
					out[j][q] = float64(math.Float32frombits(binary.LittleEndian.Uint32(data[p+q*4:])))
				case 1:
					out[j][q] = half(binary.LittleEndian.Uint16(data[p+q*2:]))
				case 2:
					out[j][q] = float64(data[p+q]) / 255
				}
			}
		}
		return out
	}
	r.v, r.col, r.uv = get(0), get(2), get(3)
	ib := by(m["m_IndexBuffer"])
	r.idx = make([]uint16, len(ib)/2)
	for i := range r.idx {
		r.idx[i] = binary.LittleEndian.Uint16(ib[i*2:])
	}
	for _, s := range li(m["m_SubMeshes"]) {
		r.sub = append(r.sub, [2]int{in(mm(s)["firstByte"]) / 2, in(mm(s)["indexCount"])})
	}
	return r
}
func half(h uint16) float64 {
	s, e, f := 1.0, int(h>>10)&31, float64(h&1023)
	if h>>15 == 1 {
		s = -1
	}
	if e == 0 {
		return s * f / 1024 * math.Pow(2, -14)
	}
	return s * (1 + f/1024) * math.Pow(2, float64(e-15))
}
func (c *conv) meshOf(p ptr, subs []any) any {
	if p.o == nil {
		if p.id != 0 {
			return fmt.Sprintf("builtin%d", p.id)
		}
		return nil
	}
	k := key(p.o)
	if len(subs) > 0 {
		k += fmt.Sprint(subs)
	}
	if _, ok := c.mesh[k]; ok {
		return k
	}
	y := p.o.read()
	r := readMesh(y)
	use := r.sub
	if len(subs) > 0 {
		use = nil
		for _, i := range subs {
			use = append(use, r.sub[in(i)])
		}
	}
	mp := make([]int32, len(r.v))
	tot := 0
	for _, s := range use {
		for _, i := range r.idx[s[0] : s[0]+s[1]] {
			mp[i] = 1
			tot++
		}
	}
	if tot == 0 {
		return nil
	}
	var used []int
	for i, u := range mp {
		mp[i] = -1
		if u == 1 {
			mp[i] = int32(len(used))
			used = append(used, i)
		}
	}
	var v, uv, col []float32
	lo, hi := []float64{1e30, 1e30, 1e30}, []float64{-1e30, -1e30, -1e30}
	for _, i := range used {
		q := r.v[i]
		q[2] = -q[2]
		for a := 0; a < 3; a++ {
			v = append(v, float32(q[a]))
			lo[a], hi[a] = min(lo[a], q[a]), max(hi[a], q[a])
		}
		if r.uv != nil {
			uv = append(uv, float32(r.uv[i][0]), float32(1-r.uv[i][1]))
		}
		if r.col != nil {
			for a := 0; a < 4; a++ {
				col = append(col, float32(r.col[i][a]))
			}
		}
	}
	m := M{"n": len(used), "v": c.wr(v), "aabb": [][]float64{lo, hi}}
	if uv != nil {
		m["uv"] = c.wr(uv)
	}
	if col != nil {
		m["col"] = c.wr(col)
	}
	var sub [][]int
	for _, s := range use {
		ix := make([]int32, s[1])
		for j := range ix {
			ix[j] = mp[r.idx[s[0]+j]]
		}
		sub = append(sub, c.wr(ix))
	}
	m["sub"] = sub
	if sk := li(y["m_Skin"]); len(sk) > 0 {
		var w []float32
		var b []int32
		for _, i := range used {
			for a := 0; a < 4; a++ {
				w = append(w, float32(fl(mm(sk[i])[fmt.Sprintf("weight[%d]", a)])))
				b = append(b, int32(in(mm(sk[i])[fmt.Sprintf("boneIndex[%d]", a)])))
			}
		}
		m["w"], m["b"] = c.wr(w), c.wr(b)
		bps := [][]float64{}
		for _, b := range li(y["m_BindPose"]) {
			q := []float64{}
			for i := 0; i < 3; i++ {
				for j := 0; j < 4; j++ {
					e := fl(mm(b)[fmt.Sprintf("e%d%d", i, j)])
					if (i == 2) != (j == 2) {
						e = -e
					}
					q = append(q, e)
				}
			}
			bps = append(bps, q)
		}
		m["bp"] = bps
	}
	c.mesh[k] = m
	return k
}
func (c *conv) sprite(p ptr) any {
	if p.o == nil || p.o.kind() != "Sprite" {
		return nil
	}
	k := key(p.o)
	if _, ok := c.spr[k]; ok {
		return k
	}
	y := p.o.read()
	rd := mm(y["m_RD"])
	t := pp(rd["texture"])
	w, h := texSize(t.o)
	ut := mm(rd["uvTransform"])
	ppu := fl(y["m_PixelsToUnits"])
	var v, uv []float32
	var ix []int32
	vs := li(rd["vertices"])
	for _, a := range vs {
		q := mm(mm(a)["pos"])
		v = append(v, float32(fl(q["x"])), float32(fl(q["y"])), 0)
		uv = append(uv, float32((fl(q["x"])*fl(ut["x"])+fl(ut["y"]))/w), float32(1-(fl(q["y"])*fl(ut["z"])+fl(ut["w"]))/h))
	}
	for _, i := range li(rd["indices"]) {
		ix = append(ix, int32(in(i)))
	}
	rc := mm(y["m_Rect"])
	c.spr[k] = M{"tex": c.texture(t), "n": len(vs), "v": c.wr(v), "uv": c.wr(uv), "i": c.wr(ix), "sz": []float64{fl(rc["width"]) / ppu, fl(rc["height"]) / ppu}}
	return k
}

// conv turns a script field into plain data
func (c *conv) field(v any, home *sfile) any {
	switch x := v.(type) {
	case ptr:
		if x.o == nil {
			if x.id == 10754 || x.id == 10301 {
				return M{"$m": "sprite"}
			}
			return nil
		}
		if x.o.f == home {
			return M{"$r": x.id}
		}
		switch x.o.kind() {
		case "Material":
			return M{"$m": c.mat(x)}
		case "Sprite":
			return M{"$s": c.sprite(x)}
		case "Texture2D", "Cubemap":
			return M{"$t": c.texture(x)}
		case "Shader":
			return M{"$sh": c.shader(x)}
		}
		if n := c.prefab(x.o); n != "" {
			return M{"$p": n}
		}
		return nil
	case M:
		has := func(ks string) bool {
			if len(x) != len(ks) {
				return false
			}
			for _, k := range ks {
				if _, ok := x[string(k)]; !ok {
					return false
				}
			}
			return true
		}
		if has("xyz") {
			return M{"$v": fs(x, "xyz")}
		}
		if has("rgba") {
			return M{"$c": fs(x, "rgba")}
		}
		r := M{}
		for k, e := range x {
			r[k] = c.field(e, home)
		}
		return r
	case []any:
		r := make([]any, len(x))
		for i, e := range x {
			r[i] = c.field(e, home)
		}
		return r
	case []byte:
		r := make([]int, len(x))
		for i, e := range x {
			r[i] = int(e)
		}
		return r
	case float32:
		if math.IsInf(float64(x), 0) || math.IsNaN(float64(x)) {
			return fmt.Sprint(x)
		}
	}
	return v
}
func (c *conv) prefab(o *object) string {
	g := o
	if o.kind() != "GameObject" {
		g = pp(o.read()["m_GameObject"]).o
		if g == nil {
			return ""
		}
	}
	tr := func(g *object) *object { return pp(mm(li(g.read()["m_Component"])[0])["second"]).o }
	t := tr(g)
	for p := pp(t.read()["m_Father"]).o; p != nil; p = pp(t.read()["m_Father"]).o {
		t = p
	}
	g = pp(t.read()["m_GameObject"]).o
	n := st(g.read()["m_Name"])
	if _, ok := c.pre[n]; !ok {
		c.pre[n] = nil
		var list []*object
		var walk func(t *object)
		walk = func(t *object) {
			list = append(list, t)
			for _, k := range li(t.read()["m_Children"]) {
				walk(pp(k).o)
			}
		}
		walk(t)
		c.hashPaths(list)
		c.pre[n] = c.graph(list, o.f)
	}
	return n
}

var skipScripts = map[string]bool{"GvrEye": true, "GvrHead": true, "GvrPostRender": true, "GvrPreRender": true, "GvrReticle": true, "GvrViewer": true, "StereoController": true, "SetGvrRenderScale": true, "GazeInputModule": true, "GvrAudioListener": true, "FPSCounter": true, "GAFBakedObjectsManager": true, "GAFTransform": true, "GAFMeshManager": true, "AtlasAsset": true}

func components(g *object) []*object {
	var r []*object
	for _, e := range li(g.read()["m_Component"]) {
		if p := pp(mm(e)["second"]); p.o != nil {
			r = append(r, p.o)
		}
	}
	return r
}
func (c *conv) graph(trs []*object, home *sfile) []M {
	out := []M{}
	for _, t := range trs {
		v := t.read()
		g := pp(v["m_GameObject"]).o
		gv := g.read()
		ch := []int64{}
		for _, k := range li(v["m_Children"]) {
			ch = append(ch, pp(k).id)
		}
		e := M{"id": g.id, "t": t.id, "name": gv["m_Name"], "on": gv["m_IsActive"], "p": v3(mm(v["m_LocalPosition"])), "q": qt(mm(v["m_LocalRotation"])), "s": fs(mm(v["m_LocalScale"]), "xyz"), "par": pp(v["m_Father"]).id, "ch": ch}
		if t.kind() == "RectTransform" {
			s := mm(v["m_SizeDelta"])
			e["rect"] = []any{s["x"], s["y"]}
		}
		cs := []M{}
		all := components(g)
		for _, o := range all {
			if k := c.component(o, all, home); k != nil {
				cs = append(cs, k)
			}
		}
		e["c"] = cs
		out = append(out, e)
	}
	return out
}
func (c *conv) component(o *object, all []*object, home *sfile) M {
	k := o.kind()
	switch k {
	case "", "MeshFilter":
		return nil
	}
	v := o.read()
	r := M{"id": o.id, "k": k, "on": int64(1)}
	if e, ok := v["m_Enabled"]; ok {
		r["on"] = e
	}
	switch k {
	case "MeshRenderer", "SkinnedMeshRenderer":
		ms := []any{}
		for _, m := range li(v["m_Materials"]) {
			ms = append(ms, c.mat(pp(m)))
		}
		r["mats"], r["ord"] = ms, v["m_SortingOrder"]
		if k == "SkinnedMeshRenderer" {
			r["mesh"] = c.meshOf(pp(v["m_Mesh"]), nil)
			b := []int64{}
			for _, x := range li(v["m_Bones"]) {
				b = append(b, pp(x).id)
			}
			r["bones"] = b
			break
		}
		for _, f := range all {
			if f.kind() == "MeshFilter" {
				sb := li(v["m_SubsetIndices"])
				m := c.meshOf(pp(f.read()["m_Mesh"]), sb)
				r["mesh"], r["static"] = m, 0
				if s, _ := m.(string); len(sb) > 0 && strings.Contains(s, "Combined") {
					r["static"] = 1
				}
			}
		}
	case "SpriteRenderer":
		r["sp"], r["c"], r["mat"], r["ord"] = c.sprite(pp(v["m_Sprite"])), fs(mm(v["m_Color"]), "rgba"), c.mat(pp(li(v["m_Materials"])[0])), v["m_SortingOrder"]
		r["flip"] = []any{in(v["m_FlipX"]), in(v["m_FlipY"])}
	case "Animator":
		r["ctrl"] = c.controller(pp(v["m_Controller"]))
	case "Camera":
		r["bg"] = fs(mm(v["m_BackGroundColor"]), "rgba")
	case "MonoBehaviour":
		if o.script == "" || skipScripts[o.script] {
			return nil
		}
		ns := st(pp(v["m_Script"]).o.read()["m_Namespace"])
		if strings.HasPrefix(ns, "UnityEngine") {
			if o.script != "Image" {
				return nil
			}
			r["k"], r["sp"], r["c"] = "Image", c.sprite(pp(v["m_Sprite"])), fs(mm(v["m_Color"]), "rgba")
			break
		}
		switch o.script {
		case "GAFBakedMovieClip", "GAFBakedAnimator":
			s := mm(v["m_Settings"])
			po := mm(s["m_PivotOffset"])
			r["k"], r["book"] = "Clip", c.gafBook(pp(v["m_GAFAsset"]).o, s)
			r["auto"], r["wrap"], r["po"] = s["m_PlayAutomatically"], s["m_WrapMode"], []any{po["x"], po["y"]}
		case "SkeletonAnimation":
			r["k"], r["book"], r["loop"], r["ts"] = "Spine", c.spineBook(pp(v["skeletonDataAsset"]).o, st(v["_animationName"])), v["loop"], v["timeScale"]
		default:
			r["k"] = o.script
			f := M{}
			for a, b := range v {
				if !strings.HasPrefix(a, "m_") || o.script == "MediaPlayer" || o.script == "HorseDemonGazeTrigger" && (a == "m_splineMove" || a == "m_renderer") {
					f[a] = c.field(b, home)
				}
			}
			r["f"] = f
		}
	}
	return r
}

func (c *conv) run(scene string) M {
	c.scene = c.lib.open(scene)
	c.tex, c.mats, c.mesh, c.spr, c.book, c.clip, c.ctrl, c.pre = map[*object]string{}, M{}, M{}, M{}, M{}, M{}, M{}, M{}
	c.texBy, c.crc = map[string]*object{}, map[uint32]string{}
	var trs []*object
	for _, o := range c.scene.list {
		if k := o.kind(); k == "Transform" || k == "RectTransform" {
			trs = append(trs, o)
		}
	}
	c.hashPaths(trs)
	gos := c.graph(trs, c.scene)
	out := M{"gos": gos}
	for _, o := range c.scene.list {
		if o.kind() == "RenderSettings" {
			out["sky"] = c.mat(pp(o.read()["m_SkyboxMaterial"]))
		}
	}
	// the hand-synced song timeline
	for _, f := range c.lib.all() {
		for _, o := range f.list {
			if o.kind() != "TextAsset" || st(o.read()["m_Name"]) != "Final Sync Adjust" {
				continue
			}
			r := &reader{b: raw(o.read()["m_Script"])}
			be, te := [][]any{}, [][]any{}
			for i := 0; i < 525; i++ {
				be = append(be, []any{math.Float64frombits(r.u64()), int32(r.u32())})
			}
			for i := 0; i < 40; i++ {
				te = append(te, []any{math.Float64frombits(r.u64()), int32(r.u32()), int32(r.u32())})
			}
			out["basic"], out["trig"], out["guitar"] = be, te, c.wr(r.bytes(21600*4))
		}
	}
	out["mats"], out["mesh"], out["spr"], out["book"], out["clip"], out["ctrl"], out["pre"] = c.mats, c.mesh, c.spr, c.book, c.clip, c.ctrl, c.pre
	return out
}
