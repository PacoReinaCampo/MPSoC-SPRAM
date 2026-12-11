###################################################################################
## Copyright (c) 2022-2023 by the author(s)                                      ##
##                                                                               ##
## Permission is hereby granted, free of charge, to any person obtaining a copy  ##
## of this software and associated documentation files (the "Software"), to deal ##
## in the Software without restriction, including without limitation the rights  ##
## to use, copy, modify, merge, publish, distribute, sublicense, and/or sell     ##
## copies of the Software, and to permit persons to whom the Software is         ##
## furnished to do so, subject to the following conditions:                      ##
##                                                                               ##
## The above copyright notice and this permission notice shall be included in    ##
## all copies or substantial portions of the Software.                           ##
##                                                                               ##
## THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR    ##
## IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,      ##
## FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE   ##
## AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER        ##
## LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, ##
## OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN     ##
## THE SOFTWARE.                                                                 ##
##                                                                               ##
## ============================================================================= ##
## Author(s):                                                                    ##
##   Paco Reina Campo <pacoreinacampo@queenfield.tech>                           ##
##                                                                               ##
###################################################################################

"""Single-port SPRAM with little-endian 32-bit words.

The register-free memory window starts at base_addr and spans 4 * depth_words
bytes. Storage is initialized to zero. Bus reset discards outstanding
transfers and preserves RAM. Each call to tick advances one bus clock.
"""


class BusAccessError(Exception):
    """Report map errors separately from rejected accesses and timeouts."""

    def __init__(self, message, decode=False):
        super().__init__(message)
        self.decode = decode


class SPRAMBus:
    """Common memory storage, address decoding, and byte enables."""

    def __init__(self, base_addr=0, depth_words=256, timeout=32, address_limit=1 << 32):
        if not isinstance(depth_words, int) or not 1 <= depth_words <= 536870911:
            raise ValueError('Depth must fit a positive byte-window length')
        if (not isinstance(base_addr, int) or base_addr < 0 or base_addr % 4
                or base_addr + 4 * depth_words > address_limit):
            raise ValueError('The RAM window must be aligned and fit in the address space')
        if not isinstance(timeout, int) or timeout < 1:
            raise ValueError('The timeout must be a positive cycle count')
        self.base_addr = base_addr
        self.timeout = timeout
        self.cycle = 0
        self.depth_words = depth_words
        self._memory = [0] * depth_words

    def tick(self, **signals):
        """Sample bus outputs and retire the completed access for one clock."""
        self.cycle += 1
        return self._target_tick(**signals)

    def read(self, offset, size=4):
        """Read an unsigned value of 1, 2, or 4 bytes at a byte offset."""
        addr, code, mask, shift = self._transfer_fields(offset, size)
        word = self._transfer(addr, code, mask, None)
        return (word >> shift) & ((1 << (8 * size)) - 1)

    def write(self, offset, data, size=4):
        """Place an unshifted value on the byte lanes selected by its address."""
        addr, code, mask, shift = self._transfer_fields(offset, size)
        if not isinstance(data, int) or not 0 <= data < 1 << (8 * size):
            raise ValueError('Write data does not fit the requested size')
        self._transfer(addr, code, mask, data << shift)

    def _transfer_fields(self, offset, size):
        if (not isinstance(offset, int) or offset < 0
                or not isinstance(size, int) or size not in (1, 2, 4)):
            raise ValueError('Expected a nonnegative byte offset and a size of 1, 2, or 4')
        addr = self.base_addr + offset
        code = (1, 2, 4).index(size)
        return addr, code, self.lanes(addr, code), 8 * (addr & 3)

    def decode(self, address):
        if not isinstance(address, int) or not self.base_addr <= address < self.base_addr + 4 * self.depth_words:
            raise BusAccessError('Address outside the RAM window', decode=True)
        return (address - self.base_addr) // 4

    @staticmethod
    def lanes(address, size):
        """Select natural byte lanes from a byte address and the protocol size code."""
        if (not isinstance(size, int) or size not in (0, 1, 2) or not isinstance(address, int)
                or not 0 <= address <= 0xFFFFFFFF or address % (1 << size)):
            raise BusAccessError('Unsupported transfer size or alignment')
        return ((1 << (1 << size)) - 1) << (address & 3)

    @staticmethod
    def byte_mask(strobe):
        if not isinstance(strobe, int) or not 0 <= strobe <= 15:
            raise BusAccessError('Invalid byte enable')
        return sum(0xFF << (8 * lane) for lane in range(4) if strobe & (1 << lane))

    def read_word(self, address, lanes=15):
        return self._memory[self.decode(address)] & self.byte_mask(lanes)

    def write_word(self, address, data, strobe=15):
        index = self.decode(address)
        mask = self.byte_mask(strobe)
        if not isinstance(data, int) or not 0 <= data <= 0xFFFFFFFF:
            raise BusAccessError('Invalid write data')
        self._memory[index] = (self._memory[index] & ~mask) | (data & mask)


class PeripheralDesign(SPRAMBus):
    # Initialize the RAM and bus state and the APB4 interface state.
    def __init__(self, base_addr=0, depth_words=256, timeout=32, wait_states=0):
        super().__init__(base_addr, depth_words, timeout)
        if not isinstance(wait_states, int) or wait_states < 0:
            raise ValueError('Invalid wait state count')
        self.wait_states = wait_states
        self.pending = None

    # Latch SETUP controls and complete the register access in ACCESS after any configured wait states.
    def _target_tick(
        self,
        *,
        psel=False,
        penable=False,
        paddr=0,
        pwrite=False,
        pwdata=0,
        pstrb=0,
        pprot=0,
        presetn=True,
    ):
        if not presetn:
            self.pending = None
        out = dict(pready=False, prdata=0, pslverr=False)
        if not presetn:
            return out
        if not psel:
            self.pending = None
        elif not penable:
            self.pending = (paddr, pwrite, pwdata, pstrb, pprot, self.wait_states)
        elif self.pending is not None:
            a, w, d, s, prot, wait = self.pending
            if wait:
                self.pending = (a, w, d, s, prot, wait - 1)
            else:
                out['pready'] = True
                try:
                    if (a, w, d, s, prot) != (paddr, pwrite, pwdata, pstrb, pprot):
                        raise BusAccessError('APB controls changed during access')
                    self.lanes(a, 2)
                    if w:
                        self.write_word(a, d, s)
                    else:
                        if s:
                            raise BusAccessError('PSTRB must be zero on reads')
                        out['prdata'] = self.read_word(a)
                except BusAccessError:
                    out['pslverr'] = True
                self.pending = None
        else:
            out.update(pready=True, pslverr=True)
        return out

    def reset(self):
        """Reset the bus for one cycle without clearing RAM."""
        return self.tick(presetn=False)

    def _transfer(self, addr, code, mask, data):
        # The APB address selects a word. PSTRB selects the bytes of a write.
        setup = dict(psel=True, paddr=addr & ~3, pwrite=data is not None,
                     pwdata=data or 0, pstrb=mask if data is not None else 0)
        self.tick(**setup)
        for _ in range(self.timeout):
            out = self.tick(penable=True, **setup)
            if out['pready']:
                if out['pslverr']:
                    raise BusAccessError('APB4 PSLVERR response')
                return out['prdata']
        raise TimeoutError('APB4 access phase timed out')
