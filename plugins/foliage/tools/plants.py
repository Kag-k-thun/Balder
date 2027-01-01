#!/usr/bin/env python3
"""Write the plants of the foliage plugin as .gltf files, a mesh by plant with its images, each standing on the origin, its height 1 metre.

    python3 plants.py <directory>

The cards of leaves face away from the middle of the crown, their normals doing the same, for a crown to be lit as a volume.
Everything is drawn from fixed seeds: the same files come out each time.
"""

import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw


# how much light goes through a vein, out of 255
VEIN = 70

# the colour the light takes as it goes through a leaf, which stops the blue more than it reflects it
THROUGH = [1.0, 0.95, 0.45]


class Part:
    """The triangles of a material, how much of the light goes through it (the translucency of Balder) and the map of
    it, dark on its veins."""

    def __init__(self, name, colour=(1.0, 1.0, 1.0), image=None, roughness=0.9, file=None, through=0.0, veins=None):
        self.name, self.colour, self.image, self.roughness, self.file = name, colour, image, roughness, file
        self.through, self.veins = through, veins
        self.positions, self.normals, self.uvs, self.indices = [], [], [], []

    def add(self, points, normals, uvs, faces):
        first = len(self.positions)
        self.positions += [tuple(p) for p in points]
        self.normals += [tuple(np.asarray(n) / np.linalg.norm(n)) for n in normals]
        self.uvs += [tuple(u) for u in uvs]
        self.indices += [first + i for f in faces for i in f]


def write(path, parts):
    """Write the parts of a mesh, its feet at 0 and its top at 1."""
    top = max(p[1] for part in parts for p in part.positions)
    blob, views, accessors, images, textures, materials, primitives = b"", [], [], [], [], [], []

    def view(data, target=None):
        nonlocal blob
        blob += b"\0" * (-len(blob) % 4)
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)} | ({"target": target} if target else {}))
        blob += data
        return len(views) - 1

    for part in parts:
        at = (np.asarray(part.positions) / top).astype(np.float32)
        attributes = {}
        for name, data, kind in (("POSITION", at, "VEC3"), ("NORMAL", np.asarray(part.normals, np.float32), "VEC3"),
                                 ("TEXCOORD_0", np.asarray(part.uvs, np.float32), "VEC2")):
            accessors.append({"bufferView": view(data.tobytes(), 34962), "componentType": 5126, "count": len(data), "type": kind}
                             | ({"min": at.min(0).tolist(), "max": at.max(0).tolist()} if name == "POSITION" else {}))
            attributes[name] = len(accessors) - 1

        indices = np.asarray(part.indices, np.uint32)
        accessors.append({"bufferView": view(indices.tobytes(), 34963), "componentType": 5125, "count": len(indices), "type": "SCALAR"})
        surface = {"baseColorFactor": [*part.colour, 1.0], "metallicFactor": 0.0, "roughnessFactor": part.roughness}
        material = {"name": part.name, "pbrMetallicRoughness": surface}
        if part.image is not None:
            name = part.file or f"{Path(path).stem}_{part.name}.png"
            part.image.save(Path(path).with_name(name), "PNG", optimize=True)
            images.append({"uri": name})
            textures.append({"source": len(images) - 1, "sampler": 0})
            surface["baseColorTexture"] = {"index": len(textures) - 1}
            material |= {"doubleSided": True}
            if part.image.mode == "RGBA":
                material |= {"alphaMode": "MASK", "alphaCutoff": 0.5}

        if part.through > 0:
            material |= {"extras": {"translucency": part.through, "translucency-color": THROUGH}}
            if part.veins is not None:
                name = f"{Path(part.file).stem if part.file else Path(path).stem + '_' + part.name}_veins.png"
                part.veins.save(Path(path).with_name(name), "PNG", optimize=True)
                material["extras"] |= {"translucency-map": name}

        materials.append(material)
        primitives.append({"attributes": attributes, "indices": len(accessors) - 1, "material": len(materials) - 1})

    name = Path(path).stem
    gltf = {"asset": {"version": "2.0", "generator": "plants.py"}, "scene": 0, "scenes": [{"nodes": [0]}],
            "nodes": [{"mesh": 0, "name": name}], "meshes": [{"name": name, "primitives": primitives}], "materials": materials,
            "accessors": accessors, "bufferViews": views, "buffers": [{"uri": f"{name}.bin", "byteLength": len(blob)}]}
    if images:
        gltf |= {"images": images, "textures": textures, "samplers": [{"magFilter": 9729, "minFilter": 9987}]}

    Path(path).with_suffix(".bin").write_bytes(blob)
    Path(path).write_text(json.dumps(gltf, separators=(",", ":")) + "\n")
    print(f"{path}: {sum(len(p.indices) for p in parts) // 3} triangles")


