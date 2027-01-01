# Assets

The meshes and the materials of a scene are assets (`balder::scene::asset`): resources loaded once, cached by their
paths and shared by every node using them. A node of the scene is not its mesh: a `MeshInstance3D` references a mesh
asset and a material for each of its parts, and swapping either keeps the node, its id, its transform and the nodes
under it. A crate of a game is a mesh node, or an actor with a mesh node under it.

```
let crate = Assets::mesh("res:/models/crate.glb");
let painted = Assets::material("res:/materials/painted_wood.material");

let dmut a = copy MeshInstance3D("crate", alias level, alias crate);
let dmut b = copy MeshInstance3D("painted-crate", alias level, alias crate, materials-> copy [(painted)?]);
let dmut floor = copy MeshInstance3D("floor", alias level, alias Assets::mesh(MeshAsset::PLANE));
```

## Meshes

A `MeshAsset` is the geometry of a model file or of a primitive, in parts (`SubMesh`): a part is the geometry of the
meshes of the file sharing a material (`MeshGeometry`, its vertices, its levels of detail and its clusters), the
material it is drawn with by default, and whether its vertices have texture coordinates. A skinned model keeps its
skeleton (`MeshAsset.skeleton`), the parts their skins.

| Path | Mesh |
|---|---|
| `res:/models/crate.glb`, an absolute path | a model file read by assimp (`MeshAsset::read`), its parts in the unit box standing on its origin (x and z in [-0.5, 0.5], y in [0, 1]), each drawn by default with the material of the file it names |
| `engine:/meshes/cube`, `engine:/meshes/sphere`, `engine:/meshes/plane` | a built-in primitive (`MeshAsset::CUBE`…, `MeshAsset::builtin`), one part of the default material, never read from a file |

A model file keeps every attribute its vertices have (normals, tangents, texture coordinates, colours, bones), the
shader of a material reading those it needs (`MeshArray::compactVertices`). Its levels of detail are built unless asked
otherwise (`Assets::mesh(path, lods-> false)`), the two being cached apart. The mesh also gives the colliders of the
physics: the hulls of its parts (`hulls`), their triangles (`triangles`) and the convex decomposition saved next to its
file (`decomposition`, see `doc/physics.md`).

The events of the clips of a file are saved next to it (`ClipEvents`, `walk.glb` giving `walk.events`), a toml of an
`[[event]]` each: its `clip`, its `name`, its `time` and its `duration` in seconds, 0 when it is left out. They are read
with the clips (`Assets::clips`), and shipped with them by the export; a file that cannot be read is logged, the clips having
no events.

The shapes of a glTF (its morph targets, the shape keys of Blender) are read with their names (`mesh.extras.targetNames`) and their
weights at rest, the shapes of one name in several meshes of the file being one: the jaw moves the skin and the teeth. A
clip weighs them by its own tracks, blended between the clips, the layers and the states of a machine as the joints are, and the
code holds some over the clips; *Shapes held* does it in the inspector, and in the scene file. `./face` shows a face of fifty-two.

```
let dmut face = copy MeshInstance3D::fromFile("face", alias level, "res:/models/face/Face.gltf");
face:.play("Talk");
face:.holdShape("browInnerUp", 0.8f);   // whatever the clip says of it
face:.releaseShape("browInnerUp");      // the clip again
```

## Materials

A `MaterialAsset` is the factors and the maps of a surface (a `MaterialConfig` and a `MaterialMaps`), named by its path:

| Path | Material |
|---|---|
| `res:/materials/brick.material` | a `.material` file (`MaterialAsset::read`, `save`) |
| `res:/models/crate.glb#0` | the first material of a model file, embedded in its mesh asset (`MaterialAsset::embeddedPath`), named as the file names it |
| `local:<uuid>` | a material local to a scene file, written in a block of the file (`MaterialAsset::local`, see the scene files of `doc/editor.md`) |
| `engine:/materials/default` | the default material (`MaterialAsset::DEFAULT`), a white dielectric, fully rough, built in |

A `.material` file is a toml of the entries of a material (`MaterialAsset::entries`), its version first, the maps it
has not left out; a block of a material local to a scene file has the same entries, written as the entries of a node:

```
# A material of Balder, its factors and the paths of its maps (see MaterialAsset)
version = 1
base-color = [0.8, 0.3, 0.2]
emissive = [0.0, 0.0, 0.0]
metallic = 0.0
roughness = 0.6
specular = 0.5
occlusion = 1.0
normal-strength = 1.0
emissive-strength = 1.0
tiling-u = 2.0
tiling-v = 2.0
offset-u = 0.0
offset-v = 0.0
base-color-map = "res:/textures/brick.png"
normal-map = "res:/textures/brick_normal.png"
```

