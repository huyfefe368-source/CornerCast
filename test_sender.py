"""Send a moving four-colour test pattern to CornerCast."""
import getpass
import hashlib
import unicodedata
import io
import os
import socket
import sys
import time

from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from PIL import Image, ImageDraw


def packet(cipher, i):
    image = Image.new("RGB", (640, 360))
    draw = ImageDraw.Draw(image)
    for j, color in enumerate(["red", "green", "blue", "orange"]):
        x, y = j % 2 * 320, j // 2 * 180
        draw.rectangle((x, y, x + 319, y + 179), fill=color)
    draw.line((i % 640, 0, i % 640, 359), fill="white", width=6)
    buf = io.BytesIO()
    image.save(buf, "JPEG")
    nonce = os.urandom(12)
    body = nonce + cipher.encrypt(nonce, buf.getvalue(), None)
    return len(body).to_bytes(4, "big") + body


if __name__ == "__main__":
    code = unicodedata.normalize("NFC",getpass.getpass("Mã phát: "))
    aes = AESGCM(hashlib.pbkdf2_hmac("sha256",code.encode(),b"CornerCast/v3",100000,16))
    with socket.create_connection((sys.argv[1], 49170), 5) as sock:
        for index in range(900):
            sock.sendall(packet(aes, index))
            time.sleep(1 / 30)
