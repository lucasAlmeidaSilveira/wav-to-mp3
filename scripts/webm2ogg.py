"""Reempacota a trilha Opus de um WebM (sem lacing) num arquivo Ogg Opus (RFC 7845).
Uso: python3 scripts/webm2ogg.py entrada.webm saida.opus [pre-skip]
Gerou o fixture Tests/AudioConverterCoreTests/Fixtures/voice.opus (pre-skip 312, como no WhatsApp)
a partir de uma gravação WebM do MediaRecorder do Chrome.
Só para gerar fixtures de teste."""
import struct, sys

def vint(b, p, keep_marker=False):
    first = b[p]
    n = 8 - first.bit_length() + 1
    v = first if keep_marker else first & ((1 << (8 - n)) - 1)
    unknown = v == (1 << (8 - n)) - 1 and not keep_marker
    for i in range(1, n):
        v = (v << 8) | b[p + i]
        unknown = unknown and b[p + i] == 0xFF
    return v, n, unknown

DESCEND = {0x18538067, 0x1F43B675, 0x1654AE6B, 0xAE, 0xE1, 0xA0}

def demux(b):
    p, head, packets = 0, None, []
    while p < len(b):
        eid, n, _ = vint(b, p, True); p += n
        size, n, unknown = vint(b, p); p += n
        if eid in DESCEND or unknown:
            continue
        body = b[p:p + size]; p += size
        if eid == 0x63A2:
            head = body
        elif eid in (0xA3, 0xA1):
            _, tn, _ = vint(body, 0)
            flags = body[tn + 2]
            assert (flags >> 1) & 3 == 0, "lacing não suportado aqui"
            packets.append(body[tn + 3:])
    return head, packets

def crc32_ogg(data):
    crc = 0
    for byte in data:
        crc ^= byte << 24
        for _ in range(8):
            crc = ((crc << 1) ^ 0x04C11DB7) if crc & 0x80000000 else (crc << 1)
            crc &= 0xFFFFFFFF
    return crc

def page(packets, granule, seq, flags, serial=0x1234ABCD):
    lacing = b""
    for pk in packets:
        lacing += b"\xff" * (len(pk) // 255) + bytes([len(pk) % 255])
    assert len(lacing) <= 255
    hdr = b"OggS" + bytes([0, flags]) + struct.pack("<qIII", granule, serial, seq, 0) + bytes([len(lacing)]) + lacing
    data = hdr + b"".join(packets)
    crc = crc32_ogg(data)
    return data[:22] + struct.pack("<I", crc) + data[26:]

def opus_samples(pk):
    toc = pk[0]; cfg, code = toc >> 3, toc & 3
    frame = [480, 960, 1920, 2880][cfg & 3] if cfg < 12 else ([480, 960][cfg & 1] if cfg < 16 else [120, 240, 480, 960][cfg & 3])
    return frame * (1 if code == 0 else (pk[1] & 0x3F if code == 3 else 2))

def main(src, dst):
    b = open(src, "rb").read()
    head, packets = demux(b)
    if len(sys.argv) > 3:  # sobrescreve o pre-skip (o WhatsApp usa 312)
        head = head[:10] + struct.pack("<H", int(sys.argv[3])) + head[12:]
    pre_skip = struct.unpack("<H", head[10:12])[0]
    tags = b"OpusTags" + struct.pack("<I", 7) + b"fixture" + struct.pack("<I", 0)
    out = [page([head], 0, 0, 0x02), page([tags], 0, 1, 0)]
    seq, granule, i = 2, 0, 0
    # granule final = pre-skip + duração real; corta 5 ms do último pacote para testar o corte do fim
    total = sum(opus_samples(p) for p in packets)
    while i < len(packets):
        group = packets[i:i + 25]; i += len(group)
        granule += sum(opus_samples(p) for p in group)
        last = i >= len(packets)
        out.append(page(group, granule - (240 if last else 0), seq, 0x04 if last else 0)); seq += 1
    open(dst, "wb").write(b"".join(out))
    print(f"{len(packets)} pacotes, pre-skip {pre_skip}, {total} amostras")

main(sys.argv[1], sys.argv[2])