| Entry | Value |
|---|---|
| `base-color`, `emissive` | a linear colour, multiplying the texels of the map of the same name (decoded from sRGB) |
| `metallic`, `roughness`, `specular`, `occlusion` | as `MaterialConfig` has them |
| `normal-strength` | how far the normal map bends the normals (the scale of the normal texture of glTF), 0 flat, 1 as the map is |
| `height-depth` | how far under the surface the black of the height map is, in world units, 0.02 by default |
| `blend` | what is seen through the surface: `"opaque"` nothing, the default; `"blended"` it fades whole, its reflections too (a ghost, smoke); `"glass"` its reflections stay whole (glass, water) |
| `opacity` | how much a blended surface hides what is behind it, from 0 to 1; read by no opaque one |
| `softness` | the distance a blended surface fades over in front of an opaque one, in metres, 0.05 by default, 0 for a sharp edge |
| `translucency` | how much of the light reaching the other side of the surface goes through it, from 0, the default, to 1: a leaf, cloth, paper (see *The light through thin surfaces* in `doc/render-graph.md`) |
| `translucency-color` | the linear colour this light takes, multiplying the one of the surface, white by default |
| `tessellation` | in how many pieces the sides of the triangles are cut at most when they are seen closely, their points moved down to the heights of the material (see *The surfaces tessellated* in `doc/render-graph.md`; `./chalk` shows some), 64 at most; 0, the default, draws the mesh as it is |
| `noise-depth` | how deep the cracks made by a noise dig in a surface tessellated, in world units, 0 by default |
| `noise-size` | how far apart the largest cracks are, in world units (in texture coordinates on a skinned mesh), 0.5 by default; smaller ones come with the eye |
| `emissive-strength` | the factor of the emissive colour, above 1 for an HDR glow |
| `tiling-u`, `tiling-v`, `offset-u`, `offset-v` | the texture coordinates of every map: those of the vertices times the tiling plus the offset |
| `base-color-map`, `metallic-roughness-map`, `normal-map`, `occlusion-map`, `emissive-map`, `height-map` | the path of a texture, the maps as `MaterialMaps` has them |
| `translucency-map` | the path of how much light goes through each point (red), multiplying `translucency`, in a linear space: dark on the veins of a leaf and where a sheet is thick |
| `graph` | the path of a blueprint of the kind `material`, giving the surface (see *The graph of a material*) |
| `parameters` | the values given to the parameters of the graph, `"heat = 2; tint = 1, 0.4, 0.1"`, the others having those of the graph |

Each part a node draws takes a `Material` of its own from the asset (`MaterialAsset.instance`), a metallic/roughness
material without its maps when the vertices of the part have no texture coordinates. The materials share one shader
whatever their maps (`pbr.toml`, see *The maps of the materials* in `doc/render-graph.md`), drawn by one multi-draw, and
the parts of the same geometry draw as instances of one command.

A material changes an entry at a time (`setValue`) or all of them (`setValues`, the `values` it had given back), its
`revision` counting the changes; `duplicate` copies it under another path. The mesh nodes drawing it follow it once
told (`MeshInstance3D.refresh`, `MeshInstance3D::refreshUnder` for the nodes under a root): a part whose maps are the
same takes the new factors in place (`IndexedMesh3D.setMaterialConfig`, its material word written again), a part whose
maps changed, or which became blended or opaque, or began or stopped letting light through, is drawn again by a new mesh, where the old one was among the children of the node.

The built-in cube, sphere and plane have texture coordinates and tangents: an image is whole on each face of the cube and on
the plane, and wraps the sphere once.

A material blended is drawn after the opaque ones, from the farthest mesh to the closest (see *The blended materials* in
`doc/render-graph.md`; `./glass` shows some). A glTF material of the `alphaMode` `BLEND` is blended, with the alpha of its base
colour for opacity and no `softness`, brows or a decal lying on a surface, and so is a material of an OBJ file less than opaque.

The height map gives a surface a depth without a triangle more (see *The heights of the materials* in
`doc/render-graph.md`): red, its white is the surface of the mesh and its black `height-depth` under it. glTF has no such
map: a `.gltf` or a `.glb` names it in the `extras` of the material, where Blender writes the custom properties, under the
names of the entries of a `.material` file (`GltfExtras`); the path is relative to the file, or qualified:

```
{ "name": "wall", "extras": { "height-map": "wall_height.png", "height-depth": 0.05 } }
```

`translucency`, `translucency-color` (an array of three numbers) and `translucency-map` are read there too, as are `tessellation`, `noise-depth` and `noise-size`.

### The graph of a material

A blueprint of the kind `material` (*New blueprint ▸ Material*, `surfaceLibrary`) computes the surface: textures, coordinates,
position, time, noise and maths, linked to its *Surface* node. Nothing of it is run: `SurfaceWriter` writes it as GLSL,
`SurfaceShader` compiles this GLSL in the shader binding its maps (`pbr_bound.frag` under `BALDER_GRAPH`), so the skinned
meshes, the depth prepass, the shadows and the debug views stay those of this shader.

