// Copyright (c) 2020-2024 by the author(s)                                      //
//                                                                               //
// Permission is hereby granted, free of charge, to any person obtaining a copy  //
// of this software and associated documentation files (the "Software"), to deal //
// in the Software without restriction, including without limitation the rights  //
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell     //
// copies of the Software, and to permit persons to whom the Software is         //
// furnished to do so, subject to the following conditions:                      //
//                                                                               //
// The above copyright notice and this permission notice shall be included in    //
// all copies or substantial portions of the Software.                           //
//                                                                               //
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR    //
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,      //
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE   //
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER        //
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, //
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN     //
// THE SOFTWARE.                                                                 //
//                                                                               //
// ============================================================================= //
// Author(s):                                                                    //
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>                           //
//                                                                               //
///////////////////////////////////////////////////////////////////////////////////

// Package peripheral_design models the SPRAM peripheral on AXI4.
package peripheral_design

import "fmt"

// Status is the result of an MMIO or blocking bus transaction.
type Status uint32

const (
	StatusOK          = 0
	StatusAccessError = 2
	StatusDecodeError = 3
	StatusTimeout     = 4
)

// Config controls the address window, bus timing, and peripheral capacity.
type Config struct {
	BaseAddr      uint32
	WaitStates    uint32
	IDWidth       uint32
	Timeout       uint32
	WordAddressed bool
	DepthWords    int
	Ports         int
}

// Input models aXI4 accepts independent AW, W and AR handshakes and retains stalled responses.
type Input struct {
	Reset   bool
	AWValid bool
	AWLock  bool
	WValid  bool
	WLast   bool
	BReady  bool
	ARValid bool
	ARLock  bool
	RReady  bool
	AWAddr  uint32
	ARAddr  uint32
	WData   uint32
	AWID    uint32
	AWLen   uint32
	AWSize  uint32
	AWBurst uint32
	WStrb   uint32
	ARID    uint32
	ARLen   uint32
	ARSize  uint32
	ARBurst uint32
}

// Output contains the observed signals for a bus cycle.
type Output struct {
	AWReady bool
	WReady  bool
	BValid  bool
	ARReady bool
	RValid  bool
	RLast   bool
	RData   uint32
	BID     uint32
	BResp   uint32
	RID     uint32
	RResp   uint32
}

type axiBurst struct {
	active  bool
	valid   bool
	address uint32
	count   uint32
	index   uint32
	size    uint32
	kind    uint32
	id      uint32
	error   Status
}

type busState struct {
	aw     axiBurst
	ar     axiBurst
	wbuf   bool
	last   bool
	bvalid bool
	rvalid bool
	rlast  bool
	strobe uint32
	bid    uint32
	rid    uint32
	bresp  Status
	rresp  Status
	wdata  uint32
	rdata  uint32
}

type coreState struct {
	words    []uint32
	deferred bool
	pending  bool
	offset   uint32
	mask     uint32
	data     uint32
}

// Model holds the peripheral and bus state.
type Model struct {
	config Config
	core   coreState
	ports  []busState
	cycle  uint64
	window uint64
}

// Expand four byte enables to the corresponding little-endian data lanes.
func byteMask(strobe uint32) uint32 {
	var mask uint32
	for lane := uint32(0); lane < 4; lane++ {
		if strobe&(1<<lane) != 0 {
			mask |= 0xff << (8 * lane)
		}
	}
	return mask
}

// Convert a naturally aligned size code into a nonzero byte-lane mask.
func lanes(address uint64, size uint32) uint32 {
	if size > 2 || address > 0xffffffff {
		return 0
	}
	var bytes uint32 = 1 << size
	if address&uint64(bytes-1) != 0 {
		return 0
	}
	return (1<<bytes - 1) << (address & 3)
}

// Allocate RAM once; bus reset preserves its contents.
func coreInit(m *Model) bool {
	c := m.config
	if c.DepthWords < 1 || c.DepthWords > 536870911 || c.Ports != 1 {
		return false
	}
	m.window = uint64(c.DepthWords) * 4
	if uint64(c.BaseAddr)+m.window > addressLimit {
		return false
	}
	m.core.words = make([]uint32, c.DepthWords)
	return true
}

func coreReset(m *Model) {
}

func coreRead(m *Model, offset uint32, strobe uint32, commit bool, value *uint32) Status {

	*value = m.core.words[offset/4]
	return StatusOK
}

// Apply only the enabled byte lanes, or defer the update for the shared RAM edge.
func coreWrite(m *Model, offset uint32, strobe uint32, data uint32) Status {
	c := &m.core
	mask := byteMask(strobe)
	if c.deferred {
		c.pending = true
		c.offset = offset
		c.mask = mask
		c.data = data
	} else {
		word := &c.words[offset/4]
		*word = *word&^mask | data&mask
	}
	return StatusOK
}

