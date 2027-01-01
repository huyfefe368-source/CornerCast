"""Generate and verify an encrypted H.264 stream through the production relay."""
import asyncio
import math
from hashlib import sha256
from os import urandom
from statistics import median
from subprocess import check_output
from time import monotonic

from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from websockets import connect

URL = "wss://125-253-114-239.sslip.io/cornercast/v1"
AUD = b'\x00\x00\x00\x01\x09'


async def main():
    source = check_output("ffmpeg -loglevel error -f lavfi -i testsrc2=size=1280x720:rate=60 -frames:v 120 -c:v libx264 -profile:v baseline -tune zerolatency -preset ultrafast -b:v 4M -x264-params aud=1:keyint=60 -f h264 -".split())
    frames = source.split(AUD)[1:]
    assert len(frames)==120
    key = urandom(16)
    aes = AESGCM(key)
    token = sha256(key).digest()
    received = bytearray()
    sent = {}
    times = []
    window = 6
    base = 1.0
    available = asyncio.Event()
    available.set()
    started = monotonic()
    async with connect(URL) as rx, connect(URL) as other, connect(URL) as tx:
        await rx.send(b'\0'+token)
        await other.send(b'\0'+urandom(32))
        assert await rx.recv()==await other.recv()==bytes(1)
        await tx.send(b'\1'+token)

        async def send():
            for i, frame in enumerate(frames):
                while len(sent) >= window:
                    available.clear()
                    await available.wait()
                nonce = urandom(12)
                data = bytes([int(i%60==0),5,0,2,208])+AUD+frame
                sent[nonce] = monotonic()
                await tx.send(nonce+aes.encrypt(nonce,data,None))
                await asyncio.sleep(max(0,1/60 - (monotonic()-sent.get(nonce,monotonic()))))

        async def receive():
            for _ in frames:
                packet = await rx.recv()
                received.extend(aes.decrypt(packet[:12],packet[12:],None)[5:])
                await rx.send(packet[:12])

        async def acknowledge():
            nonlocal base, window
            for _ in frames:
                nonce = await tx.recv()
                times.append((monotonic()-sent.pop(nonce))*1000)
                base = min(times[-1]/1000,base+0.00001)
                window = max(3,min(48,int(math.ceil(base*60))+2))
                available.set()

        await asyncio.wait_for(asyncio.gather(send(), receive(), acknowledge()), 45)
        print(f"Verified throughput {len(times)/(monotonic()-started):.1f} fps including startup and final acknowledgements")
        assert source==received
        await tx.close()
        assert await rx.recv()==bytes(1)
        try:
            await asyncio.wait_for(other.recv(),0.5)
            raise AssertionError("room leak")
        except asyncio.TimeoutError:
            pass
    check_output("ffmpeg -loglevel error -xerror -f h264 -i - -f null -".split(),input=received)
    print(f"{len(times)} frames, no cross-room delivery, ACK median {median(times):.1f} ms, p95 {sorted(times)[113]:.1f} ms")


asyncio.run(main())