- **What it gives.** An input of *Surface* neither linked nor typed keeps what the maps of the material give. The factors of the
  material still multiply the graph, but the metalness, the emissive colour and the translucency, 0 by default, whose place it takes when it gives
  them (`emissive-strength` still multiplies it).
- **Its opacity.** The pin *Opacity* is read by the materials blended only, multiplied by their `opacity`: the graph says where the
  surface hides what is behind it, the material whether it is blended.
- **Its translucency.** The pin *Translucency* is how much light goes through the surface at each point: the veins of a leaf. Linked or
  typed, it makes the materials of the graph thin, both their sides being drawn; `translucency-color` still colours this light.
- **One shader by graph.** The materials naming the same graph share its shader; each graph adds one multi-draw to a scene for each
  set of maps of its materials, which are bound and not read in the images of the scene. What
  differs between those materials are their factors, their maps (read by the node *Map of the material*) and the **parameters**
  of the graph: the nodes *Number parameter* and *Colour parameter* have a name and a default value, and a material gives them
  its own in its entry `parameters`, or by code: `material:.setParameter("heat", 2.0f)`, then `MeshInstance3D::refreshUnder`.
  A parameter changed compiles nothing. A material holds 16 numbers of them, a colour taking three.
- **Its limits.** 8 images besides the maps of the material; the vertices are not moved; a mesh without texture coordinates gives
  the graph 0 for them.
- **Where it is compiled.** In `compiled:/materials/<key>/`, `target/compiled` of the project, the key being a hash of what the
  graph writes and reads; it is compiled again when the sources of the engine change. This needs `glslc`. An exported game ships
  the shaders compiled for release and compiles nothing.
- **A graph with a problem**, incomplete or refused by `glslc`, leaves the material drawn with its maps, the log telling why; the
  export refuses it.

## Data assets

A `.data` file holds the values of a record the game declares with `#[dataAsset]` (see `doc/actors.md`): the type of the
class, then its fields, written as the properties of the nodes of a scene file are, a field at its default left out:

```
data 1;

surface {
    grip: 0.2;
    sound: "res:/sounds/ice.ogg";
}
```

`Assets::data(path)` gives the `DataAsset`, whose `to!{T}()` builds the record; `DataAsset(path, className, value)` and
`save()` write one. A field the class does not have, or a value it does not take, is refused, the error telling its line;
the editor reads leniently instead, dropping it and saying so (`DataAsset.dropped`), since a class changes while its files
exist. A scene file declares the ones its nodes name, `asset <key> data "<path>";`. The classes come from the library of
the game: when the editor closes it the data assets read are forgotten (`Assets::forgetData`).

In the editor, *New data asset* in the menu of the Files panel lists the classes of the game and writes a file in the
folder right clicked, named in place; *Open*, a double click, or the `→` of a property naming it opens it in a tab (see
*Documents* in `doc/editor.md`). The export of a game takes the data assets its scenes name and the files they name in
turn, and reports a missing one, or one of another class than the property asks for.

## Effects of particles

A `.data` file with a `particle-effect` holds the values of a `ParticleEffect`, a data asset of Balder a `ParticleSystem3D` plays:

```
data 1;

particle-effect {
    rate: 60;
    shape: cone;
    radius: 0.2;
}
```

The fields left out keep their defaults, and the comments of `ParticleEffect` tell each one:

| What | Fields |
|---|---|
| when particles are born | `rate`, `bursts`, `duration`, `loops`, `startsFull`, `most` |
| where | `shape` (`point`, `sphere`, `cone`, `box`, `mesh`), `radius`, `angle`, `box`, `onSurface`, `surface` |
| how they move | `life`, `speed`, `inherited`, `gravity`, `wind`, `drag`, `turbulence`, `eddies`, `eddySpeed`, `follows` |
| what they hit | `collides`, `bounce`, `slide`, `diesOnHit` |
| how they look over their life | `size`, `sizes`, `colors`, `opacities`, `rotation`, `spin` |
| their image, or their mesh | `image`, `columns`, `rows`, `imageRate`, `anyImage`, `blend`, `facing`, `stretch`, `strength`, `lit`, `softness`, `mesh` |

A node `particles` of a scene (`ParticleSystem3D`, *Add ▸ Particles*) plays one:

```
asset fire data "res:/effects/fire.data";

node #44444444-4444-4444-8444-444444444444 particles "fire" {
    position: 0 0 2;
    effect: @fire;
}
```

- **`starts`**, true by default: the effect is played as its node enters the scene. Otherwise it waits for `play`, called by the code of an
  actor or by a signal connected to it. `restart` removes the particles there first, `stop` lets them live on.
