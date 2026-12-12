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

// Status is the result of an MMIO or blocking bus transaction.
pub type Status = u32;

pub const STATUS_OK: Status = 0;
pub const STATUS_ACCESS_ERROR: Status = 2;
pub const STATUS_DECODE_ERROR: Status = 3;
pub const STATUS_TIMEOUT: Status = 4;

// Config controls the address window, bus timing, and peripheral capacity.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Config {
    pub base_addr: u32,
    pub wait_states: u32,
    pub id_width: u32,
    pub timeout: u32,
    pub word_addressed: bool,
    pub depth_words: isize,
    pub ports: isize,
}

// Input contains input signals sampled on a bus cycle.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub struct Input {
    pub reset: bool,
    pub p_sel: bool,
    pub p_enable: bool,
    pub p_write: bool,
    pub p_addr: u32,
    pub pw_data: u32,
    pub p_strb: u32,
    pub p_prot: u32,
}

// Output contains the observed signals for a bus cycle.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub struct Output {
    pub p_ready: bool,
    pub p_slv_err: bool,
    pub pr_data: u32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
struct BusState {
    pending: bool,
    write: bool,
    addr: u32,
    data: u32,
    strobe: u32,
    prot: u32,
    wait: u32,
}

#[derive(Debug, Default)]
struct CoreState {
    words: Vec<u32>,
    deferred: bool,
    pending: bool,
    offset: u32,
    mask: u32,
    data: u32,
}

// Model holds the peripheral and bus state.
#[derive(Debug)]
pub struct Model {
    config: Config,
    core: CoreState,
    ports: Vec<BusState>,
    cycle: u64,
    window: u64,
}

// Expand four byte enables to the corresponding little-endian data lanes.
fn byte_mask(strobe: u32) -> u32 {
    let mut mask: u32 = 0;
    for lane in 0..4 {
        if strobe & 1 << lane != 0 {
            mask |= 0xff << 8 * lane;
        }
    }
    mask
}

// Convert a naturally aligned size code into a nonzero byte-lane mask.
fn lanes(address: u64, size: u32) -> u32 {
    if size > 2 || address > 0xffffffff {
        return 0;
    }
    let bytes: u32 = 1 << size;
    if address & (bytes - 1) as u64 != 0 {
        return 0;
    }
    (1 << bytes) - 1 << (address & 3)
}

fn core_read(m: &Model, offset: u32, _strobe: u32, _commit: bool, value: &mut u32) -> Status {
    *value = m.core.words[(offset / 4) as usize];
    STATUS_OK
}

// Apply only the enabled byte lanes, or defer the update for the shared RAM edge.
fn core_write(m: &mut Model, offset: u32, strobe: u32, data: u32) -> Status {
    let c = &mut m.core;
    let mask = byte_mask(strobe);
    if c.deferred {
        c.pending = true;
        c.offset = offset;
        c.mask = mask;
        c.data = data;
    } else {
        let word = &mut c.words[(offset / 4) as usize];
        *word = *word & !mask | data & mask;
    }
    STATUS_OK
}

// Latch SETUP and validate stable controls on the final ACCESS cycle.
fn bus_tick(m: &mut Model, s: &mut BusState, i: &Input, o: &mut Output) {
    if i.reset || !i.p_sel {
        s.pending = false;
        return;
    }
    if !i.p_enable {
        s.pending = true;
        s.write = i.p_write;
        s.addr = i.p_addr;
        s.data = i.pw_data;
        s.strobe = i.p_strb;
        s.prot = i.p_prot;
        s.wait = m.config.wait_states;
        return;
    }
    if s.pending && s.wait != 0 {
        s.wait -= 1;
        return;
    }
    o.p_ready = true;
    let mut status: Status = STATUS_ACCESS_ERROR;
    if s.pending
        && s.addr == i.p_addr
        && s.write == i.p_write
        && s.data == i.pw_data
        && s.strobe == i.p_strb
        && s.prot == i.p_prot
        && lanes(s.addr as u64, 2) != 0
    {
        if s.write {
            status = write_word(m, s.addr, s.strobe, s.data);
        } else if s.strobe == 0 {
            status = read_word(m, s.addr, 15, true, &mut o.pr_data);
        }
    }
    o.p_slv_err = status != STATUS_OK;
    s.pending = false;
}

// Keep unmapped addresses distinct from access errors for protocols with both codes.
fn in_window(m: &Model, address: u32) -> bool {
    address >= m.config.base_addr && ((address - m.config.base_addr) as u64) < m.window
}