def blurred(texels, radius):
    """The average of the texels in a square around each."""
    for axis in (0, 1):
        pad = [(0, 0)] * texels.ndim
        pad[axis] = (radius + 1, radius)
        sums = np.cumsum(np.pad(texels, pad), axis=axis, dtype=np.float64)
        size = texels.shape[axis]
        texels = np.take(sums, range(2 * radius + 1, size + 2 * radius + 1), axis) - np.take(sums, range(size), axis)

    return texels / (2 * radius + 1) ** 2


def spread(image):
    """Give the holes of an image the colour of what is around them, for its smaller levels to have no dark edge."""
    alpha = np.asarray(image)[..., 3]
    colour, held = np.asarray(image)[..., :3].astype(np.float32), (alpha > 0).astype(np.float32)[..., None]
    total, weight = colour * held, held
    for radius in (2, 8, 32):
        near, share = blurred(total, radius), blurred(weight, radius)
        filled = np.where(share > 1e-4, near / np.maximum(share, 1e-4), 0.0)
        total, weight = np.where(weight > 0, total, filled), np.where((weight > 0) | (share > 1e-4), 1.0, 0.0).astype(np.float32)

    return Image.fromarray(np.dstack([np.clip(total, 0, 255).astype(np.uint8), alpha]), "RGBA")


def leaves(seed, light, dark, count, length, width, needles=False, size=256):
    """An image of a spray of leaves around its middle, and how much light goes through it: less where the veins are."""
    rng, scale = np.random.default_rng(seed), 4
    image = Image.new("RGBA", (size * scale,) * 2, (0, 0, 0, 0))
    thin = Image.new("L", image.size, 255)
    draw, veins, half = ImageDraw.Draw(image), ImageDraw.Draw(thin), size * scale / 2
    rng_veins = np.random.default_rng(seed + 1000)
    for i in range(count):
        turn, far = rng.uniform(0, 2 * math.pi), math.sqrt(rng.uniform(0, 1)) * (0.72 if not needles else 0.62)
        middle = np.array([math.cos(turn), math.sin(turn)]) * far * half + half
        lean = turn + rng.normal(0, 0.7)
        along, side = np.array([math.cos(lean), math.sin(lean)]), np.array([-math.sin(lean), math.cos(lean)])
        long, wide = length * half * rng.uniform(0.7, 1.2), width * half * rng.uniform(0.7, 1.2)
        shape = [middle + along * long * t + side * wide * w for t, w in
                 ((-0.5, 0), (-0.2, 0.42), (0.15, 0.4), (0.5, 0), (0.15, -0.4), (-0.2, -0.42))]
        tone = np.array(dark) + (np.array(light) - np.array(dark)) * (0.55 * i / count + rng.uniform(0, 0.45))
        draw.polygon([tuple(p) for p in shape], fill=(*(int(c) for c in tone), 255))
        draw.line([tuple(middle - along * long * 0.45), tuple(middle + along * long * 0.45)], fill=(*(int(c * 0.82) for c in tone), 255), width=scale)

        # a leaf hides the veins of those under it; each of its own goes from the one in its middle to its edge
        veins.polygon([tuple(p) for p in shape], fill=int(rng_veins.uniform(205, 255)))
        veins.line([tuple(middle - along * long * 0.48), tuple(middle + along * long * 0.45)], fill=VEIN, width=2 * scale)
        if not needles:
            for t in (-0.28, -0.1, 0.08, 0.25):
                for w in (-1, 1):
                    foot = middle + along * long * t
                    veins.line([tuple(foot), tuple(foot + along * long * 0.14 + side * wide * w * (0.34 - abs(t) * 0.5))], fill=VEIN, width=scale)

    return spread(image.resize((size, size), Image.LANCZOS)), thin.resize((size, size), Image.LANCZOS)


