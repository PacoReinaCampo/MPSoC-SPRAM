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

// Package peripheral_design models the SPRAM peripheral on TL.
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

// Input models tileLink UL A opcodes are 0 (PutFullData), 1 (PutPartialData) and 4 (Get).
type Input struct {
	Reset    bool
	AValid   bool
	ACorrupt bool
	DReady   bool
	AAddress uint32
	AData    uint32
	AOpcode  uint32
	AParam   uint32
	ASize    uint32
	ASource  uint32
	AMask    uint32
}

// Output contains the observed signals for a bus cycle.
type Output struct {
	AReady   bool
	DValid   bool
	DDenied  bool
	DCorrupt bool
	DData    uint32
	DOpcode  uint32
	DParam   uint32
	DSize    uint32
	DSource  uint32
	DSink    uint32
}

type busState struct {
	valid  bool
	denied bool
	get    bool
	data   uint32
	size   uint32
	source uint32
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

// Keep the D response stable until the initiator accepts it.
func busTick(m *Model, s *busState, i *Input, o *Output) {
	if i.Reset {
		return
	}
	o.AReady = !s.valid
	if s.valid {
		o.DValid = true
		if s.get {
			o.DOpcode = 1
		} else {
			o.DOpcode = 0
		}
		o.DSize = s.size
		o.DSource = s.source
		o.DDenied = s.denied
		o.DCorrupt = s.denied && s.get
		o.DData = s.data
		if i.DReady {
			s.valid = false
		}
	}
	if i.AValid && o.AReady {
		laneMask := lanes(uint64(i.AAddress), i.ASize)
		get := i.AOpcode == 4
		full := i.AOpcode == 0
		partial := i.AOpcode == 1
		var status Status = StatusAccessError
		s.data = 0
		if laneMask != 0 && i.AParam == 0 && !i.ACorrupt && i.AMask <= 15 && i.ASource < 1<<m.config.IDWidth && ((get || full) && i.AMask == laneMask || partial && i.AMask&^laneMask == 0) {
			if get {
				status = readWord(m, i.AAddress, laneMask, true, &s.data)
			} else {
				status = writeWord(m, i.AAddress, i.AMask, i.AData)
			}
		}
		s.valid = true
		s.denied = status != StatusOK
		s.get = get
		s.size = i.ASize
		s.source = i.ASource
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
	i.AValid = true
	i.AAddress = address
	if write {
		i.AOpcode = 0
	} else {
		i.AOpcode = 4
	}
	i.ASize = size
	i.AMask = mask
	i.AData = *value
	i.DReady = true
	accepted := false
	for cycle := uint32(0); cycle < m.config.Timeout; cycle++ {
		o := m.Tick(i)
		if accepted && o.DValid {
			if !write {
				*value = o.DData
			}
			if o.DDenied {
				return StatusAccessError
			}
			return StatusOK
		}
		if o.AReady {
			accepted = true
			i.AValid = false
		}
	}
	return StatusTimeout
}

const addressLimit = 1 << 32

// New validates the configuration and creates an independent model.
func New(c Config) (*Model, error) {
	m := &Model{config: c}
	if c.BaseAddr%4 != 0 || c.IDWidth < 1 || c.IDWidth > 16 || c.Timeout == 0 ||
		!coreInit(m) || uint64(c.BaseAddr)+m.window > addressLimit {
		return nil, fmt.Errorf("invalid SPRAM/TL configuration")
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