- **`event`**: under a skinned mesh, at any depth, the effect is played each time the clips cross the event of that name, and at no other
  time: sparks as a blade hits, dust at each step. An effect which loops is played while an event that lasts does, and for its `duration`
  at another one.
- **`finished`** is the signal of an effect with an end, once its last particle is gone.

The particles are bounded three times:

- **By system**: `most`, and 262144 (`MOST_PARTICLES`) whatever an effect asks for. Only the places which may hold a particle are
  moved and drawn, not the whole ring of the system.
- **By distance**: every particle is born within `whole-within` metres of the eye (30), then fewer and fewer, down to a tenth, the
  images being larger to cover as much. Beyond `gone-beyond` (0 for never) nothing is moved nor drawn, the effect thinning out over
  the last quarter of the way. A system the camera does not see costs nothing on the GPU.
- **By scene**: the systems the camera sees share `Scene.particleBudget`, 100000 by default, `particles` of the table `[render]` of
  a project. Past it, the farthest systems lose theirs first (`shareBudget`). The particles there live on, so the number follows
  over a life, and those a game asks for by `burst` are all born.

`example/particles/main/activity/effects.yr` holds a fire, smoke, sparks, debris, motes and rain (`./particles`).

## The cache

`Assets` holds the assets loaded, by their paths: `Assets::mesh(path, lods)` and `Assets::material(path)` load an asset
the first time it is asked and give the same one afterwards, `Assets::register` puts a material made by the program (or
a local one) under its path, `forget` and `clear` drop assets, the nodes using them keeping them; `Assets::data(path)` does as much for the data assets. A model file reads
its materials into the cache, so that a material embedded in it is the same whether its mesh was read with its levels
of detail or without. A mesh whose geometry released its vertices once placed in a scene (`MeshAsset.isReleased`) is
read again when asked, a node drawing it elsewhere needing them.

## Prefabs

A prefab is a scene file of one node under its root, with the nodes under it, placed in the scenes by reference
(`PrefabAsset`, `Assets::prefab`). The file of a scene names it as an asset of the kind `prefab`, and an instance of it by
its key, in the place of the kind of a node:

```
asset foe prefab "res:/prefabs/foe.scene";

node #55e48188-721f-41ff-97a8-8fedd19b7317 @foe "foe" {
    position: 3 0 2;
    speed: 2;
}
```

An instance has a name, a position and a rotation of its own, and shares everything else with the prefab: its entries are
the values that differ, `none` for a reference or a signal the prefab gives and it does not have. Naming a signal gives the
instance all its connections of that signal. The nodes under an instance are never in the file: they are those of the
prefab, read each time the scene is, so a change of the prefab changes every instance. Their ids come from the one of the
instance and their own in the prefab (`combinedId`), the same each time, so the scene can name them. A prefab holds
instances of others; one holding an instance of itself, directly or not, is an error telling the files on the way.

A game adds an instance to its scene while it is played:

```
let dmut foe = alias Assets::prefab("res:/prefabs/foe.scene").instantiate("foe", alias parent);
```

From an actor, `Scene::instantiateLater` adds it once every actor ticked (see `doc/actors.md`). `Assets::preload(path)` loads
the meshes, the materials, the clips and the data assets of the nodes of a prefab, and those of the prefabs they name, once:
its meshes keep their vertices (`MeshAsset::keep`), so that no file is read again for the instances created later.

The materials local to the file of a prefab are those of its instances. The export of a game follows the prefabs its scenes
name, with the files they name in turn.

## Mesh nodes

A `MeshInstance3D` draws its mesh through meshes under it, one per part (`IndexedMesh3D::sharing`, named `__draw_<i>__`,
left out of the scene files and of the outline): the nodes of one mesh share its geometry, placed once in the geometry
pool of each shader. A slot of `materials` gives a part another material, none (or no slot) drawing it with its own
(`materialOf`); `setMesh`, `setMaterials` and `setCastShadow` build the draws again. The node also forces a level of
detail (`forcedLod`), poses a skinned mesh (`pose`, `fitClip`) and copies another (`copyOf`, the same mesh and
materials). A click on one of its draws selects it (`selectedOnClick`).

An actor moves the face or the limbs of a mesh over what its clips play with `layOver(shapes, joints-> joints)`: each `LaidShape` takes a share
of the weight the clips give a shape, each `LaidJoint` adds to the pose of a joint. It stays until it is called again, goes under the shapes held by
the game or the inspector, and is not saved. One actor at a time lays on a mesh (see *The face* in `doc/plugins.md`).

Its schema (`MeshInstance3D::schema`, group *Mesh*) gives the scene files and the inspector its `mesh` (an asset of the
kind `mesh`, required), its `materials` (`PropertyKind::ASSETS`, assets of the kind `material`), `lods` and `shadows`,
every one changed on a node built.
