package main

// Converts your own copy of The Bohemian Rhapsody Experience (2016 Android app) into the
// data pack that the BoRhapVR player loads. Nothing of the original app is included here.

import (
	"bufio"
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"runtime/debug"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

var version = "dev" // set by build.sh from $VERSION
const outName = "BoRhapVR-data.pck"
const known = "ceec01597bcaa46a" // app version 1.0, build 15

var videos = [][2]string{{"Act4-BackgroundTile", "Act4-BackgroundTile"}, {"Act4 Final Panel", "Act4_Final_Panel"}, {"FreddieGram", "FreddieGram"}}

func main() {
	out := flag.String("o", "", "where to write "+outName+" (default: beside this program)")
	quiet := flag.Bool("no-wait", false, "don't wait for Enter at the end")
	dump := flag.String("dump", "", "also write scene.json and geo.bin to this folder (for developers)")
	flag.Usage = func() {
		fmt.Println("usage: bhe-converter [options] [app.xapk | app.apk main.obb | folder]")
		flag.PrintDefaults()
	}
	flag.Parse()
	fmt.Printf("Bohemian Rhapsody Experience converter %s\n\n", version)
	code := 0
	if e := run(flag.Args(), *out, *dump); e != nil {
		fmt.Printf("\n%v\n", e)
		code = 1
	}
	if !*quiet && (runtime.GOOS == "windows" || code != 0 && isTerminal()) {
		fmt.Print("\nPress Enter to close.")
		bufio.NewReader(os.Stdin).ReadString('\n')
	}
	os.Exit(code)
}
func isTerminal() bool {
	s, e := os.Stdin.Stat()
	return e == nil && s.Mode()&os.ModeCharDevice != 0
}

func step(n int, text string) { fmt.Printf("[%d/5] %s\n", n, text) }

func run(args []string, out, dump string) (err error) {
	defer func() {
		if e := recover(); e != nil {
			err = fmt.Errorf("Something went wrong: %v", e)
			if os.Getenv("BHE_DEBUG") != "" {
				debug.PrintStack()
			}
		}
	}()
	dbg = os.Getenv("BHE_DEBUG") != ""
	start := time.Now()
	exe, _ := os.Executable()
	dir := filepath.Dir(exe)
	if home, _ := os.UserHomeDir(); out == "" && runtime.GOOS == "darwin" && home != "" {
		// macOS may run a downloaded app from a hidden copy, so it can't rely on files beside it
		d := filepath.Join(home, "Library", "Application Support", "BoRhapVR")
		os.MkdirAll(d, 0o755)
		out = filepath.Join(d, outName)
	} else if out == "" {
		out = filepath.Join(dir, outName)
	} else if s, e := os.Stat(out); e == nil && s.IsDir() {
		out = filepath.Join(out, outName)
	}
	loadSchema()
	initCodecs()

	step(1, "Opening the app")
	a, used, e := openApp(args, dir)
	if e != nil {
		return e
	}
	for _, u := range used {
		fmt.Println("      " + filepath.Base(u))
	}
	if fp := a.fingerprint(); fp != known {
		fmt.Printf("      Note: this isn't the version the converter was made for (1.0, build 15).\n      Trying anyway. Fingerprint %s\n", fp)
	}
	tmp := out + ".part"
	pk, e := newPack(tmp)
	if e != nil {
		return fmt.Errorf("Can't write to %s: %v", filepath.Dir(out), e)
	}
	defer func() {
		if err != nil {
			pk.f.Close()
			os.Remove(tmp)
		}
	}()

	step(2, "Rebuilding the scene and animations")
	lib := a.library()
	c := &conv{lib: lib, warn: func(f string, v ...any) {
		if dbg {
			fmt.Printf("      "+f+"\n", v...)
		}
	}}
	scene := c.run("level1")
	js, e := json.Marshal(scene)
	if e != nil {
		return e
	}
	pk.add("data/scene.json", js)
	pk.add("data/geo.bin", c.geo.Bytes())
	if dump != "" {
		os.MkdirAll(dump, 0o755)
		os.WriteFile(filepath.Join(dump, "scene.json"), js, 0o644)
		os.WriteFile(filepath.Join(dump, "geo.bin"), c.geo.Bytes(), 0o644)
	}

	step(3, "Converting the artwork")
	for _, o := range c.texOrd {
		o.read() // decoded up front: the reader isn't meant for several cores at once
	}
	var done int32
	var fail atomic.Value
	guard := func(f func()) {
		defer func() {
			if e := recover(); e != nil {
				fail.Store(fmt.Sprint(e))
			}
		}()
		f()
	}
	var flat []*object
	for _, o := range c.texOrd {
		if o.kind() == "Texture2D" && in(o.read()["m_Width"]) > 0 {
			flat = append(flat, o)
		}
	}
	type cube struct{ name, asset string }
	cubes := []cube{{"act1", "Enosis_Act1_MASTER_Final"}, {"act2", "act2_new1"}, {"act5", "act5_skybox"}}
	total := len(flat) + 18 + len(introCards)
	bar := func() { n := atomic.AddInt32(&done, 1); fmt.Printf("\r      %d of %d ", n, total) }
	var cubeObj [3]*object
	for i, q := range cubes {
		cubeObj[i] = lib.find("Cubemap", q.asset)
	}
	parallel(len(flat)+18, func(i int) {
		guard(func() {
			if i >= len(flat) {
				i -= len(flat)
				p, w, h := pixels(cubeObj[i/6], i%6)
				pk.add(fmt.Sprintf("cube/%s_%d.png", cubes[i/6].name, i%6), pngBytes(p, w, h))
			} else {
				p, w, h := pixels(flat[i], 0)
				pk.add("tex/"+c.tex[flat[i]]+".ctex", ctex(p, w, h, true))
			}
			bar()
		})
	})
	for _, k := range introCards {
		pk.add("intro/"+k[0]+".ctex", lib.card(k[1]))
		bar()
	}
	fmt.Println()
	if f := fail.Load(); f != nil {
		return fmt.Errorf("Something went wrong with the artwork: %v", f)
	}

	step(4, "Converting the sound")
	p1, _, rate := lib.sound("output_1-2")
	p2, _, _ := lib.sound("output_3-4")
	frames := min(len(p1), len(p2)) / 2
	src := func(ch, i int) float32 {
		if ch < 2 {
			return p1[i*2+ch]
		}
		return p2[i*2+ch-2]
	}
	done = 0
	parallel(len(stems), func(i int) {
		guard(func() {
			s := stems[i]
			lr := make([]float32, frames*2)
			for j := 0; j < frames; j++ {
				v := min(max(src(s.ch, j), -1), 1)
				lr[j*2], lr[j*2+1] = v*s.l, v*s.r
			}
			pk.add("media/"+s.name+".ogg", oggEncode(lr, rate))
			fmt.Printf("\r      %d of %d ", atomic.AddInt32(&done, 1), len(stems))
		})
	})
	fmt.Println()

	step(5, "Converting the videos")
	var prog [3]int32
	var wg sync.WaitGroup
	stop := make(chan bool)
	for i, v := range videos {
		wg.Add(1)
		go func() {
			defer wg.Done()
			guard(func() {
				b, e := videoEncode(a.get(v[0]+".mp4"), &prog[i])
				if e != nil {
					panic(v[0] + ": " + e.Error())
				}
				pk.add("media/"+v[1]+".ogv", b)
			})
		}()
	}
	go func() {
		for {
			select {
			case <-stop:
				return
			case <-time.After(500 * time.Millisecond):
				n := 0
				for i := range prog {
					n += int(atomic.LoadInt32(&prog[i]))
				}
				fmt.Printf("\r      %d%% ", min(n*100/3384, 99))
			}
		}
	}()
	wg.Wait()
	close(stop)
	fmt.Println("\r      100%")
	if f := fail.Load(); f != nil {
		return fmt.Errorf("Something went wrong: %v", f)
	}
	info, _ := json.Marshal(map[string]any{"converter": version, "format": 1})
	pk.add("data/info.json", info)
	if e := pk.close(); e != nil {
		return e
	}
	os.Remove(out)
	if e := os.Rename(tmp, out); e != nil {
		return e
	}
	s, _ := os.Stat(out)
	fmt.Printf("\nDone in %s. Wrote %s (%d MB).\n", time.Since(start).Round(time.Second), filepath.Base(out), s.Size()>>20)
	if runtime.GOOS == "darwin" && strings.HasSuffix(filepath.Dir(out), "Application Support/BoRhapVR") {
		fmt.Println("It's where the app looks for it. You can start the show now.")
	} else if !strings.EqualFold(filepath.Dir(out), dir) {
		fmt.Printf("It's in %s\nKeep it in the same folder as the BoRhapVR program.\n", filepath.Dir(out))
	} else {
		fmt.Println("You can start the show now.")
	}
	return nil
}