def veined(images):
    """What leaves gives, as a part takes it."""
    return dict(zip(("image", "veins"), images))


def gradient(foot, top, size=64):
    """An image from the colour of the foot of a blade, at the bottom, to the one of its top."""
    t = np.linspace(1, 0, size)[:, None, None]
    return Image.fromarray(np.broadcast_to(np.array(foot) * (1 - t) + np.array(top) * t, (size, 8, 3)).astype(np.uint8), "RGB")


def ribs(size=64):
    """How much light goes through a blade of grass: less along its middle, and at its foot where it is thick."""
    across, up = np.meshgrid(np.linspace(-1, 1, size), np.linspace(1, 0, size))
    thin = 1 - 0.7 * np.exp(-(across / 0.12) ** 2) - 0.18 * (0.5 + 0.5 * np.cos(across * 6 * math.pi)) * (abs(across) > 0.2)
    return Image.fromarray((255 * thin * (0.45 + 0.55 * np.clip(up / 0.5, 0, 1))).astype(np.uint8), "L")


def blades(part, rng, count, radius, height, width):
    """Blades of grass bending outwards, their normals mostly up for them to be lit as the ground is."""
    for i in range(count):
        turn, far = 2 * math.pi * (i + rng.uniform(0, 0.8)) / count, radius * math.sqrt(rng.uniform(0.02, 1))
        out = np.array([math.cos(turn), 0, math.sin(turn)])
        facing = turn + rng.uniform(-0.9, 0.9)
        side = np.array([-math.sin(facing), 0, math.cos(facing)])
        tall, bend, wide = height * rng.uniform(0.6, 1.0), rng.uniform(0.12, 0.5), width * rng.uniform(0.7, 1.1)
        foot, normal, points, uvs = out * far, np.array([0, 1.0, 0]) + out * 0.35, [], []
        for t, w in ((0.0, 1.0), (0.45, 0.8), (1.0, 0.0)):
            at = foot + np.array([0, tall * t, 0]) + out * bend * tall * t * t
            points += [at - side * wide * w / 2, at + side * wide * w / 2] if w else [at]
            uvs += [(0, 1 - t), (1, 1 - t)] if w else [(0.5, 0.0)]
        part.add(points, [normal] * 5, uvs, [(0, 2, 1), (1, 2, 3), (2, 4, 3)])


