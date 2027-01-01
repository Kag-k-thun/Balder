#!/usr/bin/env python3
"""Write the plants of the foliage plugin as .gltf files, a mesh by plant with its images, each standing on the origin, its height 1 metre.

    python3 plants.py <directory>

The leaves are drawn in sprigs, each held by its twig on a card folded and drooping, grown out of the boughs. The normals of the
cards face away from the middle of their bough and of the crown, for it to be lit as a volume.
Everything is drawn from fixed seeds: the same files come out each time.
"""

import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw


# how much light goes through a vein, out of 255
VEIN = 90

# the colour the light takes as it goes through a leaf, which stops the blue more than it reflects it, then through a petal
THROUGH = (1.0, 0.95, 0.4)
PETAL = (1.0, 0.93, 0.8)


class Part:
    """The triangles of a material, how much of the light goes through it (the translucency of Balder) and the map of
    it, dark on its veins."""

    def __init__(self, name, colour=(1.0, 1.0, 1.0), image=None, roughness=0.9, file=None, through=0.0, veins=None, light=THROUGH):
        self.name, self.colour, self.image, self.roughness, self.file = name, colour, image, roughness, file
        self.through, self.veins, self.light = through, veins, light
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
            if part.through > 0:
                material |= {"doubleSided": True}
            if part.image.mode == "RGBA":
                material |= {"alphaMode": "MASK", "alphaCutoff": 0.5}

        if part.through > 0:
            material |= {"extras": {"translucency": part.through, "translucency-color": [*part.light]}}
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


class Sheet:
    """An image of plants drawn side by side, each in a square whose foot is at (0, 0) and top at (0, 1), x in [-0.5, 0.5], and
    how much light goes through them."""

    def __init__(self, cells, size=512, scale=3):
        self.cells, self.size, self.scale = cells, size, scale
        self.image = Image.new("RGBA", (cells * size * scale, size * scale), (0, 0, 0, 0))
        self.thin = Image.new("L", self.image.size, 255)
        self.colours, self.lights = ImageDraw.Draw(self.image), ImageDraw.Draw(self.thin)
        self.cell = 0

    def at(self, points):
        side = self.size * self.scale
        return [((self.cell + 0.5 + p[0]) * side, (1 - p[1]) * side) for p in points]

    def shape(self, points, colour, light):
        self.colours.polygon(self.at(points), fill=(*(int(np.clip(c, 0, 255)) for c in colour), 255))
        self.lights.polygon(self.at(points), fill=int(light))

    def line(self, points, width, colour, light):
        """A line, its width in parts of the square."""
        wide = max(int(round(width * self.size * self.scale)), 1)
        if colour is not None:
            self.colours.line(self.at(points), fill=(*(int(np.clip(c, 0, 255)) for c in colour), 255), width=wide, joint="curve")
        self.lights.line(self.at(points), fill=int(light), width=wide, joint="curve")

    def done(self):
        """What a part takes: its image, and the map of the light."""
        size = (self.cells * self.size, self.size)
        return {"image": spread(self.image.resize(size, Image.LANCZOS)), "veins": self.thin.resize(size, Image.LANCZOS)}


def direction(angle):
    return np.array([math.sin(angle), math.cos(angle)])


def leaf(sheet, rng, foot, angle, long, wide, tone, pairs=5):
    """A leaf with a point, curved, one half of it in a lighter tone than the other, its veins leaving the one in its middle."""
    bow, stalk = rng.normal(0, 0.35), 0.1
    steps = np.linspace(0, 1, 15)
    middle, across = [np.array(foot)], []
    for t in steps:
        d = direction(angle + bow * t)
        across.append(np.array([d[1], -d[0]]))
        middle.append(middle[-1] + d * long / len(steps))
    middle = np.array(middle[1:])
    blade = np.clip((steps - stalk) / (1 - stalk), 0, 1)
    half = wide * blade ** 0.62 * (1 - blade) ** 0.85 * 1.75
    tone, light = np.array(tone) * rng.uniform(0.85, 1.12), rng.uniform(205, 250)
    for s, shade in ((-1, 1.07), (1, 0.9)):
        edge = [m + s * a * h for m, a, h in zip(middle, across, half)]
        sheet.shape([*middle, *edge[::-1]], tone * shade, light)
    for k in range(pairs):
        t = 0.2 + 0.6 * k / max(pairs - 1, 1)
        i, j = int(t * 14), min(int(t * 14) + 3, 14)
        for s in (-1, 1):
            tip = middle[j] + s * across[j] * half[j] * 0.85
            sheet.line([middle[i], (middle[i] + tip) / 2 + direction(angle) * long * -0.012, tip], 0.0012, tone * 1.16, VEIN + 50)
    sheet.line(list(middle), 0.0028, tone * 1.28, VEIN)


