package main

/*
#cgo CFLAGS: -O3
#cgo LDFLAGS: -ltheoraenc -ltheoradec -lvorbisenc -lvorbis -logg -lavformat -lavcodec -lavutil -lm
#cgo CXXFLAGS: -O3 -std=c++17
#include <stdlib.h>
#include "codec.h"
*/
import "C"

import (
	"errors"
	"runtime"
	"sync"
	"unsafe"
)

func u8p(b []byte) *C.uint8_t { return (*C.uint8_t)(unsafe.Pointer(&b[0])) }

func initCodecs() { C.cv_init() }

// parallel runs f(0..n-1) on every core
func parallel(n int, f func(int)) {
	var wg sync.WaitGroup
	ch := make(chan int)
	for k := 0; k < runtime.NumCPU(); k++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for i := range ch {
				f(i)
			}
		}()
	}
	for i := 0; i < n; i++ {
		ch <- i
	}
	close(ch)
	wg.Wait()
}

func astc(src []byte, w, h, bw, bh int) []byte {
	out := make([]byte, w*h*4)
	C.cv_astc(u8p(src), C.long(w), C.long(h), C.int(bw), C.int(bh), u8p(out))
	return out
}
func flipRows(p []byte, w, h int) { C.cv_flip(u8p(p), C.int(w), C.int(h)) }
func fixAlpha(p []byte, w, h int) { C.cv_fix_alpha(u8p(p), C.int(w), C.int(h)) }
func halve(p []byte, w, h int) ([]byte, int, int) {
	W, H := max(1, w/2), max(1, h/2)
	o := make([]byte, W*H*4)
	C.cv_half(u8p(p), C.int(w), C.int(h), u8p(o))
	return o, W, H
}
func bc7(p []byte, w, h int) []byte {
	bw, bh := (w+3)/4, (h+3)/4
	out := make([]byte, bw*bh*16)
	C.cv_bc7(u8p(p), C.int(w), C.int(h), 0, C.int(bh), u8p(out))
	return out
}
func decodeFSB(data []byte, quality, ch, rate, samples int, crc uint32) ([]float32, error) {
	out := make([]float32, samples*ch)
	n := C.cv_fsb(u8p(data), C.size_t(len(data)), C.int(quality), C.int(ch), C.int(rate), (*C.float)(unsafe.Pointer(&out[0])), C.long(samples), C.uint32_t(crc))
	if n <= 0 {
		return nil, errors.New("cannot decode the sound")
	}
	return out[:int(n)*ch], nil
}
func oggEncode(lr []float32, rate int) []byte {
	var n C.size_t
	p := C.cv_ogg((*C.float)(unsafe.Pointer(&lr[0])), C.long(len(lr)/2), C.int(rate), 0.5, &n)
	if p == nil {
		panic("cannot encode the sound")
	}
	defer C.free(unsafe.Pointer(p))
	return C.GoBytes(unsafe.Pointer(p), C.int(n))
}
func videoEncode(mp4 []byte, progress *int32) ([]byte, error) {
	var n C.size_t
	e := (*C.char)(C.calloc(1, 256))
	defer C.free(unsafe.Pointer(e))
	p := C.cv_video(u8p(mp4), C.size_t(len(mp4)), &n, (*C.int)(unsafe.Pointer(progress)), e)
	if p == nil {
		return nil, errors.New(C.GoString(e))
	}
	defer C.free(unsafe.Pointer(p))
	return C.GoBytes(unsafe.Pointer(p), C.int(n)), nil
}