func coreBefore(m *Model, i *Input, o *Output) {

}

func coreAfter(m *Model, i *Input, o *Output) {

}

// Compute each address from the burst descriptor instead of buffering every beat.
func beatAddress(b *axiBurst, index uint32) uint64 {
	var stride uint64 = 0x1 << b.size
	next := uint64(b.address) + uint64(index)*stride
	if b.kind == 0 {
		return uint64(b.address)
	}
	if b.kind == 2 {
		span := uint64(b.count) * stride
		base := uint64(b.address) / span * span
		return base + (next-base)%span
	}
	return next
}

func startBurst(b *axiBurst, address uint32, length uint32, size uint32, kind uint32, id uint32, lock bool, width uint32) {
	b.active = true
	b.valid = false
	b.address = address
	if length < 256 {
		b.count = length + 1
	} else {
		b.count = 256
	}
	b.index = 0
	b.size = size
	b.kind = kind
	b.id = id
	b.error = StatusAccessError
	if lanes(uint64(address), size) == 0 || length > 255 || kind > 2 || lock || id >= 1<<width || kind == 0 && b.count > 16 || kind == 2 && b.count != 2 && b.count != 4 && b.count != 8 && b.count != 16 {
		return
	}
	for beat := uint32(0); beat < b.count; beat++ {
		a := beatAddress(b, beat)
		if a/4096 != uint64(address/4096) || (a+1<<size-1)/4096 != uint64(address/4096) {
			return
		}
	}
	b.error = StatusOK
	b.valid = true
}

// A one-beat elastic W buffer allows write data to arrive before its address.
func busTick(m *Model, s *busState, i *Input, o *Output) {
	if i.Reset {
		return
	}
	o.AWReady = !s.aw.active && !s.bvalid
	o.WReady = !s.wbuf && !s.bvalid
	o.ARReady = !s.ar.active && !s.rvalid
	o.BValid = s.bvalid
	o.RValid = s.rvalid
	if s.bvalid {
		o.BID = s.bid
		o.BResp = uint32(s.bresp)
		if i.BReady {
			s.bvalid = false
		}
	}
	if s.rvalid {
		o.RID = s.rid
		o.RData = s.rdata
		o.RResp = uint32(s.rresp)
		o.RLast = s.rlast
		if i.RReady {
			if s.rlast {
				s.ar.active = false
			}
			s.rvalid = false
		}
	}
	if i.AWValid && o.AWReady {
		startBurst(&s.aw, i.AWAddr, i.AWLen, i.AWSize, i.AWBurst, i.AWID, i.AWLock, m.config.IDWidth)
	}
	if i.ARValid && o.ARReady {
		startBurst(&s.ar, i.ARAddr, i.ARLen, i.ARSize, i.ARBurst, i.ARID, i.ARLock, m.config.IDWidth)
	}
	if i.WValid && o.WReady {
		s.wbuf = true
		s.wdata = i.WData
		s.strobe = i.WStrb
		s.last = i.WLast
	}
	if s.aw.active && s.wbuf {
		b := &s.aw
		final := b.index+1 == b.count
		var status Status = StatusOK
		// Keep processing valid beats after a prior per-beat error.
		if final != s.last {
			status = StatusAccessError
		} else if b.valid {
			address := uint32(beatAddress(b, b.index))
			laneMask := lanes(uint64(address), b.size)
			if s.strobe&^laneMask != 0 {
				status = StatusAccessError
			} else {
				status = Status(uint32(writeWord(m, address, s.strobe, s.wdata)))
			}
		}
		if uint32(status) > uint32(b.error) {
			b.error = status
		}
		b.index++
		s.wbuf = false
		if final || s.last {
			b.active = false
			s.bvalid = true
			s.bid = b.id
			s.bresp = b.error
		}
	} else if s.ar.active && !s.rvalid {
		b := &s.ar
		s.rdata = 0
		s.rresp = b.error
		if b.error == StatusOK {
			address := uint32(beatAddress(b, b.index))
			s.rresp = readWord(m, address, lanes(uint64(address), b.size), true, &s.rdata)
		}
		s.rvalid = true
		b.index++
		s.rlast = b.index == b.count
		s.rid = b.id
	}
}

// DefaultConfig returns the reference configuration for this model.
func DefaultConfig() Config {
	var options Config
	options.BaseAddr = 0
	options.IDWidth = 4
	options.Timeout = 32
	options.DepthWords = 256
	options.Ports = 1
	return options
}

