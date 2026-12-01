#!/usr/bin/env python3
"""PokePeer relay - prototipo de referencia (Python 3 stdlib, sin dependencias).

Empareja a dos jugadores por un codigo de sala corto y despues reenvia los
bytes tal cual. El juego solo hace conexiones TCP SALIENTES a este servidor:
no abre puertos, no instala nada y no escribe IPs (ver docs/conexion-sin-friccion.md).

Fase de control con el MISMO framing que src/p2p/core.rb:
    [4 bytes big-endian: len(payload)+1][1 byte: tipo][payload]

    cliente -> relay  100 ROOM_CREATE  payload = "PKPR1|<version juego>"
    cliente -> relay  101 ROOM_JOIN    payload = "PKPR1|<version juego>|<CODIGO>"
    relay -> cliente  102 ROOM_CODE    payload = "<CODIGO>"     (solo al creador)
    relay -> cliente  103 ROOM_READY   payload = "host"|"guest"
    relay -> cliente  104 ROOM_ERROR   payload = motivo legible

Tras ROOM_READY el relay es una tuberia de bytes: la sesion de siempre
(HELLO/WELCOME/PING) viaja extremo a extremo sin cambios.
"""
import argparse
import asyncio
import logging
import secrets
import struct
import time

MAGIC = "PKPR1"
ROOM_CREATE, ROOM_JOIN, ROOM_CODE, ROOM_READY, ROOM_ERROR = 100, 101, 102, 103, 104
ALPHABET = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"  # sin 0/O ni 1/I
CODE_LEN = 6

CONTROL_TIMEOUT = 10.0      # s para mandar el primer frame
ROOM_TTL = 600.0            # s que una sala espera al invitado
MAX_CONTROL_FRAME = 256     # bytes; la fase de control es diminuta
MAX_ROOMS_PER_IP = 3
JOIN_ATTEMPTS_PER_MIN = 20  # por IP: adivinar un codigo de 32^6 es inviable
PAIR_MAX_SECONDS = 6 * 3600
PAIR_RATE_BYTES = 64 * 1024  # por segundo y sentido; el juego usa < 1 KB/s

log = logging.getLogger("pokepeer-relay")


def frame(ftype, payload=b""):
    if isinstance(payload, str):
        payload = payload.encode("utf-8")
    return struct.pack(">IB", len(payload) + 1, ftype) + payload


async def read_frame(reader, limit=MAX_CONTROL_FRAME):
    head = await reader.readexactly(5)
    length, ftype = struct.unpack(">IB", head)
    if length < 1 or length > limit:
        raise ValueError("frame de control invalido")
    payload = await reader.readexactly(length - 1)
    return ftype, payload.decode("utf-8", "replace")


class Room:
    def __init__(self, code, game, ip, writer):
        self.code = code
        self.game = game
        self.ip = ip
        self.created = time.monotonic()
        self.host_writer = writer
        self.paired = asyncio.get_running_loop().create_future()


