"""Write res/heights/hills.r16, hills around a flat middle: python3 tools/hills.py [side]"""
import math
import struct
import sys
from pathlib import Path

side = int(sys.argv[1]) if len(sys.argv) > 1 else 129


def height(x, z):
    """The height at a place of the square, x and z in [-1, 1]."""
    away = min(1.0, max(0.0, (math.hypot(x, z) - 0.25) / 0.6))
    away = away * away * (3.0 - 2.0 * away)
    waves = math.sin(5.1 * x + 0.7) * math.cos(4.3 * z) + 0.5 * math.sin(9.7 * z + 3.1 * x + 1.3)
    return away * (0.5 + waves / 3.0)


samples = [height(2 * i / (side - 1) - 1, 2 * j / (side - 1) - 1) for j in range(side) for i in range(side)]
low, high = min(samples), max(samples)
data = b"".join(struct.pack("<H", round((s - low) / (high - low) * 65535)) for s in samples)
Path(__file__).parent.parent.joinpath("res/heights/hills.r16").write_bytes(data)
