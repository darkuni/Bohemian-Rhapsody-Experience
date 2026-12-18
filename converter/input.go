package main

// Finds the original app's files inside an .xapk, or an .apk plus its .obb.

import (
	"archive/zip"
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

type app struct {
	files map[string]*zip.File // path under assets/
}

func (a *app) addZip(r io.ReaderAt, n int64, depth int) error {
	z, e := zip.NewReader(r, n)
	if e != nil {
		return e
	}
	for _, f := range z.File {
		l := strings.ToLower(f.Name)
		if depth < 2 && (strings.HasSuffix(l, ".apk") || strings.HasSuffix(l, ".obb")) {
			b, e := readZip(f)
			if e != nil {
				return e
			}
			if e = a.addZip(bytes.NewReader(b), int64(len(b)), depth+1); e != nil {
				return e
			}
		} else if strings.HasPrefix(f.Name, "assets/") {
			a.files[f.Name[7:]] = f
		}
	}
	return nil
}
func readZip(f *zip.File) ([]byte, error) {
	r, e := f.Open()
	if e != nil {
		return nil, e
	}
	defer r.Close()
	b := bytes.NewBuffer(make([]byte, 0, f.UncompressedSize64))
	_, e = io.Copy(b, r)
	return b.Bytes(), e
}

// get returns an asset file, joining the .split0, .split1 ... pieces Unity makes for Android
func (a *app) get(name string) []byte {
	if f := a.files[name]; f != nil {
		b, e := readZip(f)
		if e != nil {
			panic(fmt.Sprintf("%s is damaged: %v", name, e))
		}
		return b
	}
	var out []byte
	for i := 0; ; i++ {
		f := a.files[fmt.Sprintf("%s.split%d", name, i)]
		if f == nil {
			return out
		}
		b, e := readZip(f)
		if e != nil {
			panic(fmt.Sprintf("%s is damaged: %v", name, e))
		}
		out = append(out, b...)
	}
}

const dataDir = "bin/Data/"

func (a *app) library() *library {
	seen := map[string]bool{}
	var names []string
	for n := range a.files {
		if !strings.HasPrefix(n, dataDir) {
			continue
		}
		n = n[len(dataDir):]
		if i := strings.Index(n, ".split"); i > 0 {
			n = n[:i]
		}
		if !strings.Contains(n, "/") && !seen[n] {
			seen[n] = true
			names = append(names, n)
		}
	}
	sort.Strings(names)
	cache := map[string][]byte{}
	return &library{files: map[string]*sfile{}, names: names, get: func(n string) []byte {
		if !strings.HasSuffix(n, ".resource") {
			return a.get(dataDir + n)
		}
		if cache[n] == nil {
			cache[n] = a.get(dataDir + n)
		}
		return cache[n]
	}}
}

// fingerprint identifies the app version by the files that matter
func (a *app) fingerprint() string {
	h := sha256.New()
	for _, n := range []string{dataDir + "level0", dataDir + "level1", dataDir + "sharedassets1.assets", dataDir + "sharedassets1.resource"} {
		h.Write(a.get(n))
	}
	return hex.EncodeToString(h.Sum(nil))[:16]
}

// openApp loads the given files; with none given it looks beside the program
func openApp(args []string, dir string) (*app, []string, error) {
	var use []string
	for _, p := range args {
		if s, e := os.Stat(p); e == nil && s.IsDir() {
			use = append(use, candidates(p)...)
		} else {
			use = append(use, p)
		}
	}
	if len(args) == 0 {
		use = candidates(dir)
	}
	if len(use) == 0 {
		return nil, nil, fmt.Errorf("No app file found.\n\nPut your copy of the original app here, then run this again:\n  - the .xapk file, or\n  - the .apk file together with its .obb file")
	}
	a := &app{files: map[string]*zip.File{}}
	for _, p := range use {
		b, e := os.ReadFile(p)
		if e != nil {
			return nil, use, fmt.Errorf("Can't read %s: %v", p, e)
		}
		if e := a.addZip(bytes.NewReader(b), int64(len(b)), 0); e != nil {
			return nil, use, fmt.Errorf("%s is not a usable .xapk, .apk or .obb file (%v)", filepath.Base(p), e)
		}
	}
	has := func(n string) bool { return a.files[n] != nil || a.files[n+".split0"] != nil }
	if !has(dataDir+"globalgamemanagers") && !has(dataDir+"level1") {
		return nil, use, fmt.Errorf("That isn't The Bohemian Rhapsody Experience: none of its files are in there.")
	}
	if !has(dataDir+"level1") || !has("FreddieGram.mp4") {
		return nil, use, fmt.Errorf("The app's big data file is missing.\n\nThe .apk alone is only the small half (about 35 MB). You also need its .obb file\n(about 140 MB), or an .xapk, which has both inside.")
	}
	return a, use, nil
}

// candidates picks the app files in a folder: an .xapk if there is one, otherwise .apk and .obb
func candidates(dir string) []string {
	var x, o []string
	ents, _ := os.ReadDir(dir)
	for _, e := range ents {
		l := strings.ToLower(e.Name())
		p := filepath.Join(dir, e.Name())
		switch {
		case strings.HasSuffix(l, ".xapk"):
			x = append(x, p)
		case strings.HasSuffix(l, ".apk"), strings.HasSuffix(l, ".obb"):
			o = append(o, p)
		}
	}
	for _, p := range x {
		if probe(p) {
			return []string{p}
		}
	}
	var r []string
	for _, p := range o {
		if probe(p) {
			r = append(r, p)
		}
	}
	return r
}

// probe checks quickly whether a zip could hold this app
func probe(p string) bool {
	z, e := zip.OpenReader(p)
	if e != nil {
		return false
	}
	defer z.Close()
	for _, f := range z.File {
		if strings.HasPrefix(f.Name, "assets/"+dataDir) || strings.Contains(strings.ToLower(f.Name), "bohemianrhapsody") {
			return true
		}
	}
	return false
}
