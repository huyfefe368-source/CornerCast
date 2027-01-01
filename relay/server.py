"""CornerCast relay, behind a TLS reverse proxy. Never log payloads or room IDs."""
import asyncio
import time
from collections import Counter

from websockets.exceptions import ConnectionClosed
from websockets.legacy.server import serve

rooms = {}
clients = Counter()


class Room:
    def __init__(self):
        self.peers = {}
        self.latest = asyncio.Queue(maxsize=8)

    def put(self, frame):
        if self.latest.full() or len(frame)==1:
            while not self.latest.empty():
                self.latest.get_nowait()
        self.latest.put_nowait(frame)


async def deliver(ws, room):
    await ws.send(b'\x00')
    while True:
        frame = await room.latest.get()
        await asyncio.wait_for(ws.send(frame), timeout=5)


async def feedback(ws, room):
    if 1 in room.peers:
        await room.peers[1].send(bytes(1))
    async for ack in ws:
        if not isinstance(ack, bytes) or len(ack) != 12:
            return
        if 1 in room.peers:
            await room.peers[1].send(ack)


async def handle(ws):
    ip = ws.request_headers.get('X-Forwarded-For', '').split(',')[-1].strip()
    if ws.path != '/cornercast/v1' or clients[ip] >= 8 or clients.total() >= 32:
        return await ws.close(1013)
    clients[ip] += 1
    room = None
    try:
        hello = await asyncio.wait_for(ws.recv(), 6)
        if not isinstance(hello, bytes) or len(hello) != 33 or hello[0] > 1:
            return await ws.close(1008)
        role, token = hello[0], hello[1:]
        room = rooms.setdefault(token, Room())
        if role in room.peers:
            return await ws.close(1008)
        room.peers[role] = ws
        if role == 0:
            sender = asyncio.create_task(deliver(ws, room))
            reader = asyncio.create_task(feedback(ws, room))
            try:
                await asyncio.wait([reader, sender], return_when=asyncio.FIRST_COMPLETED)
            finally:
                sender.cancel()
                reader.cancel()
                await asyncio.gather(sender, reader, return_exceptions=True)
        else:
            start, used = time.monotonic(), 0
            async for frame in ws:
                if not isinstance(frame, bytes) or len(frame) < 29:
                    return await ws.close(1008)
                if time.monotonic() - start >= 1:
                    start, used = time.monotonic(), 0
                used += len(frame)
                if used > 3_000_000:
                    return await ws.close(1008)
                if 0 in room.peers:
                    room.put(frame)
    except (ConnectionClosed, asyncio.TimeoutError):
        pass
    finally:
        clients[ip] -= 1
        if not clients[ip]:
            del clients[ip]
        if room and room.peers.get(role) is ws:
            del room.peers[role]
            room.put(b'\x00')
            if not room.peers:
                del rooms[token]


async def main():
    async with serve(handle, '127.0.0.1', 49171, compression=None, max_size=750000,
                     max_queue=2, ping_interval=15, ping_timeout=20, close_timeout=2):
        await asyncio.Future()


if __name__ == '__main__':
    asyncio.run(main())
