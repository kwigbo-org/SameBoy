"""Read a SameBoy frame recording (.sbrec): the reference reader for the format in
docs/tads/frame-recording.md. Standard library only.

Usage:
  python3 read_sbrec.py <file.sbrec>                  summary, and a check that numbers don't skip
  python3 read_sbrec.py <file.sbrec> --list           one line per record
  python3 read_sbrec.py <file.sbrec> --png <n> <out>  write frame number n's picture as a PNG
                                                      (a kind-1 record shows the last picture before it)
Exit status: 0 if the numbers are consecutive and every record reads, 1 otherwise.
"""
import struct
import sys
import zlib

HEADER = struct.Struct("<8sIIQII")   # magic, version, flags, first frame, pixel format, reserved
RECORD = struct.Struct("<QQBBHHHI")  # frame, audio samples, kind, flags, width, height, reserved, length
KIND_PICTURE, KIND_SAME = 0, 1
FLAG_NUMBERED_BY_PORT = 1
FLAG_LCD_OFF = 2


class Record:
    def __init__(self, frame, samples, kind, flags, width, height, payload):
        self.frame, self.samples, self.kind, self.flags = frame, samples, kind, flags
        self.width, self.height, self.payload = width, height, payload

    def rgb(self):
        """The picture as width * height * 3 bytes, or None for a kind-1 record."""
        return zlib.decompress(self.payload) if self.kind == KIND_PICTURE else None


def read(path):
    """Returns (header dict, list of records). A cut-off last record is ignored."""
    with open(path, "rb") as f:
        data = f.read()
    magic, version, flags, first, pixel_format, _ = HEADER.unpack_from(data, 0)
    if magic != b"SBFRAMES" or version != 1 or pixel_format != 1:
        raise SystemExit(f"not a version-1 RGB888 .sbrec: {magic!r} v{version} format {pixel_format}")
    header = {"first_frame": first, "numbered_by_port": bool(flags & FLAG_NUMBERED_BY_PORT),
              "audio": bool(flags & 2)}
    records = []
    offset = HEADER.size
    while offset + RECORD.size <= len(data):
        frame, samples, kind, rflags, width, height, _, length = RECORD.unpack_from(data, offset)
        start = offset + RECORD.size
        if start + length > len(data):
            break  # still being written, or cut off
        records.append(Record(frame, samples, kind, rflags, width, height, data[start:start + length]))
        offset = start + length
    return header, records


def png(width, height, rgb):
    """A minimal 8-bit RGB PNG."""
    rows = b"".join(b"\0" + rgb[y * width * 3:(y + 1) * width * 3] for y in range(height))

    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) +
            chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    header, records = read(sys.argv[1])

    if "--png" in sys.argv:
        i = sys.argv.index("--png")
        wanted, out = int(sys.argv[i + 1]), sys.argv[i + 2]
        last = None
        for record in records:
            if record.kind == KIND_PICTURE:
                last = record
            if record.frame == wanted:
                if not last:
                    raise SystemExit(f"no picture at or before frame {wanted}")
                with open(out, "wb") as f:
                    f.write(png(last.width, last.height, last.rgb()))
                print(f"frame {wanted} -> {out} ({last.width}x{last.height}, from record {last.frame})")
                return 0
        raise SystemExit(f"frame {wanted} isn't in the recording")

    if "--list" in sys.argv:
        for r in records:
            kind = "picture" if r.kind == KIND_PICTURE else "same"
            lcd = " lcd-off" if r.flags & FLAG_LCD_OFF else ""
            print(f"{r.frame:10} {kind:7} {r.width}x{r.height} {len(r.payload):6} B samples {r.samples}{lcd}")

    ok = True
    for r in records:
        if r.kind == KIND_PICTURE:
            try:
                if len(r.rgb()) != r.width * r.height * 3:
                    print(f"frame {r.frame}: picture is the wrong size")
                    ok = False
            except zlib.error as e:
                print(f"frame {r.frame}: {e}")
                ok = False
    gaps = [(a.frame, b.frame) for a, b in zip(records, records[1:]) if b.frame != a.frame + 1]
    if records and records[0].frame != header["first_frame"]:
        print(f"first record is frame {records[0].frame}, header says {header['first_frame']}")
        ok = False
    if records and records[0].kind != KIND_PICTURE:
        print("first record has no picture")
        ok = False
    if gaps:
        print(f"{len(gaps)} gaps in the frame numbers, e.g. {gaps[:5]}")
        ok = False
    pictures = [r for r in records if r.kind == KIND_PICTURE]
    sizes = sorted({(r.width, r.height) for r in pictures})
    average = sum(len(r.payload) + RECORD.size for r in records) / len(records) if records else 0
    numbering = "the port's FRAME" if header["numbered_by_port"] else "from 0"
    print(f"{len(records)} records, frames {records[0].frame if records else '-'}..{records[-1].frame if records else '-'}"
          f" (numbered by {numbering}); {len(pictures)} pictures, {len(records) - len(pictures)} same-as-previous;"
          f" sizes {sizes}; {average / 1024:.2f} KB per record on average"
          f"; {'OK' if ok else 'PROBLEMS'}")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
