"""Read-only LevelDB reader, enough for Chromium's extension storage.

Reads the live key/value pairs of a LevelDB directory (table files plus the
write-ahead log) without locking it, so it works while Chromium is running.
Used to tell real extension setting changes from background writes.
"""
import os
import struct


def _varint(buf, pos):
    result = shift = 0
    while True:
        b = buf[pos]
        pos += 1
        result |= (b & 0x7F) << shift
        if not b & 0x80:
            return result, pos
        shift += 7


def _snappy(data):
    length, pos = _varint(data, 0)
    out = bytearray()
    while pos < len(data):
        tag = data[pos]
        pos += 1
        kind = tag & 3
        if kind == 0:  # literal
            n = tag >> 2
            if n >= 60:
                extra = n - 59
                n = int.from_bytes(data[pos:pos + extra], "little")
                pos += extra
            n += 1
            out += data[pos:pos + n]
            pos += n
            continue
        if kind == 1:
            n = ((tag >> 2) & 7) + 4
            off = ((tag >> 5) << 8) | data[pos]
            pos += 1
        elif kind == 2:
            n = (tag >> 2) + 1
            off = int.from_bytes(data[pos:pos + 2], "little")
            pos += 2
        else:
            n = (tag >> 2) + 1
            off = int.from_bytes(data[pos:pos + 4], "little")
            pos += 4
        start = len(out) - off
        for i in range(n):  # copies may overlap their own output
            out.append(out[start + i])
    if len(out) != length:
        raise ValueError("bad snappy block")
    return bytes(out)


def _block(f, offset, size):
    f.seek(offset)
    raw = f.read(size + 5)
    data, ctype = raw[:size], raw[size]
    return _snappy(data) if ctype == 1 else data


def _block_entries(block):
    (restarts,) = struct.unpack_from("<I", block, len(block) - 4)
    end = len(block) - 4 - 4 * restarts
    pos, key = 0, b""
    while pos < end:
        shared, pos = _varint(block, pos)
        unshared, pos = _varint(block, pos)
        vlen, pos = _varint(block, pos)
        key = key[:shared] + block[pos:pos + unshared]
        pos += unshared
        yield key, block[pos:pos + vlen]
        pos += vlen


def _table(path):
    with open(path, "rb") as f:
        f.seek(-48, 2)
        footer = f.read(48)
        _, p = _varint(footer, 0)  # metaindex handle
        _, p = _varint(footer, p)
        ioff, p = _varint(footer, p)
        isize, p = _varint(footer, p)
        for _, handle in _block_entries(_block(f, ioff, isize)):
            off, q = _varint(handle, 0)
            size, _ = _varint(handle, q)
            for ikey, value in _block_entries(_block(f, off, size)):
                (tag,) = struct.unpack("<Q", ikey[-8:])
                yield ikey[:-8], tag >> 8, tag & 0xFF, value


def _log_records(path):
    with open(path, "rb") as f:
        data = f.read()
    pos, pending = 0, b""
    while pos + 7 <= len(data):
        block_left = 32768 - pos % 32768
        if block_left < 7:
            pos += block_left
            continue
        length, rtype = struct.unpack_from("<HB", data, pos + 4)
        chunk = data[pos + 7:pos + 7 + length]
        pos += 7 + length
        if rtype == 0 and length == 0:
            break  # preallocated, never written
        if rtype == 1:
            yield chunk
        elif rtype == 2:
            pending = chunk
        elif rtype == 3:
            pending += chunk
        elif rtype == 4:
            yield pending + chunk
            pending = b""


def _log(path):
    for rec in _log_records(path):
        if len(rec) < 12:
            continue
        (seq,) = struct.unpack_from("<Q", rec, 0)
        (count,) = struct.unpack_from("<I", rec, 8)
        pos = 12
        try:
            for i in range(count):
                kind = rec[pos]
                pos += 1
                klen, pos = _varint(rec, pos)
                key = rec[pos:pos + klen]
                pos += klen
                value = b""
                if kind == 1:
                    vlen, pos = _varint(rec, pos)
                    value = rec[pos:pos + vlen]
                    pos += vlen
                yield key, seq + i, kind, value
        except IndexError:
            return  # torn tail of a log Chromium is still writing


def read(directory):
    """Return {key: value} of the live entries, or {} if there is no database."""
    newest = {}
    try:
        names = os.listdir(directory)
    except OSError:
        return {}
    for name in names:
        path = os.path.join(directory, name)
        try:
            if name.endswith((".ldb", ".sst")):
                entries = _table(path)
            elif name.endswith(".log") and name != "LOG":
                entries = _log(path)
            else:
                continue
            for key, seq, kind, value in entries:
                if key not in newest or seq > newest[key][0]:
                    newest[key] = (seq, kind, value)
        except (OSError, ValueError, IndexError, struct.error):
            continue  # a file replaced mid-read; the next check sees the new one
    return {k: v for k, (_, kind, v) in newest.items() if kind == 1}