fn read_word(m: &mut Model, address: u32, strobe: u32, commit: bool, value: &mut u32) -> Status {
    *value = 0;
    if !in_window(m, address) {
        return STATUS_DECODE_ERROR;
    }
    if strobe > 15 {
        return STATUS_ACCESS_ERROR;
    }
    let offset = address - m.config.base_addr & !0x3;
    let status = core_read(m, offset, strobe, commit, value);
    *value &= byte_mask(strobe);
    status
}

fn write_word(m: &mut Model, address: u32, strobe: u32, data: u32) -> Status {
    if !in_window(m, address) {
        return STATUS_DECODE_ERROR;
    }
    if strobe > 15 {
        return STATUS_ACCESS_ERROR;
    }
    let offset = address - m.config.base_addr & !0x3;
    core_write(m, offset, strobe, data)
}

fn drive_transfer(
    m: &mut Model,
    write: bool,
    address: u32,
    _size: u32,
    mask: u32,
    value: &mut u32,
) -> Status {
    let mut i: Input = Input::default();
    i.p_sel = true;
    i.p_addr = address & !0x3;
    i.p_write = write;
    i.pw_data = *value;
    if write {
        i.p_strb = mask;
    } else {
        i.p_strb = 0;
    }
    m.tick(i);
    i.p_enable = true;
    for _ in 0..m.config.timeout {
        let o = m.tick(i);
        if o.p_ready {
            if !write {
                *value = o.pr_data;
            }
            if o.p_slv_err {
                return STATUS_ACCESS_ERROR;
            }
            return STATUS_OK;
        }
    }
    STATUS_TIMEOUT
}

const ADDRESS_LIMIT: u64 = 4294967296;

impl Default for Config {
    fn default() -> Self {
        Self {
            base_addr: 0,
            wait_states: 0,
            id_width: 4,
            timeout: 32,
            word_addressed: false,
            depth_words: 256,
            ports: 1,
        }
    }
}

impl Model {
    /// Validates the configuration and initializes an independent cycle model.
    pub fn new(c: Config) -> Result<Self, &'static str> {
        if c.base_addr % 4 != 0 || !(1..=16).contains(&c.id_width) || c.timeout == 0 {
            return Err("invalid bus configuration");
        }
        if !(1..=536_870_911).contains(&c.depth_words) || c.ports != 1 { return Err("invalid RAM configuration"); }
        let window = c.depth_words as u64 * 4;
        if u64::from(c.base_addr) + window > ADDRESS_LIMIT {
            return Err("peripheral window exceeds the bus address space");
        }
        let model = Self {
            config: c,
            core: CoreState {
                words: vec![0; c.depth_words as usize],
                ..CoreState::default()
            },
            ports: vec![BusState::default(); c.ports as usize],
            cycle: 0,
            window,
        };
        Ok(model)
    }

    /// Samples the outputs for one bus cycle, then advances model state.
    pub fn tick(&mut self, input: Input) -> Output {
        if input.reset {
            self.ports.fill(BusState::default());
        }
        let mut state = self.ports[0];
        let mut out = Output::default();
        bus_tick(self, &mut state, &input, &mut out);
        self.ports[0] = state;
        self.cycle = self.cycle.wrapping_add(1);
        out
    }

    /// Returns the number of elapsed model clocks.
    pub fn cycle(&self) -> u64 {
        self.cycle
    }

    /// Reads a right-justified value through the bus at the supplied byte offset.
    pub fn read(&mut self, offset: u32, bytes: u32) -> (u32, Status) {
        let mut value = 0;
        let status = self.transfer(false, offset, bytes, &mut value);
        (value, status)
    }

    /// Writes a right-justified value through the bus at the supplied byte offset.
    pub fn write(&mut self, offset: u32, bytes: u32, mut value: u32) -> Status {
        self.transfer(true, offset, bytes, &mut value)
    }

    /// Inspects a word by absolute byte address without consuming data or advancing the clock.
    pub fn peek(&mut self, address: u32) -> (u32, Status) {
        let mut value = 0;
        let status = read_word(self, address, 15, false, &mut value);
        (value, status)
    }

    fn transfer(&mut self, write: bool, offset: u32, bytes: u32, value: &mut u32) -> Status {
        let size = match bytes {
            1 => 0,
            2 => 1,
            4 => 2,
            _ => return STATUS_ACCESS_ERROR,
        };
        let address = u64::from(self.config.base_addr) + u64::from(offset);
        let mask = lanes(address, size);
        if mask == 0 || (write && bytes < 4 && *value >= (1 << (8 * bytes))) {
            return STATUS_ACCESS_ERROR;
        }
        let shift = 8 * (address & 3);
        let mut data = if write { *value << shift } else { 0 };
        let status = drive_transfer(self, write, address as u32, size, mask, &mut data);
        if status == STATUS_OK && !write {
            *value = (data & byte_mask(mask)) >> shift;
        }
        status
    }
}
