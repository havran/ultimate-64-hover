"""A small LZ packer; unpack.asm is the other half.

The packed bytes mix whole bytes and bits (a byte of eight bits is fetched when the first one is needed, the
highest bit first). A number n >= 1 is written as Elias gamma, interleaved: for each bit of n under its
highest one, a 1 and the bit; then a 0.

    0, byte                        a literal
    1, 0, gamma(len - 1), byte d   len bytes from d + 1 back (1 .. 256)
    1, 1, gamma(h + 1), byte l,    len bytes from h * 256 + l + 1 back (from 1), len >= 3
          gamma(len - 2)
    1, 1, gamma(256)               the end

The parse is the cheapest one for this format (dynamic programming from the end).

    python mega/pack.py file.prg       how small a program's bytes get
"""
import os
import sys

END = 256
MAXLEN = 255


def gamma_bits(n):
    return 2 * n.bit_length() - 1


def matches(data, window):
    """For each position {length: the nearest offset that gives at least it} as a list of (len, offset)."""
    chains, out = {}, []
    for i in range(len(data)):
        found, best = [], 1
        top = min(MAXLEN, len(data) - i)
        key = bytes(data[i:i + 2])
        if len(key) == 2:
            for j in reversed(chains.get(key, ())):
                if i - j > window:
                    break
                if i + best < len(data) and data[j + best] != data[i + best]:
                    continue                    # not longer than the best one
                n = 2
                while n < top and data[j + n] == data[i + n]:
                    n += 1
                if n > best:
                    found.append((n, i - j))
                    best = n
                    if n == top:
                        break
            chains.setdefault(key, []).append(i)
        out.append(found)
    return out


def parse(data, window=65535 - 512):
    found = matches(data, window)
    cost, step = [0] * (len(data) + 1), [None] * len(data)
    for i in range(len(data) - 1, -1, -1):
        best, how = 9 + cost[i + 1], (1, 0)
        low = 2
        for n, off in found[i]:
            for m in range(low, n + 1):
                if off <= 256:
                    c = 2 + gamma_bits(m - 1) + 8 + cost[i + m]
                    if c < best:
                        best, how = c, (m, off)
                if m >= 3:
                    c = 2 + gamma_bits((off - 1 >> 8) + 1) + 8 + gamma_bits(m - 2) + cost[i + m]
                    if c < best:
                        best, how = c, (m, -off)
            low = n + 1
        cost[i], step[i] = best, how
    return step


def pack(data):
    step, out = parse(data), bytearray()
    at, left = 0, 0

    def bit(b):
        nonlocal at, left
        if left == 0:
            at, left = len(out), 8
            out.append(0)
        left -= 1
        out[at] |= b << left

    def gamma(n):
        for k in range(n.bit_length() - 2, -1, -1):
            bit(1)
            bit(n >> k & 1)
        bit(0)

    i = 0
    while i < len(data):
        n, off = step[i]
        if n == 1:
            bit(0)
            out.append(data[i])
        elif off > 0:
            bit(1)
            bit(0)
            gamma(n - 1)
            out.append(off - 1)
        else:
            off = -off - 1
            bit(1)
            bit(1)
            gamma((off >> 8) + 1)
            out.append(off & 255)
            gamma(n - 2)
        i += n
    bit(1)
    bit(1)
    gamma(END)
    assert unpack(bytes(out)) == bytes(data)
    return bytes(out)


def unpack(packed):
    out, pos, bits, left = bytearray(), 0, 0, 0

    def byte():
        nonlocal pos
        pos += 1
        return packed[pos - 1]

    def bit():
        nonlocal bits, left
        if left == 0:
            bits, left = byte(), 8
        left -= 1
        return bits >> left & 1

    def gamma():
        n = 1
        while bit():
            n = 2 * n + bit()
        return n

    while True:
        if not bit():
            out.append(byte())
            continue
        if not bit():
            n = gamma() + 1
            off = byte() + 1
        else:
            h = gamma()
            if h == END:
                return bytes(out)
            off = (h - 1 << 8) + byte() + 1
            n = gamma() + 2
        for _ in range(n):
            out.append(out[-off])


def write(path, data):
    """The packed data into the file, unless that is what it holds (packing takes seconds)."""
    if os.path.exists(path) and unpack(open(path, "rb").read()) == data:
        return
    packed = pack(data)
    with open(path, "wb") as f:
        f.write(packed)


if __name__ == "__main__":
    data = open(sys.argv[1], "rb").read()[2:]
    print("%d bytes, packed %d" % (len(data), len(pack(data))))