def way(foot, angle, long, bow, steps=12):
    """The points of a twig, and the angle it goes at each."""
    points, angles = [np.array(foot)], [angle]
    for i in range(steps):
        angles.append(angle + bow * (i + 1) / steps)
        points.append(points[-1] + direction(angles[-1]) * long / steps)
    return points, angles


TWIG = (82, 66, 42)


def sprig(sheet, seed, tone, dark, count, long, wide, twigs=5):
    """A twig and its side twigs, leaves on both sides of each and one at its end, those of the top drawn last."""
    rng = np.random.default_rng(seed)
    main, angles = way((0, 0), rng.normal(0, 0.06), 0.84, rng.normal(0, 0.2))
    ways = []
    for i in range(twigs):
        at = 2 + int(i * 7 / twigs)
        side = 1 if i % 2 else -1
        ways.append(way(main[at], angles[at] + side * rng.uniform(0.65, 0.95), 0.4 - 0.2 * i / twigs, -side * rng.uniform(0.1, 0.5)))
    ways.append((main, angles))
    for points, _ in ways:
        sheet.line(points, 0.007, TWIG, 30)
    for points, turns in ways:
        for k in range(count):
            i = min(2 + int(k * (len(points) - 3) / count), len(points) - 1)
            side = 1 if k % 2 else -1
            size = long * rng.uniform(0.75, 1.15)
            shade = np.array(dark) + (np.array(tone) - np.array(dark)) * np.clip(0.25 + 0.6 * k / count + rng.uniform(-0.25, 0.3), 0, 1)
            leaf(sheet, rng, points[i], turns[i] + side * rng.uniform(0.6, 1.25), size, size * wide, shade)
        leaf(sheet, rng, points[-1], turns[-1] + rng.normal(0, 0.15), long, long * wide, tone)


def bough(sheet, seed, tone, dark):
    """A flat branch of a fir: twigs on both sides, shorter and shorter, needles along them all."""
    rng = np.random.default_rng(seed)
    main, angles = way((0, 0), 0.0, 0.93, rng.normal(0, 0.1), steps=30)
    ways = []
    for i in range(3, 29):
        side, left = 1 if i % 2 else -1, 1 - i / 30
        ways.append(way(main[i], angles[i] + side * rng.uniform(0.75, 0.95), (0.48 * left ** 0.8 + 0.03) * rng.uniform(0.8, 1.05), -side * 0.35))
    ways.append((main, angles))
    for points, turns in ways:
        sheet.line(points, 0.007, TWIG, 20)
        far = np.linalg.norm(np.diff(points, axis=0), axis=1).sum()
        for k in range(max(int(far / 0.0065), 3)):
            t = k / max(int(far / 0.0065), 3) * (len(points) - 1)
            i = int(t)
            foot = points[i] + (points[min(i + 1, len(points) - 1)] - points[i]) * (t - i)
            shade = np.array(dark) + (np.array(tone) - np.array(dark)) * np.clip(t / len(points) + rng.uniform(-0.3, 0.3), 0, 1)
            for side in (-1, 1):
                end = foot + direction(turns[i] + side * rng.uniform(0.5, 0.95)) * rng.uniform(0.03, 0.046)
                sheet.line([foot, end], 0.0052, shade, rng.uniform(120, 235))


def blossom(sheet, seed, petals, tone, heart, wide):
    """A flower seen from above, the light going through its petals and not through its heart."""
    rng, middle = np.random.default_rng(seed), np.array([0, 0.5])
    for ring, size in ((0.5, 0.47), (0.0, 0.43)):
        for i in range(petals):
            angle = 2 * math.pi * (i + ring) / petals + rng.normal(0, 0.06)
            d, long = direction(angle), size * rng.uniform(0.88, 1.03)
            side, shade = np.array([d[1], -d[0]]), np.array(tone) * rng.uniform(0.86, 1.0) * (0.88 if ring else 1.0)
            edge = [(0.1, 0.25), (0.45, 0.75), (0.75, 1.0), (0.93, 0.7), (1.0, 0.15)]
            sheet.shape([middle + d * long * t + side * long * wide * w for t, w in edge]
                        + [middle + d * long * t - side * long * wide * w for t, w in edge[::-1]], shade, rng.uniform(215, 250))
            for w in (-0.35, 0.0, 0.35):
                sheet.line([middle + d * long * 0.15, middle + d * long * 0.88 + side * long * wide * w], 0.004, shade * 0.9, 165)
    for i in range(90):
        out = math.sqrt(i / 90) * 0.12
        at, r = middle + direction(i * 2.39996) * out, 0.013
        sheet.shape([at + direction(a) * r for a in np.linspace(0, 2 * math.pi, 9)], np.array(heart) * rng.uniform(0.75, 1.1), 25)


