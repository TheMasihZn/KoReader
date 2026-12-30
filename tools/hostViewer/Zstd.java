import java.util.Arrays;

/**
 * Unpacks one Zstandard frame (RFC 8878): what UniOS packs its pictures with. No dictionaries, checksums are not looked at.
 * Java has no such thing itself. The browser's viewer uses fzstd for it; the two are made alike, so a fault in one can be found with the other.
 * Anything that is not a whole, right frame of exactly the expected size ends in an exception.
 */
final class Zstd {
    private static final int[] LL_BITS = new int[36], LL_BASE = new int[36], ML_BITS = new int[53], ML_BASE = new int[53];
    static {
        int[] l = {1, 1, 1, 1, 2, 2, 3, 3, 4, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16};
        int[] m = {1, 1, 1, 1, 2, 2, 3, 3, 4, 4, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16};
        System.arraycopy(l, 0, LL_BITS, 16, l.length);
        System.arraycopy(m, 0, ML_BITS, 32, m.length);
        for (int i = 1; i < 36; i++) LL_BASE[i] = LL_BASE[i - 1] + (1 << LL_BITS[i - 1]);
        ML_BASE[0] = 3;
        for (int i = 1; i < 53; i++) ML_BASE[i] = ML_BASE[i - 1] + (1 << ML_BITS[i - 1]);
    }
    private static final int[] LL_USUAL = {4, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 3, 2, 1, 1, 1, 1, 1, -1, -1, -1, -1};
    private static final int[] ML_USUAL = {1, 4, 3, 2, 2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
        1, 1, 1, 1, 1, 1, 1, 1, 1, -1, -1, -1, -1, -1, -1, -1};
    private static final int[] OF_USUAL = {1, 1, 1, 1, 1, 1, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, -1, -1, -1, -1, -1};

    /** A decoding table: for each state the symbol, how many bits come next, and what they are added to. */
    private static final class Table {
        final int log;
        final byte[] symbol, bits;
        final int[] base;
        Table(int log) { this.log = log; symbol = new byte[1 << log]; bits = new byte[1 << log]; base = new int[1 << log]; }
    }

    private final byte[] in, out;
    private int at, put;
    private Table huffman, ll, of, ml;
    private final int[] recent = {1, 4, 8};

    private Zstd(byte[] in, int from, byte[] out) { this.in = in; this.at = from; this.out = out; }

    static void unpack(byte[] in, int from, byte[] out) {
        try {
            new Zstd(in, from, out).frame();
        } catch (IndexOutOfBoundsException e) { throw new IllegalArgumentException("not a whole zstd frame", e); }
    }

    private static void must(boolean ok) { if (!ok) throw new IllegalArgumentException("not a right zstd frame"); }
    private int u8() { return in[at++] & 255; }
    private int little(int bytes) { int v = 0; for (int i = 0; i < bytes; i++) v |= u8() << 8 * i; return v; }
    private static int top(int v) { return 31 - Integer.numberOfLeadingZeros(v); }

    private void frame() {
        must(little(4) == 0xFD2FB528);
        int flags = u8();
        must((flags & 11) == 0);
        boolean single = (flags & 32) != 0;
        if (!single) at++; // the size of the window: all of the picture is in memory anyway
        int size = flags >> 6;
        at += size == 0 ? (single ? 1 : 0) : 1 << size;
        for (boolean last = false; !last; ) {
            int head = little(3), kind = head >> 1 & 3, n = head >> 3;
            last = (head & 1) != 0;
            must(kind != 3);
            if (kind == 0) { System.arraycopy(in, at, out, put, n); at += n; put += n; }
            else if (kind == 1) { Arrays.fill(out, put, put + n, in[at++]); put += n; }
            else block(at + n);
        }
        must(put == out.length);
    }