// Keep unmapped addresses distinct from access errors for protocols with both codes.
func inWindow(m *Model, address uint32) bool {
	return address >= m.config.BaseAddr && uint64(address-m.config.BaseAddr) < m.window
}

func readWord(m *Model, address uint32, strobe uint32, commit bool, value *uint32) Status {
	*value = 0
	if !inWindow(m, address) {
		return StatusDecodeError
	}
	if strobe > 15 {
		return StatusAccessError
	}
	offset := (address - m.config.BaseAddr) &^ uint32(0x3)
	status := coreRead(m, offset, strobe, commit, value)
	*value &= byteMask(strobe)
	return status
}

func writeWord(m *Model, address uint32, strobe uint32, data uint32) Status {
	if !inWindow(m, address) {
		return StatusDecodeError
	}
	if strobe > 15 {
		return StatusAccessError
	}
	offset := (address - m.config.BaseAddr) &^ uint32(0x3)
	return coreWrite(m, offset, strobe, data)
}

// Cycle returns the number of completed model clocks.
func (m *Model) Cycle() uint64 {
	return m.cycle
}

// Tick samples the outputs for the current bus cycle and then advances one clock.
func (m *Model) Tick(i Input) Output {
	reset := i.Reset
	s := &m.ports[0]
	if reset {
		for k := range m.ports {
			m.ports[k] = busState{}
		}
		coreReset(m)
	}
	var o Output
	coreBefore(m, &i, &o)
	busTick(m, s, &i, &o)
	if !reset {
		coreAfter(m, &i, &o)
	}
	m.cycle++
	return o
}

func (m *Model) transfer(write bool, offset uint32, bytes uint32, value *uint32) Status {
	if m == nil || value == nil || bytes != 1 && bytes != 2 && bytes != 4 {
		return StatusAccessError
	}
	address := uint64(m.config.BaseAddr) + uint64(offset)
	var size uint32
	if bytes == 4 {
		size = 2
	} else {
		size = bytes - 1
	}
	mask := lanes(address, size)
	if mask == 0 || write && bytes < 4 && *value > 1<<(8*bytes)-1 {
		return StatusAccessError
	}
	shift := uint32(8 * (address & 3))
	var data uint32
	if write {
		data = *value << shift
	} else {
		data = 0
	}
	status := driveTransfer(m, write, uint32(address), size, mask, &data)
	if status == StatusOK && !write {
		*value = data & byteMask(mask) >> shift
	}
	return status
}

func driveTransfer(m *Model, write bool, address uint32, size uint32, mask uint32, value *uint32) Status {
	var i Input
	i.AWValid, i.WValid = write, write
	i.ARValid = !write
	i.AWAddr, i.ARAddr = address, address
	i.AWSize, i.ARSize = size, size
	i.AWBurst, i.ARBurst = 1, 1
	i.WLast = true
	i.WStrb = mask
	i.WData = *value
	i.BReady, i.RReady = true, true
	accepted := false
	for cycle := uint32(0); cycle < m.config.Timeout; cycle++ {
		o := m.Tick(i)
		if accepted && write && o.BValid {
			return Status(o.BResp)
		}
		if accepted && !write && o.RValid {
			*value = o.RData
			return Status(o.RResp)
		}
		i.AWValid = i.AWValid && !o.AWReady
		i.WValid = i.WValid && !o.WReady
		i.ARValid = i.ARValid && !o.ARReady
		accepted = !i.AWValid && !i.WValid && !i.ARValid
	}
	return StatusTimeout
}

const addressLimit = 1 << 32

// New validates the configuration and creates an independent model.
func New(c Config) (*Model, error) {
	m := &Model{config: c}
	if c.BaseAddr%4 != 0 || c.IDWidth < 1 || c.IDWidth > 16 || c.Timeout == 0 ||
		!coreInit(m) || uint64(c.BaseAddr)+m.window > addressLimit {
		return nil, fmt.Errorf("invalid SPRAM/AXI4 configuration")
	}
	m.ports = make([]busState, c.Ports)
	coreReset(m)
	return m, nil
}

// Read performs a blocking bus transfer at a byte offset from the base address.
// Drive the bus with Tick for cycle-level control. Read assumes an idle bus.
func (m *Model) Read(offset uint32, bytes uint32) (uint32, Status) {
	var value uint32
	status := m.transfer(false, offset, bytes, &value)
	return value, status
}

// Write performs a blocking bus transfer with right-justified data.
func (m *Model) Write(offset uint32, bytes uint32, value uint32) Status {
	return m.transfer(true, offset, bytes, &value)
}

// Peek inspects a full MMIO word without side effects or advancing the clock.
func (m *Model) Peek(address uint32) (uint32, Status) {
	var value uint32
	status := readWord(m, address, 15, false, &value)
	return value, status
}
