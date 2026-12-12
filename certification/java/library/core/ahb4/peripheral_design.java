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

package ahb4;

/** SPRAM functional model for the AHB4 certification. */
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


  /** AHB4 captures address controls, then samples write data during the data phase. */
  public static final class Bus {
    private final RegisterWindow core;
    private final int waitStates;
    private boolean pending, write, secondError;
    private long address;
    private int size, remaining;

    public static final class Request {
      public boolean select, write;
      public boolean ready = true;
      public int transfer, size = 2;
      public long address, data;
    }

    public static final class Output {
      public boolean ready, error;
      public long data;
    }

    public Bus(RegisterWindow core, int waitStates) {
      if (waitStates < 0) {
        throw new IllegalArgumentException("Negative wait count");
      }
      this.core = core;
      this.waitStates = waitStates;
    }

    public Output tick(Request request, boolean resetN) {
      Output out = new Output();
      if (!resetN) {
        pending = secondError = false;
        core.reset();
        return out;
      }
      core.advance();
      out.ready = true;
      if (pending) {
        if (secondError) {
          out.error = true;
        } else if (remaining > 0) {
          out.ready = false;
          remaining--;
        } else {
          int selected = lanes(address, size);
          Response result = selected == 0 ? new Response(0, SLVERR) :
              core.access(address, write, request.data, selected, request.ready);
          out.data = result.data;
          if (result.code != OKAY) {
            out.error = true;
            out.ready = false;
            secondError = true;
          }
        }
      }
      if (out.ready && request.ready) {
        pending = request.select && (request.transfer & 2) != 0;
        secondError = false;
        address = request.address;
        size = request.size;
        write = request.write;
        remaining = waitStates;
      }
      return out;
    }
  }
}
