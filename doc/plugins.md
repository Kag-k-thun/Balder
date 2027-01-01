# Plugins

A plugin is a set of actor classes and of files several games use: a terrain, a vegetation, a water. The engine keeps the
basics every game needs; what only some games do comes as a plugin. It is a gyllir package of its own, whose shared library the editor and the games load before the one of the game (`Plugins`, `balder::game`).

The plugins of Balder itself are in its directory `plugins/`: `terrain`, the example of this page, and `foliage` (see *The
foliage*). Others are in a repository of their own.

## Using one

*Project → Add a plugin* lists the plugins coming with the engine, those the project uses greyed. A click adds one, with those
it needs, to the `project.toml` of the project, builds its library when it is not, and loads it, the scenes opened staying.

The `project.toml` can be written by hand too, which is the way to use a plugin from elsewhere: the names of the plugins, with
`engine` for one coming with the engine, else their directories, absolute or from the one of the project. The project is
opened again to read it. To stop using a plugin, remove its line.

```
[plugins]
terrain = "engine"
water = "../water"
```

From there the editor builds their libraries when they are older than their sources (as it opens the project, and by
**Compile**), then loads them, then those of the game. Their classes are in the *Add* menu, and their files are after those of
the project in the Files panel, under `plugin:/terrain`. A project can do with plugins alone, without a library of its own.

The project only reads the files of a plugin: the Files panel does not rename, duplicate or delete them, and saving one opened
in a tab is refused. Copy a file in `res/` to change it.

The library of a game that names the classes of a plugin (casts a node to `Terrain`…) depends on it in its `gyllir.toml`. The
plugin is left to the program loading both, as Balder is:

```
[targets.my_game]
type = "shared"
package-root = "my_game"
dependencies = ["terrain"]
host-provided = ["terrain"]
output-dir = "target/lib"

[dependencies]
terrain = { version = "*", url = { local = "path/to/balder/plugins/terrain" }, link-targets = ["terrain"] }
```

`dependencies` lists the plugin and not Balder, which comes with it: gyllir 1.24 gives the compiler both paths to Balder when
both are listed, and the build fails (`declaration of balder shadows a previous declaration`, GYL-111). gyllir checks a local dependency
out of git: the directory of the plugin has to be a repository with a commit.

## Writing one

```
terrain/
    plugin.toml              # its name, what it needs
    gyllir.toml              # its library, a shared one, depending on Balder as the one of a game does (by "../.." in plugins/)
    src/terrain.yr           # the root module: its actor classes go under it
    res/…                    # its files, named plugin:/terrain/…
```

```
name = "terrain"                       # lowercase letters, digits and '-'; the name the projects list it by
description = "A ground made of a height map"
needs = ["other-plugin"]               # the plugins its library uses, loaded before it, none when left out
include = ["textures"]                 # the files and the folders of res/ its code loads by itself, shipped by the exports
```

- **A plugin of files alone** (models, textures, materials, prefabs, sounds…) has no `gyllir.toml` and no `src/`: its
  `plugin.toml` and its `res/` are enough.
- **The names of the classes** start with the one of the plugin: `terrain`, or `terrain-…`. Another name is refused, so that two
  plugins, or a plugin and a game, never declare the same class.
- **The files** of `res/` are named `plugin:/<name>/<file>`, in the code, the scenes and the materials alike.
- **An actor made of several properties** builds itself in `onPropertiesSet`, called once as all its properties are given (a
  scene read), then after each change (the inspector, an undo, a blueprint), rather than in the setter of each.
- **The nodes an actor makes under itself** take reserved names (`__tile__`): they are left out of the scene files and of the
  outline, and a click on one selects the actor.
- **Templates**: a cast to an instance of a template class (`Signal!{T}`…) made by another library fails, each library having its
  own. Casts to plain classes work between a game and its plugins.

## What goes wrong

A plugin that cannot be loaded is told in the log, and in the status bar of the editor; the others are loaded, and the nodes
of its classes stay in the scenes as unknown ones, written back as they were read. The reasons: its directory or its
`plugin.toml` is missing, it is listed by another name than its own, it needs a plugin the project does not have or two
need each other, its library is not built, it is built by another version of the compiler than the engine, or against an engine
too different for its library to be opened.

An export refuses a project with such a plugin.

## In an exported game

The export builds the plugins in release and copies them in the folder of the game: their libraries, and of their files those
the scenes name and those of `include`. The game reads them there, whatever directory its `project.toml` tells.

```
export/my_game/
    plugins/terrain/plugin.toml
    plugins/terrain/lib/libterrain.so
    plugins/terrain/res/…
```

## The foliage

`plugins/foliage` grows grass, bushes and trees over the surfaces of a scene, whatever draws them (a `Terrain`, a mesh).

1. *Add → Foliage* adds a `foliage` node. Its *Plant* is a data asset `foliage-plant`, dropped on it or chosen in its tab: `meadow`,
   `bush`, `broadleaf` and `conifer` come with the plugin, in `plugin:/foliage/data`. A forest is several of these nodes, one for each
   kind of plant.
2. The node selected, *Paint* (B) paints its plants (see `doc/editor.md`). A plant grows at one place of each square of a grid,
   always the same: painting twice at the same place adds nothing. The slopes steeper than *Steepest ground* stay bare.
3. Their leaves and their blades let the light through (`translucency` in the `extras` of the materials of their glTF files, see `doc/assets.md`): they glow
   against the sun. A plant of your own says it in its materials.
4. A `foliage-wind` node gives the wind they bend in, one by scene.

A **plant** tells its meshes, each with how often it is chosen and the mesh of a few triangles taking its place far away (*Far mesh*),
how many grow by square metre, their sizes and how they lean, how far they are drawn and how they thin out before, how much
they bend and shake in the wind, how far they cast shadows, and the radius and the height of its trunk. Copy a file of the plugin in `res/` to make
another. The look of the plants painted follows the plant as it is saved; where they are, their sizes and their turns stay.

The plants of a node are instances found and drawn by the GPU (`InstancedMesh3D`, see `doc/render-graph.md`), written in the scene
file as one text; they are not nodes, a click goes through them. Only trunks stop the bodies, as one static body for each
node, and are walked around by the navigation once it is baked. The plants cast shadows in the light of the sun only, and those
hidden behind a hill are still drawn. They do not follow a ground that is moved or changed after they were painted: erase
them and paint them again.

`tools/plants.py` makes the meshes and the images of the plants of the plugin.
