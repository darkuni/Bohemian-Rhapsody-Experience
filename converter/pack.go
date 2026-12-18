package main

// Writes the data pack the player loads (Godot's .pck layout, directory at the end).

import (
	"crypto/md5"
	"encoding/binary"
	"os"
	"sort"
	"sync"
)

type pack struct {
	f   *os.File
	mu  sync.Mutex
	dir []entry
	pos int64
}
type entry struct {
	name   string
	off, n uint64
	sum    [16]byte
}

const packBase = 112

func newPack(path string) (*pack, error) {
	f, e := os.Create(path)
	if e != nil {
		return nil, e
	}
	_, e = f.Write(make([]byte, packBase))
	return &pack{f: f, pos: packBase}, e
}
func (p *pack) add(name string, b []byte) {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.dir = append(p.dir, entry{name, uint64(p.pos - packBase), uint64(len(b)), md5.Sum(b)})
	if _, e := p.f.Write(b); e != nil {
		panic(e)
	}
	p.pos += int64(len(b))
	if r := p.pos % 32; r != 0 {
		p.f.Write(make([]byte, 32-r))
		p.pos += 32 - r
	}
}
func (p *pack) close() error {
	sort.Slice(p.dir, func(i, j int) bool { return p.dir[i].name < p.dir[j].name })
	le := binary.LittleEndian
	b := le.AppendUint32(nil, uint32(len(p.dir)))
	for _, e := range p.dir {
		n := (len(e.name) + 3) &^ 3
		b = le.AppendUint32(b, uint32(n))
		b = append(b, e.name...)
		b = append(b, make([]byte, n-len(e.name))...)
		b = le.AppendUint64(le.AppendUint64(b, e.off), e.n)
		b = append(b, e.sum[:]...)
		b = le.AppendUint32(b, 0)
	}
	if _, e := p.f.Write(b); e != nil {
		return e
	}
	h := []byte("GDPC")
	for _, v := range []uint32{3, 4, 8, 0, 2} {
		h = le.AppendUint32(h, v)
	}
	h = le.AppendUint64(le.AppendUint64(h, packBase), uint64(p.pos))
	if _, e := p.f.WriteAt(h, 0); e != nil {
		return e
	}
	return p.f.Close()
}
