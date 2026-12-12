// Copyright (c) 2020-2024 by the author(s)
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
// THE SOFTWARE.
// Author(s):
// Paco Reina Campo <pacoreinacampo@queenfield.tech>

package axi4;

/** SPRAM functional model for the AXI4 certification. */
public final class peripheral_design extends RegisterWindow {
  public peripheral_design() {
    this(0, 256);
  }

  private final long[] words;

  public peripheral_design(long baseAddress, int depthWords) {
    super(baseAddress, (long) depthWords * 4);
    words = new long[depthWords];
  }

  @Override
  public void reset() {
    // A protocol reset leaves stored data unchanged.
  }

  @Override
  protected long readRegister(long offset, boolean consume) {
    return words[(int) (offset >>> 2)];
  }

  @Override
  protected boolean writeRegister(long offset, long data, long mask, boolean commit) {
    if (commit) {
      int index = (int) (offset >>> 2);
      words[index] = merge(words[index], data, mask);
    }
    return true;
  }
}

abstract class RegisterWindow {
  public static final int OKAY = 0;
  public static final int SLVERR = 2;
  public static final int DECERR = 3;
  protected static final long WORD = 0xffff_ffffL;
  protected final long baseAddress;
  private final long windowBytes;

  protected RegisterWindow(long baseAddress, long windowBytes) {
    if (baseAddress < 0 || (baseAddress & 3) != 0 ||
        windowBytes < 4 || windowBytes > 0x1_0000_0000L - baseAddress) {
      throw new IllegalArgumentException("Invalid register window");
    }
    this.baseAddress = baseAddress;
    this.windowBytes = windowBytes;
  }

  public static final class Response {
    public final long data;
    public final int code;

    Response(long data, int code) {
      this.data = data & WORD;
      this.code = code;
    }
  }

  /** Expand the four byte enables in little-endian order. */
  protected static long byteMask(int lanes) {
    long mask = 0;
    for (int lane = 0; lane < 4; lane++) {
      if ((lanes & (1 << lane)) != 0) {
        mask |= 0xffL << (8 * lane);
      }
    }
    return mask;
  }

  protected static long merge(long oldValue, long data, long mask) {
    return (oldValue & ~mask) | (data & mask);
  }

  protected static int lanes(long address, int size) {
    if (address < 0 || address > WORD || size < 0 || size > 2 ||
        (address & ((1 << size) - 1)) != 0) {
      return 0;
    }
    return ((1 << (1 << size)) - 1) << (address & 3);
  }

  protected boolean mapped(long offset) {
    return true;
  }

  protected boolean validRead(long offset, int lanes) {
    return true;
  }

  protected abstract long readRegister(long offset, boolean consume);
  protected abstract boolean writeRegister(long offset, long data, long mask, boolean commit);
  public abstract void reset();
  public void advance() {}

  /** Inspect or commit an access. Preview can never consume or update peripheral state. */
  public final Response access(long address, boolean write, long data, int strobe, boolean commit) {
    long offset = (address - baseAddress) & ~3L;
    if (address < baseAddress || address >= baseAddress + windowBytes || !mapped(offset)) {
      return new Response(0, DECERR);
    }
    if (strobe < 0 || strobe > 15 || write && (data & ~WORD) != 0) {
      return new Response(0, SLVERR);
    }
    long mask = byteMask(strobe);
    if (!write) {
      if (!validRead(offset, strobe)) {
        return new Response(0, SLVERR);
      }
      return new Response(mask == 0 ? 0 : readRegister(offset, commit) & mask, OKAY);
    }
    return new Response(0, mask == 0 || writeRegister(offset, data, mask, commit) ? OKAY : SLVERR);
  }

  public final long inspect(long offset) {
    Response response = access(baseAddress + offset, false, 0, 15, false);
    if (response.code != OKAY) {
      throw new IllegalArgumentException("Unmapped register");
    }
    return response.data;
  }


  /** AXI4 uses separate address and data buffers and stable B/R responses. */
  public static final class Bus {
    private final RegisterWindow core;
    private final int idLimit;
    private Burst read, write;
    private Request writeBeat;
    private Output readResponse, writeResponse;

    public static final class Address {
      public final long address;
      public final int length, size, burst, id;
      public final boolean lock;

      public Address(long address, int length, int size, int burst, int id, boolean lock) {
        this.address = address;
        this.length = length;
        this.size = size;
        this.burst = burst;
        this.id = id;
        this.lock = lock;
      }
    }

