"""Make a small uncompressed RGGB DNG gray ramp for simulator I/O checks only."""
import struct
import sys
from pathlib import Path

WIDTH, HEIGHT = 640, 480
tags = {}

def field(key, kind, values):
    if kind == 2:
        data = values.encode("ascii") + b"\0"
        count = len(data)
    elif kind in (5,10):
        code = "II" if kind == 5 else "ii"
        data = b"".join(struct.pack("<" + code, a,b) for a,b in values)
        count = len(values)
    else:
        data = struct.pack("<" + {1:"B",3:"H",4:"I"}[kind]*len(values), *values)
        count = len(values)
    tags[key] = kind, count, data

def layout():
    offset = 8 + 6 + 12 * len(tags)
    ifd, extra = bytearray(), bytearray()
    for key, (kind,count,b) in sorted(tags.items()):
        ifd.extend(struct.pack("<HHI", key,kind,count))
        if len(b) > 4:
            ifd.extend(struct.pack("<I",offset+len(extra)))
            extra.extend(b)
            if len(extra) % 2:
                extra.append(0)
        else:
            ifd.extend(b.ljust(4, b"\0"))
    return struct.pack("<2sHIH",b"II",42,8,len(tags)) + ifd + bytes(4) + extra

def chart():
    field(254,4,[0])
    field(256,4,[WIDTH])
    field(257,4,[HEIGHT])
    field(258,3,[16])
    field(259,3,[1])
    field(262,3,[32803])
    field(271,2,"Emulsion")
    field(272,2,"Synthetic chart")
    field(273,4,[0])
    field(274,3,[1])
    field(277,3,[1])
    field(278,4,[HEIGHT])
    field(279,4,[WIDTH*HEIGHT*2])
    field(284,3,[1])
    field(33421,3,[2,2])
    field(33422,1,[0,1,1,2])
    field(50706,1,[1,4,0,0])
    field(50707,1,[1,1,0,0])
    field(50708,2,"Emulsion Synthetic chart")
    field(50710,1,[0,1,2])
    field(50711,3,[1])
    field(50714,3,[0])
    field(50717,4,[16383])
    field(50719,4,[0,0])
    field(50720,4,[WIDTH,HEIGHT])
    field(50721,10,[(x,10000) for x in (32405,-15371,-4985,-9693,18760,415,556,-2040,10572)])
    field(50728,5,[(1,1)]*3)
    field(50778,3,[21])
    field(50829,4,[0,0,HEIGHT,WIDTH])
    field(273,4,[len(layout())])
    row = b"".join(struct.pack("<H", 128+(x*14900)//WIDTH) for x in range(WIDTH))
    return layout() + row*HEIGHT

if __name__ == "__main__":
    Path(sys.argv[1]).write_bytes(chart())