# the tints of the blades, each from its foot to its tip: fresh, pale, dark, and dry
TINTS = [((40, 62, 18), (118, 158, 52)), ((50, 68, 24), (156, 176, 78)), ((32, 54, 20), (88, 130, 48)), ((74, 76, 34), (190, 172, 104))]


def tints(size=128):
    """The blades side by side, their colour and the light going through them: less along their ribs, and at their foot where they
    are thick."""
    across, up = np.meshgrid(np.linspace(-1, 1, size // 2), np.linspace(1, 0, size))
    fibres = 0.5 + 0.5 * np.cos(across * 7 * math.pi)
    rib = np.exp(-(across / 0.13) ** 2)
    colours = [(np.array(foot) * (1 - up[..., None]) + np.array(tip) * up[..., None]) * (0.92 + 0.1 * fibres + 0.1 * rib)[..., None]
               for foot, tip in TINTS]
    thin = (1 - 0.6 * rib - 0.2 * (1 - fibres)) * (0.35 + 0.65 * np.clip(up / 0.45, 0, 1))
    return {"image": Image.fromarray(np.clip(np.hstack(colours), 0, 255).astype(np.uint8), "RGB"),
            "veins": Image.fromarray((255 * np.hstack([thin] * len(TINTS))).astype(np.uint8), "L")}


# the levels of a blade and how wide it is at each, next to its widest: seen closely, far away, and the ear of a grass in seed
NEAR = ((0.0, 0.75), (0.3, 1.0), (0.58, 0.82), (0.82, 0.48), (1.0, 0.0))
FAR = ((0.0, 0.9), (0.55, 0.9), (1.0, 0.0))
EAR = ((0.0, 0.12), (0.7, 0.12), (0.78, 0.8), (0.9, 0.65), (1.0, 0.0))


def blade(part, foot, out, facing, tall, bend, wide, tint, levels=NEAR):
    """A blade of grass arching outwards, its tip falling back. Its normals are mostly up for it to be lit as the ground is, and turn
    from an edge to the other for it to look round."""
    side = np.array([-math.sin(facing), 0, math.cos(facing)])
    points, normals, uvs, faces = [], [], [], []
    for t, w in levels:
        at = foot + np.array([0, tall * (t - 0.42 * bend * t ** 3), 0]) + out * bend * tall * t ** 1.8
        normal = np.array([0, 1.0, 0]) + out * 0.3
        for s in (-1, 1) if w else (0,):
            points.append(at + side * s * wide * w / 2)
            normals.append(normal + side * s * 0.45)
            uvs.append(((tint + 0.5 + 0.46 * s) / len(TINTS), 1 - t))
    for i in range(0, len(points) - 3, 2):
        faces += [(i, i + 2, i + 1), (i + 1, i + 2, i + 3)]
    faces.append((len(points) - 3, len(points) - 1, len(points) - 2))
    part.add(points, normals, uvs, faces)


def tuft(part, rng, count, radius, height, width, levels=NEAR):
    """Blades leaving the ground close to each other, the outer ones lying lower."""
    for i in range(count):
        far = math.sqrt(rng.uniform(0.0, 1))
        turn = 2.39996 * i + rng.uniform(-0.4, 0.4)
        out = np.array([math.cos(turn), 0, math.sin(turn)])
        tint = rng.choice(4, p=[0.42, 0.26, 0.24, 0.08])
        blade(part, out * far * radius, out, turn + rng.uniform(-1.2, 1.2), height * rng.uniform(0.55, 1.0) * (1 - 0.25 * far),
              rng.uniform(0.15, 0.4) + 0.5 * far * rng.uniform(0.3, 1), width * rng.uniform(0.7, 1.15), tint, levels)


def unit(v):
    return np.asarray(v, float) / np.linalg.norm(v)


def spray(part, foot, along, up, size, light, cell=0, cells=2, fold=0.12, droop=0.25, rows=2, wide=1.0):
    """A card of a sprig leaving a bough by its foot: folded along its twig, drooping to its end.

    light gives the normal of a point."""
    along = unit(along)
    side = np.cross(along, up)
    side = unit(side if np.linalg.norm(side) > 1e-3 else np.cross(along, [1.0, 0.0, 0.3]))
    over = np.cross(side, along)
    columns = ((-0.5, 0.0), (0.0, 1.0), (0.5, 0.0)) if fold else ((-0.5, 0.0), (0.5, 0.0))
    points, uvs, faces = [], [], []
    for r in range(rows + 1):
        t = r / rows
        for x, ridge in columns:
            points.append(foot + along * size * t + side * x * size * wide + over * fold * size * ridge - np.array([0, 1.0, 0]) * droop * size * t * t)
            uvs.append(((cell + 0.5 + x * 0.995) / cells, 1 - t))
    n = len(columns)
    for r in range(rows):
        for c in range(n - 1):
            q = r * n + c
            faces += [(q, q + 1, q + n), (q + 1, q + n + 1, q + n)]
    points = np.array(points)
    normals = [light(p) for p in points]
    face = np.cross(points[faces[0][1]] - points[faces[0][0]], points[faces[0][2]] - points[faces[0][0]])
    part.add(points, normals, uvs, faces if face @ np.mean(normals, axis=0) > 0 else [(a, c, b) for a, b, c in faces])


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


def clump(part, rng, count, middle, radius, crown, reach, size, **how):
    """Sprigs leaving the end of a bough every way, those inside the crown darker and fewer."""
    middle, crown = np.asarray(middle, float), np.asarray(crown, float)

    def light(p):
        return unit(p - middle) * 0.55 + (p - crown) / reach * 0.7 + np.array([0, 0.3, 0])

    for i in range(count):
        y = 1 - 2 * (i + 0.5) / count
        turn, ring = i * 2.39996 + rng.uniform(-0.3, 0.3), math.sqrt(1 - y * y)
        out = unit(np.array([ring * math.cos(turn), y, ring * math.sin(turn)]) + rng.normal(0, 0.15, 3))
        foot = middle + out * radius * rng.uniform(0.05, 0.3)
        inside = np.linalg.norm(foot + out * radius - crown) < np.linalg.norm(middle - crown)
        if inside and rng.uniform() < 0.45:
            continue
        up = unit(np.array([0, 1.0, 0]) + rng.normal(0, 0.45, 3))
        spray(part, foot, out + [0, 0.12, 0], up, size * rng.uniform(0.8, 1.2), light, cell=1 if inside or y < -0.6 else 0, **how)


def bark(size=128):
    """A bark split along the trunk, the same from an edge to the other."""
    noise = np.random.default_rng(2).uniform(0, 1, (size, size))

    def smooth(x, rows, columns):
        f = np.fft.fft2(x)
        v, u = np.meshgrid(np.fft.fftfreq(size), np.fft.fftfreq(size), indexing="ij")
        x = np.fft.ifft2(f * np.exp(-2 * math.pi ** 2 * ((v * rows) ** 2 + (u * columns) ** 2))).real
        return (x - x.mean()) / x.std()

    rough = smooth(noise, 9, 1.4) * 0.7 + smooth(noise, 1.5, 0.8) * 0.3
    shade = np.clip(1.0 + 0.24 * rough, 0.4, 1.6)[..., None]
    return Image.fromarray(np.clip(np.array(BARK) * shade, 0, 255).astype(np.uint8), "RGB")


BARK = (128, 108, 88)


def wooden():
    return Part("bark", image=bark(), file="bark.png")


def grass():
    rng = np.random.default_rng(3)
    part = Part("blades", **tints(), through=0.65)
    tuft(part, rng, 34, 0.42, 1.0, 0.05)
    for i in range(3):
        turn = 2.1 * i + 0.5
        out = np.array([math.cos(turn), 0, math.sin(turn)])
        blade(part, out * 0.08, out, turn + 0.8, rng.uniform(0.95, 1.06), rng.uniform(0.15, 0.3), 0.045, 3, EAR)
    return [part]


def far_grass():
    part = Part("blades", **tints(), file="grass_blades.png", through=0.65)
    tuft(part, np.random.default_rng(3), 17, 0.44, 1.0, 0.085, FAR)
    return [part]


def flowers():
    rng = np.random.default_rng(8)
    stems = Part("stems", **tints(), file="grass_blades.png", through=0.65)
    tuft(stems, rng, 14, 0.26, 0.62, 0.042)
    sheet = Sheet(2, 128)
    blossom(sheet, 1, 11, (250, 246, 236), (238, 178, 40), 0.15)
    sheet.cell = 1
    blossom(sheet, 2, 7, (178, 128, 226), (236, 206, 90), 0.27)
    petals = Part("petals", **sheet.done(), through=0.6, light=PETAL)
    for i in range(6):
        turn, kind = i * 2.4 + 0.4, i % 3 == 2
        out = np.array([math.cos(turn), 0, math.sin(turn)])
        tall, bend, foot = rng.uniform(0.72, 1.0), rng.uniform(0.12, 0.32), out * 0.1
        # a stalk as wide at its end, which holds the flower
        blade(stems, foot, out, turn + 0.7, tall, bend, 0.016, 0, ((0.0, 1.0), (0.4, 1.0), (0.75, 1.0), (0.998, 1.0), (1.0, 0.0)))
        end = foot + np.array([0, tall * (1 - 0.42 * bend), 0]) + out * bend * tall
        facing, size = unit(np.array([0, 1.0, 0]) + out * 0.75), rng.uniform(0.15, 0.2) * (0.8 if kind else 1.0)
        a = unit(np.cross(facing, [0.3, 0.1, 1.0]))
        b = np.cross(facing, a)
        corners = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        points = [end] + [end + (a * u + b * v) * size / 2 + facing * size * 0.16 for u, v in corners]
        faces = [(0, 1 + k, 1 + (k + 1) % 4) for k in range(4)]
        if np.cross(points[1] - points[0], points[2] - points[0]) @ facing < 0:
            faces = [(x, z, y) for x, y, z in faces]
        uvs = [((kind + 0.5 + u * 0.49) / 2, 0.5 - v * 0.49) for u, v in [(0, 0), *corners]]
        petals.add(points, [facing] * 5, uvs, faces)
    return [stems, petals]


def bush_leaves():
    sheet = Sheet(2)
    sprig(sheet, 5, (128, 158, 70), (50, 82, 36), 9, 0.17, 0.27, twigs=6)
    sheet.cell = 1
    sprig(sheet, 6, (84, 116, 50), (34, 58, 28), 9, 0.17, 0.27, twigs=6)
    return sheet.done()


def bush():
    rng = np.random.default_rng(5)
    wood, part = wooden(), Part("leaves", **bush_leaves(), through=0.6)
    for i in range(9):
        turn, far = i * 2.39996, 0.34 * math.sqrt(i / 8)
        middle = np.array([math.cos(turn) * far, 0.66 - 0.95 * far + rng.uniform(-0.06, 0.06), math.sin(turn) * far])
        tube(wood, [middle * [0.15, 0, 0.15], middle * [0.6, 0.55, 0.6], middle], [0.014, 0.01, 0.003], sides=4)
        clump(part, rng, 15, middle, 0.25, (0, 0.3, 0), 0.5, 0.27)
    return [wood, part]


def broad_leaves():
    sheet = Sheet(2)
    sprig(sheet, 7, (132, 162, 62), (54, 86, 32), 8, 0.19, 0.3)
    sheet.cell = 1
    sprig(sheet, 9, (88, 120, 46), (36, 62, 28), 8, 0.19, 0.3)
    return sheet.done()


def boughs(wood, rng, sides):
    """The trunk of a tree and its boughs, and where each ends: what holds its leaves, and how much."""
    trunk = [np.array(p) for p in ((0, -0.02, 0), (0.008, 0.08, 0.004), (0.014, 0.24, 0.01), (-0.012, 0.44, 0.004), (0.016, 0.64, -0.01), (0.005, 0.8, 0.0))]
    tube(wood, trunk, [0.042, 0.029, 0.024, 0.018, 0.011, 0.004], sides=sides, stretch=6.0)
    ends = [(trunk[-1] + [0, 0.02, 0], 0.15)]
    for i in range(10):
        turn, t = i * 2.39996 + 0.5, i / 9
        out = np.array([math.cos(turn), 0, math.sin(turn)])
        y = 0.3 + 0.38 * t
        foot = np.array([np.interp(y, [p[1] for p in trunk], [p[k] for p in trunk]) for k in range(3)])
        long = (0.29 - 0.15 * t) * rng.uniform(0.85, 1.15)
        rise = 0.1 + 0.1 * t + rng.uniform(-0.03, 0.03)
        end = foot + out * long + [0, rise, 0]
        knee = foot + out * long * 0.5 + [rng.uniform(-0.02, 0.02), rise * 0.3, rng.uniform(-0.02, 0.02)]
        tube(wood, [foot, knee, end], [0.0125, 0.008, 0.003], sides=max(sides - 2, 3), stretch=4.0)
        ends.append((end, 0.13 * rng.uniform(0.9, 1.15)))
        if i % 2 == 0:
            fork = knee + out * long * 0.25 + np.cross(out, [0, 1.0, 0]) * 0.11 + [0, rise * 0.9, 0]
            tube(wood, [knee, fork], [0.006, 0.002], sides=3, stretch=3.0)
            ends.append((fork, 0.1))
    return ends


def broadleaf():
    rng = np.random.default_rng(11)
    wood, part = wooden(), Part("leaves", **broad_leaves(), through=0.65)
    for middle, radius in boughs(wood, rng, 8):
        clump(part, rng, 18, middle, radius, (0, 0.58, 0), 0.34, radius * 1.15)
    return [wood, part]


def fir_needles():
    sheet = Sheet(2)
    bough(sheet, 17, (92, 126, 78), (34, 62, 42))
    sheet.cell = 1
    bough(sheet, 18, (70, 100, 64), (26, 50, 36))
    return sheet.done()


def fir(part, rng, levels, most, least, **how):
    """Boughs in rings around the trunk, the low ones hanging, the top ones rising."""
    for level in range(levels):
        t = level / (levels - 1)
        y, long, count = 0.13 + 0.8 * t ** 0.93, 0.25 * (1 - t) ** 0.8 + 0.04, int(round(most + (least - most) * t))
        for i in range(count):
            turn = 2 * math.pi * (i + 0.5 * (level % 2) + rng.uniform(-0.2, 0.2)) / count
            out = np.array([math.cos(turn), 0, math.sin(turn)])
            foot = np.array([0, y + rng.uniform(-0.015, 0.015), 0])
            spray(part, foot, out + [0, -0.28 + 0.95 * t ** 1.5, 0], unit([0, 1.0, 0] + out * 0.1), long * rng.uniform(0.85, 1.12),
                  lambda p: np.array([p[0], 0, p[2]]) / 0.2 + [0, 0.55, 0], cell=int(rng.uniform() < 0.35), droop=0.22 * (1 - t), wide=0.95, **how)
    # the shoot at the top
    for turn in (0.0, 1.57):
        spray(part, np.array([0, 0.87, 0]), [0, 1.0, 0], [math.cos(turn), 0, math.sin(turn)], 0.13, lambda p: np.array([p[0], 0.05, p[2]]) + [0, 0.02, 0],
              fold=0, droop=0, rows=1, wide=0.6)


def conifer():
    wood, part = wooden(), Part("needles", **fir_needles(), through=0.3)
    tube(wood, [(0, -0.02, 0), (0, 0.5, 0), (0, 0.95, 0)], [0.024, 0.013, 0.002], stretch=8.0)
    fir(part, np.random.default_rng(13), 19, 9, 4, fold=0.14)
    return [wood, part]


def far_broadleaf():
    rng = np.random.default_rng(11)
    wood, part = wooden(), Part("leaves", **broad_leaves(), file="broadleaf_leaves.png", through=0.65)
    for middle, radius in boughs(wood, rng, 3):
        clump(part, rng, 9, middle, radius, (0, 0.58, 0), 0.34, radius * 1.5, fold=0, rows=1, droop=0.1)
    return [wood, part]


def far_conifer():
    wood, part = wooden(), Part("needles", **fir_needles(), file="conifer_needles.png", through=0.3)
    tube(wood, [(0, -0.02, 0), (0, 0.5, 0)], [0.024, 0.013], sides=3)
    fir(part, np.random.default_rng(13), 10, 6, 3, fold=0.14, rows=1)
    return [wood, part]


# the far ones take the place of the others from a distance on
PLANTS = {"grass": grass, "grass_far": far_grass, "flowers": flowers, "bush": bush, "broadleaf": broadleaf, "conifer": conifer,
          "broadleaf_far": far_broadleaf, "conifer_far": far_conifer}

if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)

    Path(sys.argv[1]).mkdir(parents=True, exist_ok=True)
    for plant, build in PLANTS.items():
        write(Path(sys.argv[1]) / f"{plant}.gltf", build())