    public static final class Request {
      public Address aw, ar;
      public boolean writeValid, last, bReady, rReady;
      public long data;
      public int strobe = 15;
    }

    public static final class Output {
      public boolean awReady, arReady, wReady, bValid, rValid, last;
      public int bCode, rCode, bId, rId;
      public long data;
    }

    private static final class Burst {
      final Address request;
      final int count;
      final long[] addresses;
      final boolean valid;
      int index, code;

      Burst(Address request, int idLimit) {
        this.request = request;
        count = Math.max(1, Math.min(256, request.length + 1));
        int width = request.size >= 0 && request.size <= 2 ? 1 << request.size : 0;
        boolean valid = width != 0 && lanes(request.address, request.size) != 0 && !request.lock &&
            request.id >= 0 && request.id < idLimit && request.length >= 0 && request.length <= 255 &&
            request.burst >= 0 && request.burst <= 2 && (request.burst != 0 || count <= 16) &&
            (request.burst != 2 || count == 2 || count == 4 || count == 8 || count == 16);
        addresses = new long[count];
        if (valid) {
          long boundary = request.address & ~((long) (count * width) - 1);
          for (int i = 0; i < count; i++) {
            long address = request.address + (long) i * width;
            if (request.burst == 0) {
              address = request.address;
            } else if (request.burst == 2) {
              address = boundary | (address & (count * width - 1));
            }
            addresses[i] = address;
            valid &= (address >>> 12) == (request.address >>> 12) &&
                ((address + width - 1) >>> 12) == (request.address >>> 12);
          }
        }
        this.valid = valid;
        code = valid ? OKAY : SLVERR;
      }
    }

    public Bus(RegisterWindow core, int idWidth) {
      if (idWidth < 1 || idWidth > 16) {
        throw new IllegalArgumentException("Invalid ID width");
      }
      this.core = core;
      idLimit = 1 << idWidth;
    }

    public Output tick(Request input, boolean resetN) {
      Output out = new Output();
      if (!resetN) {
        read = write = null;
        writeBeat = null;
        readResponse = writeResponse = null;
        core.reset();
        return out;
      }
      core.advance();
      out.awReady = write == null && writeResponse == null;
      out.arReady = read == null && readResponse == null;
      out.wReady = writeBeat == null && writeResponse == null;

      if (writeResponse != null) {
        out.bValid = true;
        out.bId = writeResponse.bId;
        out.bCode = writeResponse.bCode;
        if (input.bReady) {
          writeResponse = null;
        }
      }
      if (readResponse != null) {
        out.rValid = true;
        out.rId = readResponse.rId;
        out.rCode = readResponse.rCode;
        out.last = readResponse.last;
        out.data = readResponse.data;
        if (input.rReady) {
          readResponse = null;
          if (out.last) {
            read = null;
          }
        }
      }
      if (input.aw != null && out.awReady) {
        write = new Burst(input.aw, idLimit);
      }
      if (input.ar != null && out.arReady) {
        read = new Burst(input.ar, idLimit);
      }
      if (input.writeValid && out.wReady) {
        writeBeat = new Request();
        writeBeat.data = input.data;
        writeBeat.strobe = input.strobe;
        writeBeat.last = input.last;
      }
      if (write != null && writeBeat != null) {
        boolean last = write.index == write.count - 1;
        int response = OKAY;
        if (last != writeBeat.last) {
          response = SLVERR;
        } else if (write.valid) {
          long address = write.addresses[write.index];
          response = (writeBeat.strobe & ~lanes(address, write.request.size)) != 0 ? SLVERR :
              core.access(address, true, writeBeat.data, writeBeat.strobe, true).code;
        }
        write.code = Math.max(write.code, response);
        if (last || writeBeat.last) {
          writeResponse = new Output();
          writeResponse.bCode = write.code;
          writeResponse.bId = write.request.id;
          write = null;
        } else {
          write.index++;
        }
        writeBeat = null;
      } else if (read != null && readResponse == null) {
        long address = read.addresses[read.index];
        Response response = read.valid ? core.access(address, false, 0, lanes(address, read.request.size), true)
            : new Response(0, read.code);
        readResponse = new Output();
        readResponse.rCode = response.code;
        readResponse.data = response.data;
        readResponse.rId = read.request.id;
        readResponse.last = ++read.index == read.count;
      }
      return out;
    }
  }
}
