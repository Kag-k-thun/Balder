# Plugins

A plugin is a set of actor classes and of files several games use: a terrain, a vegetation, a water. The engine keeps the
basics every game needs; what only some games do comes as a plugin. It is a gyllir package of its own, whose shared library the editor and the games load before the one of the game (`Plugins`, `balder::game`).

The plugins of Balder itself are in its directory `plugins/`; `plugins/terrain` is the example of this page. Others are in a
repository of their own.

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