class Relay:
    def __init__(self):
        self.rooms = {}
        self.join_log = {}
        self.stats = {"rooms": 0, "pairs": 0, "rejected": 0}

    def new_code(self):
        while True:
            code = "".join(secrets.choice(ALPHABET) for _ in range(CODE_LEN))
            if code not in self.rooms:
                return code

    def rooms_of(self, ip):
        return sum(1 for r in self.rooms.values() if r.ip == ip)

    def join_allowed(self, ip):
        now = time.monotonic()
        recent = [t for t in self.join_log.get(ip, []) if now - t < 60.0]
        recent.append(now)
        self.join_log[ip] = recent
        return len(recent) <= JOIN_ATTEMPTS_PER_MIN

    def expire(self):
        now = time.monotonic()
        for code, room in list(self.rooms.items()):
            if now - room.created > ROOM_TTL and not room.paired.done():
                room.paired.cancel()
                self.rooms.pop(code, None)

    async def handle(self, reader, writer):
        ip = (writer.get_extra_info("peername") or ("?",))[0]
        try:
            ftype, payload = await asyncio.wait_for(read_frame(reader), CONTROL_TIMEOUT)
            parts = payload.split("|")
            if len(parts) < 2 or parts[0] != MAGIC:
                return await self.fail(writer, "cliente o version de relay incompatible")
            game = parts[1]
            if ftype == ROOM_CREATE:
                await self.create(reader, writer, ip, game)
            elif ftype == ROOM_JOIN and len(parts) == 3:
                await self.join(reader, writer, ip, game, parts[2].strip().upper())
            else:
                await self.fail(writer, "mensaje inesperado")
        except (asyncio.TimeoutError, asyncio.IncompleteReadError, ValueError, ConnectionError):
            pass
        finally:
            if not writer.is_closing():
                writer.close()

    async def fail(self, writer, reason):
        self.stats["rejected"] += 1
        writer.write(frame(ROOM_ERROR, reason))
        await writer.drain()

    async def create(self, reader, writer, ip, game):
        self.expire()
        if self.rooms_of(ip) >= MAX_ROOMS_PER_IP:
            return await self.fail(writer, "demasiadas salas abiertas desde esta conexion")
        room = Room(self.new_code(), game, ip, writer)
        self.rooms[room.code] = room
        self.stats["rooms"] += 1
        writer.write(frame(ROOM_CODE, room.code))
        await writer.drain()
        log.info("sala %s creada (%s)", room.code, game)
        # Si el anfitrion se va antes de que llegue el invitado, se cierra la
        # sala: el lector detecta EOF mientras esperamos al emparejamiento.
        eof = asyncio.ensure_future(reader.read(1))
        done, _ = await asyncio.wait({eof, room.paired}, timeout=ROOM_TTL,
                                     return_when=asyncio.FIRST_COMPLETED)
        if room.paired in done and not room.paired.cancelled():
            guest_reader, guest_writer = room.paired.result()
            early = eof.result() if eof.done() else b""
            if not eof.done():
                eof.cancel()
            await self.pipe(reader, writer, guest_reader, guest_writer, early)
        else:
            eof.cancel()
            self.rooms.pop(room.code, None)
            if not room.paired.done():
                room.paired.cancel()
            if not writer.is_closing():
                try:
                    await self.fail(writer, "la sala caduco sin invitado")
                except ConnectionError:
                    pass

    async def join(self, reader, writer, ip, game, code):
        if not self.join_allowed(ip):
            return await self.fail(writer, "demasiados intentos; espera un minuto")
        self.expire()
        room = self.rooms.get(code)
        if room is None or room.paired.done():
            return await self.fail(writer, "codigo de sala no valido o caducado")
        if room.game != game:
            return await self.fail(writer, "version del juego distinta: sala=%s tu=%s" % (room.game, game))
        self.rooms.pop(code, None)
        self.stats["pairs"] += 1
        room.host_writer.write(frame(ROOM_READY, "host"))
        writer.write(frame(ROOM_READY, "guest"))
        await writer.drain()
        log.info("sala %s emparejada", code)
        room.paired.set_result((reader, writer))
        # El anfitrion ejecuta la tuberia; el invitado espera a que acabe.
        await self.wait_closed(writer)

    async def wait_closed(self, writer):
        while not writer.is_closing():
            await asyncio.sleep(1.0)

    async def pipe(self, r1, w1, r2, w2, early=b""):
        start = time.monotonic()

        async def copy(src, dst, first=b""):
            if first:
                dst.write(first)
            window_start, sent = time.monotonic(), 0
            while time.monotonic() - start < PAIR_MAX_SECONDS:
                data = await src.read(16384)
                if not data:
                    break
                sent += len(data)
                elapsed = time.monotonic() - window_start
                if elapsed >= 1.0:
                    window_start, sent = time.monotonic(), len(data)
                elif sent > PAIR_RATE_BYTES:
                    await asyncio.sleep(1.0 - elapsed)
                    window_start, sent = time.monotonic(), 0
                dst.write(data)
                await dst.drain()

        tasks = [asyncio.ensure_future(copy(r1, w2, early)), asyncio.ensure_future(copy(r2, w1))]
        await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
        for task in tasks:
            task.cancel()
        for w in (w1, w2):
            if not w.is_closing():
                w.close()


async def main(host, port):
    relay = Relay()
    server = await asyncio.start_server(relay.handle, host, port, reuse_address=True)
    log.info("escuchando en %s:%d", host, port)
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="PokePeer relay (prototipo)")
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=45690)
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s")
    asyncio.run(main(args.host, args.port))
