#!/usr/bin/env python3
"""Prueba del relay con sockets TCP reales en localhost (python3 -I test_relay.py)."""
import asyncio
import os
import struct
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pokepeer_relay as R  # noqa: E402


async def ctl(reader):
    head = await asyncio.wait_for(reader.readexactly(5), 3)
    length, ftype = struct.unpack(">IB", head)
    return ftype, (await reader.readexactly(length - 1)).decode()


async def run():
    relay = R.Relay()
    server = await asyncio.start_server(relay.handle, "127.0.0.1", 0)
    port = server.sockets[0].getsockname()[1]
    ok = []

    # 1) crear sala, unirse con el codigo (en minusculas), y tuberia en ambos sentidos
    hr, hw = await asyncio.open_connection("127.0.0.1", port)
    hw.write(R.frame(R.ROOM_CREATE, "PKPR1|2.18"))
    t, code = await ctl(hr)
    assert t == R.ROOM_CODE and len(code) == 6 and set(code) <= set(R.ALPHABET), code
    gr, gw = await asyncio.open_connection("127.0.0.1", port)
    gw.write(R.frame(R.ROOM_JOIN, "PKPR1|2.18|" + code.lower()))
    assert await ctl(gr) == (R.ROOM_READY, "guest")
    assert await ctl(hr) == (R.ROOM_READY, "host")
    hello = struct.pack(">IB", 4, 1) + b"abc"      # un frame de sesion cualquiera
    t0 = time.monotonic()
    gw.write(hello); await gw.drain()
    assert await asyncio.wait_for(hr.readexactly(len(hello)), 3) == hello
    hw.write(b"pong-bytes"); await hw.drain()
    assert await asyncio.wait_for(gr.readexactly(10), 3) == b"pong-bytes"
    ok.append("emparejado y tuberia bidireccional (%.1f ms ida y vuelta local)" % ((time.monotonic() - t0) * 1000))

    # 2) cierre de un lado -> el otro recibe EOF
    gw.close()
    assert await asyncio.wait_for(hr.read(1), 3) == b""
    ok.append("cierre propagado")

    # 3) codigo invalido, version distinta, magic incorrecto
    for payload, esperado in (("PKPR1|2.18|ZZZZZZ", "no valido"),
                              ("XXXX|2.18|ZZZZZZ", "incompatible")):
        r, w = await asyncio.open_connection("127.0.0.1", port)
        w.write(R.frame(R.ROOM_JOIN, payload))
        t, msg = await ctl(r)
        assert t == R.ROOM_ERROR and esperado in msg, msg
        w.close()
    hr2, hw2 = await asyncio.open_connection("127.0.0.1", port)
    hw2.write(R.frame(R.ROOM_CREATE, "PKPR1|2.18"))
    _, code2 = await ctl(hr2)
    r, w = await asyncio.open_connection("127.0.0.1", port)
    w.write(R.frame(R.ROOM_JOIN, "PKPR1|2.19|" + code2))
    t, msg = await ctl(r)
    assert t == R.ROOM_ERROR and "version del juego distinta" in msg, msg
    ok.append("rechazos: codigo invalido, cliente incompatible, version distinta")

    # 4) el anfitrion se va antes de que llegue nadie -> la sala desaparece
    hw2.close()
    await asyncio.sleep(0.2)
    assert code2 not in relay.rooms
    ok.append("sala abandonada se borra")

    # 5) limite de intentos de union por IP
    errores = 0
    for _ in range(R.JOIN_ATTEMPTS_PER_MIN + 2):
        r, w = await asyncio.open_connection("127.0.0.1", port)
        w.write(R.frame(R.ROOM_JOIN, "PKPR1|2.18|AAAAAA"))
        _, msg = await ctl(r)
        errores += "demasiados intentos" in msg
        w.close()
    assert errores >= 1
    ok.append("limite de intentos por IP")

    server.close()
    await server.wait_closed()
    for line in ok:
        print("OK", line)
    print("RELAY: %d comprobaciones en verde" % len(ok))


asyncio.run(run())
