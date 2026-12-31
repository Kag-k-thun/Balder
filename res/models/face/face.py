#!/usr/bin/env python3
"""Writes Face.gltf, Face.bin and the textures, the bust of a woman with the 52 face shapes of ARKit, from the assets of
MakeHuman (CC0, see README.md for where they are downloaded from), and its clips.

python3 -I res/models/face/face.py <base> <faceunits> <system>

<base> holds base.obj and the targets of the body, <faceunits> the pack faceunits01 and <system> the pack of system assets.
The eyes, the teeth, the tongue, the brows and the lashes are fitted on the body as MakeHuman does it, and follow its shapes.
"""
import glob, gzip, json, os, subprocess, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
FPS = 30.0

# the body under this height is left out, the bust standing on it, in the unit of MakeHuman, the decimetre
CUT = 5.55


def smooth(a, b, x):
    t = np.clip((np.asarray(x, float) - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def unit(v):
    n = np.linalg.norm(v, axis=-1, keepdims=True)
    return v / np.where(n < 1e-12, 1.0, n)


def read_obj(path, group=None):
    """The vertices, the texture coordinates and the triangles of an obj, as (vertex, coordinate) corners"""
    points, uvs, tris, kept = [], [], [], True
    for line in open(path, encoding="utf-8", errors="replace"):
        w = line.split()
        if not w:
            continue
        if w[0] == "v":
            points.append([float(x) for x in w[1:4]])
        elif w[0] == "vt":
            uvs.append([float(x) for x in w[1:3]])
        elif w[0] == "g":
            kept = group is None or w[1:] == [group]
        elif w[0] == "f" and kept:
            c = [tuple(int(x) - 1 for x in (p.split("/") + ["1"])[:2]) for p in w[1:]]
            tris += [(c[0], c[i], c[i + 1]) for i in range(1, len(c) - 1)]
    return np.array(points), np.array(uvs), np.array(tris)


def read_target(path, count):
    """The moves of the vertices of the body by a target"""
    moves = np.zeros((count, 3))
    with (gzip.open if path.endswith(".gz") else open)(path, "rt", encoding="utf-8") as f:
        for line in f:
            w = line.split()
            if len(w) == 4 and not w[0].startswith("#"):
                moves[int(w[0])] = [float(x) for x in w[1:]]
    return moves


def one(pattern):
    found = sorted(glob.glob(pattern))
    if not found:
        sys.exit("missing " + pattern)
    return found[0]


class Fitted:
    """A part laid on the body: each vertex on a vertex of the body, or on three of them with an offset"""

    def __init__(self, folder, body):
        path = one(os.path.join(folder, "*.mhclo"))
        self.scale, rows, reading, obj = np.ones(3), [], False, None
        for line in open(path, encoding="utf-8", errors="replace"):
            w = line.split()
            if not w or w[0].startswith("#"):
                continue
            if w[0] == "obj_file":
                obj = w[1]
            elif w[0] in ("x_scale", "y_scale", "z_scale"):
                axis = "xyz".index(w[0][0])
                self.scale[axis] = abs(body[int(w[1]), axis] - body[int(w[2]), axis]) / float(w[3])
            elif w[0] == "verts":
                reading = True
            elif reading and w[0].isdigit():
                v = [float(x) for x in w]
                rows.append(v if len(v) == 9 else [v[0], v[0], v[0], 1, 0, 0, 0, 0, 0])
            elif reading:
                break
        rows = np.array(rows)
        self.at, self.weight, self.offset = rows[:, :3].astype(int), rows[:, 3:6], rows[:, 6:]
        self.rest, self.uvs, self.tris = read_obj(os.path.join(folder, os.path.basename(obj)))

    def on(self, body):
        return (body[self.at] * self.weight[..., None]).sum(1) + self.offset * self.scale

    def moved(self, moves):
        return (moves[self.at] * self.weight[..., None]).sum(1)


def normals(points, tris):
    n = np.zeros_like(points)
    f = np.cross(points[tris[:, 1]] - points[tris[:, 0]], points[tris[:, 2]] - points[tris[:, 0]])
    for k in range(3):
        np.add.at(n, tris[:, k], f)
    return unit(n)


def cut(points, uvs, tris, moves, height):
    """The triangles over a height, those crossing it cut along it, by vertices added to the points, the uvs and the moves"""
    points, uvs, moves = list(points), list(uvs), {s: list(m) for s, m in moves.items()}
    kept, added = [], {}

    def crossing(a, b):
        key = (min(a, b), max(a, b))
        if key not in added:
            (v, t), (w, u) = key
            k = (height - points[v][1]) / (points[w][1] - points[v][1])
            points.append(points[v] + (points[w] - points[v]) * k)
            uvs.append(uvs[t] + (uvs[u] - uvs[t]) * k)
            for m in moves.values():
                m.append(m[v] + (m[w] - m[v]) * k)
            added[key] = (len(points) - 1, len(uvs) - 1)
        return added[key]

    for tri in tris:
        corners, loop = [tuple(int(x) for x in c) for c in tri], []
        for a, b in zip(corners, corners[1:] + corners[:1]):
            if points[a[0]][1] > height:
                loop.append(a)
            if (points[a[0]][1] > height) != (points[b[0]][1] > height):
                loop.append(crossing(a, b))
        kept += [(loop[0], loop[i], loop[i + 1]) for i in range(1, len(loop) - 1)]
    return np.array(points), np.array(uvs), np.array(kept), {s: np.array(m) for s, m in moves.items()}


# --------------------------------------------------------------------------------------------------------- the glTF file


class Gltf:
    def __init__(self):
        self.data, self.views, self.accessors = b"", [], []
        self.meshes, self.nodes, self.materials, self.animations = [], [], [], []
        self.images = []

    def view(self, array, target=None):
        self.data += b"\0" * (-len(self.data) % 4)
        self.views.append({"buffer": 0, "byteOffset": len(self.data), "byteLength": array.nbytes})
        if target:
            self.views[-1]["target"] = target
        self.data += array.tobytes()
        return len(self.views) - 1

    def add(self, array, kind, component, target=None):
        array = np.asarray(array, {5126: "<f4", 5125: "<u4"}[component])
        acc = {"bufferView": self.view(array, target), "componentType": component, "count": len(array), "type": kind}
        if component == 5126 and kind in ("SCALAR", "VEC3"):
            flat = array.reshape(len(array), -1)
            acc["min"], acc["max"] = [float(v) for v in flat.min(0)], [float(v) for v in flat.max(0)]
        self.accessors.append(acc)
        return len(self.accessors) - 1

    def add_sparse(self, array, floor):
        """The moves of a shape, those of the vertices it moves alone"""
        array = np.where(np.abs(array).max(1, keepdims=True) > floor, array, 0.0).astype("<f4")
        at = np.nonzero(np.abs(array).max(1))[0].astype("<u4")
        if len(at) == 0:
            at = np.zeros(1, "<u4")
        self.accessors.append({"componentType": 5126, "count": len(array), "type": "VEC3",
                               "min": [float(v) for v in array.min(0)], "max": [float(v) for v in array.max(0)],
                               "sparse": {"count": len(at), "indices": {"bufferView": self.view(at), "componentType": 5125},
                                          "values": {"bufferView": self.view(array[at])}}})
        return len(self.accessors) - 1

    def material(self, name, roughness, texture=None, color=(1.0, 1.0, 1.0), blended=False):
        pbr = {"baseColorFactor": [*color, 1.0], "metallicFactor": 0.0, "roughnessFactor": roughness}
        if texture:
            pbr["baseColorTexture"] = {"index": len(self.images)}
            self.images.append(texture)
        self.materials.append({"name": name, "pbrMetallicRoughness": pbr})
        if blended:
            self.materials[-1].update({"alphaMode": "BLEND", "doubleSided": True})
        return len(self.materials) - 1

    def mesh(self, name, points, uvs, tris, material, moves):
        """A mesh of corners (vertex, coordinate), its shapes those moving it, its normals smooth across the seams"""
        faces = tris[:, :, 0]
        corners, place = np.unique(tris.reshape(-1, 2), axis=0, return_inverse=True)
        at, uv = corners[:, 0], uvs[corners[:, 1]] * [1, -1] + [0, 1]
        base = normals(points, faces)
        shapes = {s: m for s, m in moves.items() if np.abs(m[at]).max() > 1e-3}
        p = {"attributes": {"POSITION": self.add(points[at] - [0.0, CUT, 0.0], "VEC3", 5126, 34962), "NORMAL": self.add(base[at], "VEC3", 5126, 34962),
                            "TEXCOORD_0": self.add(uv, "VEC2", 5126, 34962)},
             "indices": self.add(place.reshape(-1), "SCALAR", 5125, 34963), "material": material}
        mesh = {"name": name, "primitives": [p]}
        if shapes:
            p["targets"] = [{"POSITION": self.add_sparse(m[at], 1e-5),
                             "NORMAL": self.add_sparse((normals(points + m, faces) - base)[at], 1e-3)} for m in shapes.values()]
            mesh["weights"] = [0.0] * len(shapes)
            mesh["extras"] = {"targetNames": list(shapes)}
        self.meshes.append(mesh)
        self.nodes.append({"name": name, "mesh": len(self.meshes) - 1})
        print(f"{name}: {len(at)} vertices, {len(faces)} triangles, {len(shapes)} shapes")

    def clip(self, name, length, tracks):
        """A clip of the weights, tracks giving (time, weight) keys by shape, eased between them"""
        times = np.arange(int(round(length * FPS)) + 1) / FPS
        values = {s: ease(times, keys) for s, keys in tracks.items()}
        at = self.add(times, "SCALAR", 5126)
        samplers, channels = [], []
        for i, node in enumerate(self.nodes):
            shapes = self.meshes[node["mesh"]].get("extras", {}).get("targetNames", [])
            if not any(s in values for s in shapes):
                continue
            weights = np.stack([values.get(s, 0 * times) for s in shapes], -1).reshape(-1)
            channels.append({"sampler": len(samplers), "target": {"node": i, "path": "weights"}})
            samplers.append({"input": at, "output": self.add(weights, "SCALAR", 5126), "interpolation": "LINEAR"})
        self.animations.append({"name": name, "samplers": samplers, "channels": channels})

    def write(self, path):
        name = os.path.basename(path)
        with open(path + ".bin", "wb") as f:
            f.write(self.data)
        doc = {"asset": {"version": "2.0", "generator": "face.py of Balder, from the assets of MakeHuman (CC0)"}, "scene": 0,
               "scenes": [{"nodes": list(range(len(self.nodes)))}], "nodes": self.nodes, "meshes": self.meshes,
               "materials": self.materials, "textures": [{"source": i} for i in range(len(self.images))],
               "images": [{"uri": i} for i in self.images], "animations": self.animations, "accessors": self.accessors,
               "bufferViews": self.views, "buffers": [{"uri": name + ".bin", "byteLength": len(self.data)}]}
        with open(path + ".gltf", "w") as f:
            json.dump(doc, f, separators=(",", ":"))
            f.write("\n")


def ease(times, keys):
    out = np.zeros_like(times)
    for i, t in enumerate(times):
        if t <= keys[0][0]:
            out[i] = keys[0][1]
        elif t >= keys[-1][0]:
            out[i] = keys[-1][1]
        else:
            for (a, x), (b, y) in zip(keys, keys[1:]):
                if a <= t <= b:
                    out[i] = x + (y - x) * float(smooth(a, b, t)) if b > a else y
                    break
    return out


def pulses(at, rise, hold, fall, weight=1.0):
    keys = [(0.0, 0.0)]
    for t in at:
        keys += [(t, 0.0), (t + rise, weight), (t + rise + hold, weight), (t + rise + hold + fall, 0.0)]
    return keys


# ------------------------------------------------------------------------------------------------------------- the model


def texture(source, name, *options):
    subprocess.run(["convert", source, *options, "-strip", os.path.join(HERE, name)], check=True)
    return name


def seen(uvs, tris, image):
    """The triangles their texture does not leave transparent, the cornea over an eye being so"""
    size = 256
    raw = subprocess.run(["convert", image, "-resize", f"{size}x{size}!", "-alpha", "extract", "-depth", "8", "gray:-"],
                         check=True, stdout=subprocess.PIPE).stdout
    alpha = np.frombuffer(raw, np.uint8).reshape(size, size)
    at = np.clip((uvs[tris[:, :, 1]].mean(1) * [1, -1] + [0, 1]) * size, 0, size - 1).astype(int)
    return tris[alpha[at[:, 1], at[:, 0]] > 127]


def main(base, faceunits, system):
    body, uvs, tris = read_obj(os.path.join(base, "base.obj"), "body")
    count = len(body)
    for t in ("african-female-young", "universal-female-young-averagemuscle-averageweight"):
        body = body + read_target(os.path.join(base, t + ".target.gz"), count)

    moves = {}
    for path in sorted(glob.glob(os.path.join(faceunits, "targets", "faceunits", "*.target"))):
        moves[os.path.basename(path)[:-len(".target")]] = read_target(path, count)

    skins = os.path.join(system, "skins", "young_african_female")
    g = Gltf()
    skin = g.material("skin", 0.75, texture(one(skins + "/*diffuse.png"), "skin.jpg", "-resize", "2048x2048", "-quality", "90"))
    # the hands hang over the cut in the pose of the body: the bust is what is close to the axis
    near = tris[(np.abs(body[tris[:, :, 0]][:, :, 0]) < 3.0).all(1)]
    points, coords, bust, moved = cut(body, uvs, near, moves, CUT)
    g.mesh("head", points, coords, bust, skin, moved)

    parts = [("eyes", "eyes/high-poly", "eyes/materials/brown_eye.png", "eyes.png", 0.12, False),
             ("teeth", "teeth/teeth_base", "teeth/teeth_base/teeth.png", "teeth.png", 0.25, False),
             ("tongue", "tongue/tongue01", "tongue/tongue01/*.png", "tongue.png", 0.4, False),
             ("brows", "eyebrows/eyebrow001", "eyebrows/eyebrow001/*.png", "brows.png", 0.7, True),
             ("lashes", "eyelashes/eyelashes02", "eyelashes/eyelashes02/*.png", "lashes.png", 0.7, True)]
    for name, folder, image, saved, roughness, blended in parts:
        part = Fitted(os.path.join(system, folder), body)
        material = g.material(name, roughness, texture(one(os.path.join(system, image)), saved, "-resize", "512x512"), blended=blended,
                              color=(0.5, 0.42, 0.40) if name == "eyes" else (1.0, 1.0, 1.0))
        drawn = part.tris if blended else seen(part.uvs, part.tris, one(os.path.join(system, image)))
        g.mesh(name, part.on(body), part.uvs, drawn, material, {s: part.moved(m) for s, m in moves.items()})

    clips(g)
    g.write(os.path.join(HERE, "Face"))
    print(len(g.data), "bytes")


def sides(name, keys):
    return {name + "Left": keys, name + "Right": keys}


def clips(g):
    blink = pulses([0.9, 3.1, 3.45, 6.2], 0.07, 0.03, 0.12)
    left, right = pulses([1.0], 0.12, 1.2, 0.12, 0.6), pulses([3.5], 0.12, 1.4, 0.12, 0.7)
    g.clip("Idle", 8.0, {
        **sides("eyeBlink", blink), **sides("mouthSmile", [(0, 0.1), (3, 0.25), (6, 0.08), (8, 0.1)]),
        "eyeLookOutLeft": left, "eyeLookInRight": left, "eyeLookInLeft": right, "eyeLookOutRight": right,
        **sides("eyeLookUp", pulses([5.6], 0.12, 0.8, 0.12, 0.4)), "browInnerUp": pulses([5.5], 0.3, 0.8, 0.4, 0.5),
    })

    # a line said: the time of each sound, how far the jaw opens, how round and how wide the lips are
    said = [(0.10, 0.5, 0.0, 0.2), (0.28, 0.1, 0.0, 0.0), (0.42, 0.75, 0.0, 0.1), (0.60, 0.25, 0.8, 0.0), (0.78, 0.0, 0.0, 0.0),
            (0.92, 0.45, 0.0, 0.5), (1.08, 0.2, 0.0, 0.5), (1.24, 0.6, 0.6, 0.0), (1.44, 0.15, 0.9, 0.0), (1.62, 0.0, 0.0, 0.0),
            (2.05, 0.0, 0.0, 0.0), (2.17, 0.85, 0.0, 0.2), (2.38, 0.2, 0.0, 0.4), (2.52, 0.4, 0.0, 0.6), (2.68, 0.05, 0.0, 0.0),
            (2.82, 0.5, 0.8, 0.0), (3.02, 0.3, 0.3, 0.0), (3.18, 0.65, 0.0, 0.1), (3.42, 0.0, 0.0, 0.0), (4.0, 0.0, 0.0, 0.0)]
    talk = pulses([1.7, 3.5], 0.07, 0.03, 0.12)
    aside = pulses([1.7], 0.1, 0.5, 0.1, 0.4)
    g.clip("Talk", 4.0, {
        "jawOpen": [(0, 0)] + [(t, 0.7 * j) for t, j, _, _ in said], "mouthPucker": [(0, 0)] + [(t, o) for t, _, o, _ in said],
        **sides("mouthSmile", [(0, 0)] + [(t, 0.6 * w) for t, _, _, w in said]), **sides("eyeBlink", talk),
        **sides("mouthLowerDown", [(0, 0)] + [(t, 0.5 * w) for t, _, _, w in said]),
        "browInnerUp": [(0, 0), (0.4, 0.6), (1.0, 0.1), (2.0, 0.0), (2.2, 0.9), (2.9, 0.2), (4, 0)],
        "eyeLookOutLeft": aside, "eyeLookInRight": aside,
    })

    # an expression after another, each held a while
    def pair(**shapes):
        return {n + s: w for n, w in shapes.items() for s in ("Left", "Right")}

    faces = [
        {**pair(mouthSmile=0.9, cheekSquint=0.7, eyeSquint=0.4, browOuterUp=0.3), "jawOpen": 0.2},
        {**pair(eyeWide=1.0, browOuterUp=1.0), "browInnerUp": 1.0, "jawOpen": 0.75, "mouthFunnel": 0.4},
        {**pair(mouthFrown=1.0, eyeLookDown=0.5, eyeSquint=0.3), "browInnerUp": 1.0, "mouthShrugLower": 0.6},
        {**pair(browDown=1.0, eyeSquint=0.7, noseSneer=0.7, mouthPress=0.6, mouthFrown=0.5)},
        {**pair(eyeLookUp=0.6, browOuterUp=0.5), "cheekPuff": 1.0, "mouthPucker": 0.6},
        {**pair(mouthSmile=0.6), "mouthSmileLeft": 0.9, "eyeBlinkLeft": 1.0, "cheekSquintLeft": 0.8, "browDownLeft": 0.4},
    ]
    names = sorted({n for f in faces for n in f})
    tracks = {n: [(0.0, 0.0), (0.3, 0.0)] for n in names}
    for i, f in enumerate(faces):
        for n in names:
            tracks[n] += [(0.6 + 1.7 * i, f.get(n, 0.0)), (2.0 + 1.7 * i, f.get(n, 0.0))]
    for n in names:
        tracks[n].append((0.6 + 1.7 * len(faces), 0.0))
    g.clip("Expressions", 0.6 + 1.7 * len(faces), tracks)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