    private void block(int end) {
        must(end <= in.length);
        byte[] literals = literals();
        int taken = 0, n = u8();
        if (n == 255) n = little(2) + 0x7F00;
        else if (n > 127) n = (n - 128 << 8) + u8();
        if (n > 0) {
            int modes = u8();
            must((modes & 3) == 0);
            ll = table(modes >> 6 & 3, ll, LL_USUAL, 6, 9, 35);
            of = table(modes >> 4 & 3, of, OF_USUAL, 5, 8, 31);
            ml = table(modes >> 2 & 3, ml, ML_USUAL, 6, 9, 52);
            Back b = new Back(at, end);
            int l = b.take(ll.log), o = b.take(of.log), m = b.take(ml.log);
            while (true) {
                int far = of.symbol[o], many = ml.symbol[m], own = ll.symbol[l];
                must(far < 31);
                int offset = (1 << far) + b.take(far);
                int match = ML_BASE[many] + b.take(ML_BITS[many]);
                int run = LL_BASE[own] + b.take(LL_BITS[own]);
                offset = remember(offset, run);
                System.arraycopy(literals, taken, out, put, run);
                taken += run;
                put += run;
                must(offset > 0 && offset <= put);
                if (offset >= match) System.arraycopy(out, put - offset, out, put, match);
                else for (int i = 0; i < match; i++) out[put + i] = out[put + i - offset];
                put += match;
                if (--n == 0) break;
                l = ll.base[l] + b.take(ll.bits[l]);
                m = ml.base[m] + b.take(ml.bits[m]);
                o = of.base[o] + b.take(of.bits[o]);
            }
            must(b.pos == b.start);
        }
        System.arraycopy(literals, taken, out, put, literals.length - taken);
        put += literals.length - taken;
        at = end;
    }

    /** 1 to 3 stand for the last three distances, anything more for a new one. */
    private int remember(int offset, int run) {
        if (offset > 3) offset -= 3;
        else {
            int i = offset - (run != 0 ? 1 : 0);
            if (i == 0) return recent[0];
            offset = i == 3 ? recent[0] - 1 : recent[i];
            if (i == 1) { recent[1] = recent[0]; recent[0] = offset; return offset; }
        }
        recent[2] = recent[1];
        recent[1] = recent[0];
        recent[0] = offset;
        return offset;
    }

    private byte[] literals() {
        int first = u8(), kind = first & 3, form = first >> 2 & 3;
        if (kind < 2) {
            int n = (form & 1) == 0 ? first >> 3 : form == 1 ? first >> 4 | u8() << 4 : first >> 4 | little(2) << 4;
            byte[] r = new byte[n];
            if (kind == 1) Arrays.fill(r, in[at++]);
            else { System.arraycopy(in, at, r, 0, n); at += n; }
            return r;
        }
        int bits = form < 2 ? 10 : form == 2 ? 14 : 18;
        long head = first >> 4 | (long) little(2) << 4;
        if (form >= 2) head |= (long) u8() << 20;
        if (form == 3) head |= (long) u8() << 28;
        int n = (int) (head & (1 << bits) - 1), packed = (int) (head >> bits), end = at + packed;
        if (kind == 2) huffman = lengths();
        must(huffman != null);
        byte[] r = new byte[n];
        if (form == 0) stream(at, end, r, 0, n);
        else {
            int a = at + 6, one = (n + 3) / 4;
            for (int i = 0; i < 4; i++) {
                int to = i == 3 ? end : a + (in[at + 2 * i] & 255 | (in[at + 2 * i + 1] & 255) << 8);
                stream(a, to, r, i * one, i == 3 ? n : (i + 1) * one);
                a = to;
            }
        }
        at = end;
        return r;
    }

    private void stream(int from, int to, byte[] r, int i, int until) {
        Back b = new Back(from, to);
        int log = huffman.log;
        while (i < until) {
            int code = b.peek(log);
            r[i++] = huffman.symbol[code];
            b.pos -= huffman.bits[code];
        }
        must(b.pos == b.start);
    }