def card(part, middle, normal, size, rng, light):
    """A square of leaves, facing a direction, lit along another."""
    normal = np.asarray(normal) / np.linalg.norm(normal)
    side = np.cross(normal, [0.0, 1.0, 0.0] if abs(normal[1]) < 0.9 else [1.0, 0.0, 0.0])
    side /= np.linalg.norm(side)
    up, turn = np.cross(side, normal), rng.uniform(-0.6, 0.6)
    a, b = side * math.cos(turn) + up * math.sin(turn), up * math.cos(turn) - side * math.sin(turn)
    points = [middle + (a * u + b * v) * size / 2 for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    face = np.cross(points[1] - points[0], points[2] - points[0])
    order = [(0, 1, 2), (0, 2, 3)] if face @ normal > 0 else [(0, 2, 1), (0, 3, 2)]
    part.add(points, [light] * 4, [(0, 1), (1, 1), (1, 0), (0, 0)], order)


def tube(part, points, radii, sides=7, stretch=3.0):
    """A branch through points, thinner and thinner."""
    rings, normals, uvs, faces = [], [], [], []
    for i, (p, r) in enumerate(zip(points, radii)):
        along = np.asarray(points[min(i + 1, len(points) - 1)]) - np.asarray(points[max(i - 1, 0)])
        along /= np.linalg.norm(along)
        a = np.cross(along, [0.0, 0.0, 1.0])
        a /= np.linalg.norm(a)
        b = np.cross(along, a)
        for s in range(sides + 1):
            t = 2 * math.pi * s / sides
            out = a * math.cos(t) + b * math.sin(t)
            rings.append(np.asarray(p) + out * r)
            normals.append(out)
            uvs.append((s / sides * 2, i * stretch / len(points)))
    for i in range(len(points) - 1):
        for s in range(sides):
            q = i * (sides + 1) + s
            faces += [(q, q + sides + 1, q + 1), (q + 1, q + sides + 1, q + sides + 2)]

    outward = np.cross(rings[faces[0][1]] - rings[faces[0][0]], rings[faces[0][2]] - rings[faces[0][0]]) @ normals[0]
    part.add(rings, normals, uvs, faces if outward > 0 else [(a, c, b) for a, b, c in faces])


def crown(part, rng, count, middle, radii, size, low=-0.7):
    """Cards of leaves over an egg, facing away from its middle."""
    for i in range(count):
        y = 1 - (i + 0.5) / count * (1 - low)
        turn, ring = i * math.pi * (3 - math.sqrt(5)), math.sqrt(max(1 - y * y, 0))
        out = np.array([ring * math.cos(turn), y, ring * math.sin(turn)])
        at = np.asarray(middle) + out * radii * rng.uniform(0.62, 0.95)
        light = out / radii
        card(part, at, light / np.linalg.norm(light) + rng.normal(0, 0.35, 3), size * rng.uniform(0.8, 1.15), rng, light + np.array([0, 0.25, 0]))


BARK = (0.23, 0.16, 0.11)


def grass():
    part = Part("blades", image=gradient((44, 62, 20), (138, 164, 62)), veins=ribs(), through=0.5)
    blades(part, np.random.default_rng(3), 14, 0.42, 1.0, 0.085)
    return [part]


def flowers():
    rng = np.random.default_rng(8)
    stems = Part("stems", image=gradient((44, 66, 22), (112, 148, 58)), veins=ribs(), through=0.5)
    blades(stems, rng, 9, 0.3, 0.72, 0.07)
    petals = Part("petals", **veined(leaves(12, (250, 236, 160), (236, 190, 60), 26, 0.5, 0.3, size=64)), through=0.5)
    for i in range(4):
        turn = i * 1.7 + 0.4
        at = np.array([math.cos(turn) * 0.24, rng.uniform(0.78, 0.96), math.sin(turn) * 0.24])
        tube(stems, [at * [0.5, 0, 0.5], at], [0.012, 0.008], sides=3)
        card(petals, at, np.array([math.cos(turn) * 0.5, 1.0, math.sin(turn) * 0.5]), 0.2, rng, np.array([0, 1.0, 0]))
    return [stems, petals]


def bush():
    rng = np.random.default_rng(5)
    part = Part("leaves", **veined(leaves(5, (112, 142, 62), (34, 58, 26), 150, 0.3, 0.17)), through=0.5)
    crown(part, rng, 34, (0, 0.42, 0), np.array([0.5, 0.46, 0.5]), 0.5, low=-0.6)
    return [part]


def broadleaf():
    rng = np.random.default_rng(11)
    wood = Part("bark", BARK)
    tube(wood, [(0, -0.02, 0), (0.01, 0.2, 0.01), (-0.01, 0.42, 0.0), (0.02, 0.72, 0.01)], [0.036, 0.024, 0.018, 0.006])
    for i in range(5):
        turn, y = i * 2.4, 0.34 + 0.06 * i
        out = np.array([math.cos(turn), 0.75, math.sin(turn)])
        tube(wood, [(0, y, 0), out * [0.11, 0.11, 0.11] + [0, y, 0], out * [0.23, 0.24, 0.23] + [0, y, 0]], [0.012, 0.008, 0.003], sides=5)

    part = Part("leaves", **veined(leaves(7, (124, 150, 62), (40, 66, 28), 190, 0.24, 0.14)), through=0.5)
    crown(part, rng, 74, (0.01, 0.66, 0.01), np.array([0.3, 0.32, 0.3]), 0.27, low=-0.85)
    return [wood, part]


def conifer():
    rng = np.random.default_rng(13)
    wood = Part("bark", BARK)
    tube(wood, [(0, -0.02, 0), (0, 0.5, 0), (0, 0.97, 0)], [0.024, 0.013, 0.002])
    part = Part("needles", **veined(leaves(17, (74, 104, 64), (22, 44, 32), 420, 0.26, 0.05, needles=True)), through=0.25)
    for level in range(11):
        t = level / 10
        y, radius, count = 0.14 + 0.8 * t, 0.2 * (1 - t) ** 0.85 + 0.018, max(8 - level // 2, 3)
        for i in range(count):
            turn = 2 * math.pi * (i + 0.5 * (level % 2) + rng.uniform(-0.15, 0.15)) / count
            out = np.array([math.cos(turn), 0, math.sin(turn)])
            # the boughs hang: the cards lean outwards, seen from above and from the side
            card(part, out * radius * 0.62 + [0, y, 0], out * 0.75 + [0, 1.0, 0], radius * 1.5 + 0.05, rng, out + [0, 0.55, 0])
            card(part, out * radius * 0.7 + [0, y - 0.03, 0], out + [0, 0.25, 0], radius * 1.1 + 0.05, rng, out + [0, 0.35, 0])
    return [wood, part]


def far_broadleaf():
    rng = np.random.default_rng(23)
    wood = Part("bark", BARK)
    tube(wood, [(0, -0.02, 0), (0, 0.5, 0)], [0.034, 0.016], sides=3)
    part = Part("leaves", **veined(leaves(7, (124, 150, 62), (40, 66, 28), 190, 0.24, 0.14)), file="broadleaf_leaves.png", through=0.5)
    crown(part, rng, 13, (0.01, 0.66, 0.01), np.array([0.24, 0.26, 0.24]), 0.5, low=-0.85)
    return [wood, part]


def far_conifer():
    rng = np.random.default_rng(29)
    wood = Part("bark", BARK)
    tube(wood, [(0, -0.02, 0), (0, 0.5, 0)], [0.024, 0.013], sides=3)
    part = Part("needles", **veined(leaves(17, (74, 104, 64), (22, 44, 32), 420, 0.26, 0.05, needles=True)), file="conifer_needles.png", through=0.25)
    for level in range(5):
        t = level / 4
        y, radius = 0.17 + 0.72 * t, 0.21 * (1 - t) ** 0.85 + 0.03
        for i in range(3):
            turn = 2 * math.pi * (i + 0.5 * (level % 2)) / 3
            out = np.array([math.cos(turn), 0, math.sin(turn)])
            card(part, out * radius * 0.45 + [0, y, 0], out + [0, 0.55, 0], radius * 1.7 + 0.05, rng, out + [0, 0.45, 0])
    return [wood, part]


# the far ones take the place of the others from a distance on
PLANTS = {"grass": grass, "flowers": flowers, "bush": bush, "broadleaf": broadleaf, "conifer": conifer,
          "broadleaf_far": far_broadleaf, "conifer_far": far_conifer}

if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)

    Path(sys.argv[1]).mkdir(parents=True, exist_ok=True)
    for plant, build in PLANTS.items():
        write(Path(sys.argv[1]) / f"{plant}.gltf", build())