    /** The Huffman table, given as one weight for each symbol but the last. */
    private Table lengths() {
        int head = u8(), n = 0;
        int[] weight = new int[256];
        if (head > 127) {
            n = head - 127;
            for (int i = 0; i < n; i += 2) { int v = u8(); weight[i] = v >> 4; weight[i + 1] = v & 15; }
        } else {
            int end = at + head;
            Table t = spread(6, 255);
            Back b = new Back(at, end);
            int one = b.take(t.log), two = b.take(t.log);
            while (true) { // two states take turns until the bits are used up
                weight[n++] = t.symbol[one];
                if (b.pos - t.bits[one] < b.start) { weight[n++] = t.symbol[two]; break; }
                one = t.base[one] + b.take(t.bits[one]);
                weight[n++] = t.symbol[two];
                if (b.pos - t.bits[two] < b.start) { weight[n++] = t.symbol[one]; break; }
                two = t.base[two] + b.take(t.bits[two]);
            }
            at = end;
        }
        int sum = 0;
        for (int i = 0; i < n; i++) if (weight[i] > 0) { must(weight[i] < 12); sum += 1 << weight[i] - 1; }
        must(sum > 0);
        int log = top(sum) + 1, rest = (1 << log) - sum;
        must(log <= 11 && Integer.bitCount(rest) == 1);
        weight[n++] = top(rest) + 1;
        Table t = new Table(log);
        int code = 0;
        for (int w = 1; w <= log; w++) for (int s = 0; s < n; s++) if (weight[s] == w) {
            Arrays.fill(t.symbol, code, code + (1 << w - 1), (byte) s);
            Arrays.fill(t.bits, code, code + (1 << w - 1), (byte) (log + 1 - w));
            code += 1 << w - 1;
        }
        return t;
    }

    private Table table(int mode, Table before, int[] usual, int usualLog, int mostLog, int mostSymbol) {
        if (mode == 0) return build(usual, usual.length, usualLog);
        if (mode == 1) { Table t = new Table(0); int s = u8(); must(s <= mostSymbol); t.symbol[0] = (byte) s; return t; }
        if (mode == 2) return spread(mostLog, mostSymbol);
        must(before != null);
        return before;
    }

    /** Reads how often each symbol comes, and makes the table of it. */
    private Table spread(int mostLog, int mostSymbol) {
        int pos = at * 8, log = forward(pos, 4) + 5, left = 1 << log, n = 0;
        must(log <= mostLog);
        pos += 4;
        int[] often = new int[256];
        while (left > 0) {
            must(n <= mostSymbol);
            int bits = top(left + 1) + 1, small = (1 << bits) - 1 - (left + 1), v = forward(pos, bits), low = v & (1 << bits - 1) - 1;
            if (low < small) { v = low; pos += bits - 1; }
            else { if (v >= 1 << bits - 1) v -= small; pos += bits; }
            int p = v - 1;
            often[n++] = p;
            left -= Math.abs(p);
            if (p == 0) for (int again = 3; again == 3; pos += 2) { again = forward(pos, 2); n += again; must(n <= mostSymbol + 1); }
        }
        must(left == 0);
        at = pos + 7 >> 3;
        return build(often, n, log);
    }

    private int forward(int pos, int n) {
        int v = 0;
        for (int i = 0; i < 3 && (pos >> 3) + i < in.length; i++) v |= (in[(pos >> 3) + i] & 255) << 8 * i;
        return v >> (pos & 7) & (1 << n) - 1;
    }

    private static Table build(int[] often, int n, int log) {
        Table t = new Table(log);
        int size = 1 << log, high = size, step = (size >> 1) + (size >> 3) + 3, p = 0;
        int[] next = new int[n];
        for (int s = 0; s < n; s++) if (often[s] < 0) { t.symbol[--high] = (byte) s; next[s] = 1; } else next[s] = often[s];
        for (int s = 0; s < n; s++) for (int i = 0; i < often[s]; i++) {
            t.symbol[p] = (byte) s;
            do p = p + step & size - 1; while (p >= high);
        }
        must(p == 0);
        for (int i = 0; i < size; i++) {
            int state = next[t.symbol[i] & 255]++;
            t.bits[i] = (byte) (log - top(state));
            t.base[i] = (state << t.bits[i]) - size;
        }
        return t;
    }

    /** Bits read from the end to the start. Before the start there are zeros, which only peek may look at. */
    private final class Back {
        final int start;
        int pos;
        Back(int from, int to) {
            must(to > from && to <= in.length && in[to - 1] != 0);
            start = from * 8;
            pos = (to - 1) * 8 + top(in[to - 1] & 255);
        }
        int take(int n) { must(pos - n >= start); int v = peek(n); pos -= n; return v; }
        int peek(int n) {
            int p = pos - n, from = p >> 3;
            long v = 0;
            for (int i = 0, last = pos - 1 >> 3; from + i <= last; i++) if (from + i >= start >> 3) v |= (in[from + i] & 255L) << 8 * i;
            return (int) (v >> (p & 7) & (1L << n) - 1);
        }
    }
}
