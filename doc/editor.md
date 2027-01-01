# The editor

The editor of Balder lives in `editor/`, beside the library, as the start of a game engine editor. It edits a
project: it opens on the project manager, then the editor window shows the outline of the scene on the left, over
the files of the project, its viewport in the middle and the inspector of the node selected on the right, under a top row and above a status bar.
The top row holds the logo, the menus (Scene, Project, Add, Edit, View, and Gizmo: Select, Translate, Rotate and Scale, Q, W, E
and R, as the tools of the toolbar of the viewport), a seam, the tabs of the scenes opened (see the
documents below), then Compile, the camera the game is played through, and Play, Pause, Step and Stop (see *Playing*
below). The window reads as one:
no space between its panels but a seam of a pixel (`$edge`), the space inside the rows and never around them, bars and
rows of 22 to 32 pixels (the top row 32, the items of the menus 24 with their shortcut right-aligned and muted, the
rows of the outline 22, the headers of the sections of the inspector 24, the status bar 22), square panels and corners
of 3 pixels for the fields and the buttons, 4 for the popups (`editor/ui/theme.style`).

```
gyllir build editor
target/bin/balder-editor                                       # the project manager
target/bin/balder-editor --project path/to/game                # the editor, on a project
target/bin/balder-editor --project path/to/game --scene res:/scenes/level.scene
target/bin/balder-editor --engine-dir path/to/balder           # run from elsewhere than the engine's directory
target/bin/balder-editor --project path/to/game --export path/to/folder  # export the game, without a window
target/bin/balder-editor --project path/to/game --bake-navigation  # bake its navigation meshes (doc/navigation.md)
```

| Directory | Holds |
|---|---|
| `editor/src` | the sources, the library `balder_editor` (the target `balder-editor` of `gyllir.toml`, built as `libBalderEditor.a`), its entry `runEditor` |
| `editor/bin` | the `main` of the editor, the target `editor` (built as `balder-editor`, `exports = true`) |
| `editor/ui` | the `.gui` and the `.style` files of its interface |
| `editor/templates` | the templates a new project starts from (`empty`, `third_person`) |
| `editor/editor.toml`, `editor/manager.toml` | the configurations of the window of the editor and of the project manager |

## Projects

A project is a game made with Balder, a directory as Godot or Unreal have one:

```
my_game/
    project.toml             # its name, its scenes by name, the scene the game starts with, its settings
    gyllir.toml              # the library of the game, a shared one, depending on Balder
    gyllir.toml.override     # the link of Balder to the engine of the editor, local, ignored by git
    src/my_game.yr           # the root module of the library: its actor classes
    res/scenes/main.scene    # its files, named res:/… (scenes, models, textures...)
    .gitignore
```

```
# The project of a game made with Balder: its name, its scenes by name, the scene the game starts with, then its settings
name = "My game"
main-scene = "main"
loading-screen = "res:/ui/loading.gui"  # what covers the image as a scene is loaded, none when left out
flow = "res:/game.flow"           # the states of the game, none when left out (see doc/flow.md)
user-folder = "my-game"           # the folder of the saves and the settings of the player, made from the name when left out

[scenes]
main = "res:/scenes/main.scene"

[plugins]                         # the directories of the plugins, by their names (see doc/plugins.md)
terrain = "engine"

[window]                          # the tables BalderConfig reads: [window], [vulkan], [timer], [shadow], [physics]
name = "My game"
width = {relative = 0.8, min = 1280}
height = {relative = 0.8, min = 720}
resizable = true

[vulkan]
version = 13                      # the version of Vulkan asked for, 1.3 when left out; a device of an older one is used without
                                  # what it lacks (the culling on the GPU, the maps of the materials in one array)

[render]
resolution = [1280, 720]          # the resolution the scene of the runtime renders at, scaled to the window
particles = 100000                # the most particles seen at once, the farthest effects losing theirs past it

[actions]                         # the input actions of the game (see doc/actors.md)
forward = ["key:W", "pad:lefty-"]
jump = ["key:Space", "pad:a"]
aim = {bindings = ["mouse:right", "pad:lefttrigger+"], dead-zone = 0.3}

[export]                          # see Export below
include = ["res:/audio"]          # files or folders the code loads by path, shipped as they are
archive = true
decomposition = {hulls = 16, vertices = 32, concavity = 0.01, resolution = 64}
```

The scenes are named, the game loading a scene by its name (`changeScene`) and the export knowing the scenes it ships.
A project has no `main`: its library holds what the game adds to the engine, and the runtime of Balder
(`balder-runtime`, see *The runtime* below) loads it and plays its main scene, as Unreal's launcher module runs the
module of a game. `Project` (`balder::game`) reads and writes the file, the same for the same project, the engine tables
kept as they are read; the runtime opens its window with `BalderConfig` of the file itself, which ignores the other
tables. `Project::install` makes a project the one the program runs: its directory the one `res:/` names, its input
actions the ones the scenes read.

- **The library of the game.** The `gyllir.toml` of a project declares the library of the game as a shared target
  (`type = "shared"`, `libmy_game.so` in `target/lib`), its actor classes (see `doc/actors.md`), compiled against
  Balder without linking it (`host-provided = ["Balder"]`) and by the compiler Balder pins (`[compiler]`, filled from
  the engine's `gyllir.toml` at the creation of the project): the editor holds Balder and the std, linked with its
  symbols exported (`exports = true`), so that the library runs on the runtime of the editor. The editor loads it
  (`GameLibrary`, `etc::dl`'s `SharedLibrary`), the `#[actor]` tags of its classes registering them as it opens; one
  library is loaded at a time, so that two projects never share the registry of the node classes. A library that
  cannot be loaded (a missing symbol, a library built against another Balder) is told in the status bar, the actors of
  the scenes kept as unknown ones. A project made with the template of BAL-128 (an `editor` target linking the library
  of the game) opens, its `editor` target ignored, the status bar telling how to make its library a shared one.
- **Paths.** `res:/` names the files of the project (`setProjectPath`), `engine:/` and `shaders:/` the files of the
  engine (`setEnginePath`): its shaders, the files of its dialogs, its fonts, its images and its tables of colours. The
  two are the same directory unless one moves, the examples and the tests running from the engine's directory; the
  fonts of the project are registered before the engine's (`FontRegistry::ENGINE_FONT_DIR`). The editor moves the
  project path to the project it opens, its own files staying under the engine's directory (`--engine-dir`). A scene or
  a model chosen under the `res/` of the project is written `res:/…` (`qualifiedPath`), so that the project moves with
  its files.
- **The project manager** (`ProjectManagerActivity`) is the first window: the projects opened last, their names, their
  folders and when they were opened, the one opened last first (a project whose `project.toml` is gone listed as
  missing). A double click, Enter or *Open* opens one in the editor window, the manager closing. *New project…* asks
  for a template, a name and a location, and creates the project in a new folder of the location named after it (`My
  Game` in `my_game`) from the template chosen (`ProjectTemplate`): *Empty* (`editor/templates/empty`, a ground, a cube
  and a sphere, an empty library) or *Third person* (`editor/templates/third_person`, an actor class `Player` over
  `CharacterBody3D` walking, running and jumping with its camera under it, a stair of crates up to a platform, a ramp,
  a tall crate and a crate pushed around), the dialog telling what each holds. A template has `{{name}}`, `{{package}}` and
  `{{compiler}}` filled in the names and the contents of its files, a name starting with `_` starting with a dot, the
  scenes given ids of their own); *Import…* opens the folder of a project; *Remove from the list* forgets one, its
  files staying. The list is kept in `$XDG_CONFIG_HOME/balder/projects.toml` (`~/.config/balder/projects.toml`,
  `RecentProjects`), with the scene of each project edited last, the folder it was exported to last (the one the
  next export proposes, `export`), and the location of the last project created.
- **The editor** opens on the scene of the project edited last, or on its main scene, or on a new scene. A library of
  the game newer than every source it is built from (the `.yr` files and the `gyllir.toml` of the project and of its
  dependencies, Balder included) is loaded first; otherwise the editor builds it in the background (`GameBuild`,
  `gyllir build <target> -v` in the folder of the project, its output in `.target/game-build.log`), the status bar
  telling how far (`BuildProgress`: the step, the target compiled and its modules, the steps of the last build, in
  `.target/game-build.steps`, telling how many to expect) and a bar on its right with a cross cancelling the build
  (see *Background tasks*), then loads it, the scene built again with its classes.
  **Compile**, the button on the right of the menu bar (or Ctrl+R), builds it again and reloads it, a change of the
  code of an actor taken without leaving the editor: the scene is described as its file would save it, its nodes
  dropped with the history naming them, the library closed (its classes unregistered, `unregisterActorClass`, the
  members and the schemas read from the classes dropped) and opened again, then the scene is built again from its
  description, read leniently (`SceneDescription (content, lenient-> true)`: an entry, a signal or a connection its
  class no longer declares dropped and logged, an actor of a class gone kept as an unknown one); the history starts
  again, the unsaved changes staying unsaved. A build that fails tells its first error in the status bar and in a
  dialog showing it as the compiler wrote it, its place and its code (`BuildErrorDialog`), with buttons opening, in the
  application of the desktop (`xdg-open`), the file of all the errors of the build, plain
  (`.target/game-build-errors.txt`), and its whole output; the library loaded stays. A scene saved
  under `res/` joins the scenes of the project, named after its file (`level_2` when `level` is taken), the first one
  becoming its main scene; a scene saved elsewhere is not one of its scenes. The title tells the scene and the project.
  *Scene → Back to the project manager* closes the editor for the manager, asking first about the unsaved changes, and
  closes the library of the game (not while it is being built).

## Playing

The scene shown is played in the viewport (`PlayBar`, mounted as `play`; `SceneEditor::play`), from the buttons on the
right of the top row or the keys of the window: **Play** (F5) runs a copy of the scene, its nodes described as its file
would save them and built again in their place (the materials local to the file staying those of the scene edited),
the nodes edited parked by the document as when another tab is shown; **Pause** (F7) makes the game wait, **Play**
(*Resume*) going on; **Step** (F6) plays one tick of the game paused (`EditableScene::step`); **Stop** (F8) drops the
copy and puts the nodes edited back as they were, with the nodes they had selected, whatever the game moved, spawned or
destroyed. While the scene is not played, its game does not run: its physics is not simulated and its actors are not
ticked (`EditableScene::ticks`: the nodes of no actor class are, the gizmos and the icons of the editor among them);
played, its actors tick and its physics steps (`EditableScene.playing`).

The choice before Play names the camera the game is played through, kept by each document (`PlayCamera`):

| Choice | The viewport shows |
|---|---|
| Active camera | the active camera of the scene (the camera `active: true`, else its first camera), the cameras the game makes active followed |
| a camera of the scene | that camera, by its id, whichever camera the game makes active |
| Editor camera | the game from the eye of the viewport, its controls moving it as they do |

Through a camera of the scene, the viewport leaves its controls (the keys and the moves of the mouse going to the game)
and its overlays out (the grid, the icons, the colliders, the axes of the view); through the editor camera they stay. In
both, a click selects nothing and the gizmo draws no handle. A scene without a camera is played through the editor
camera. The outline shows the nodes played. Only the properties of the nodes change while the scene is played (see
*Live tuning*): adding, removing, renaming and moving nodes in the tree are refused, the status bar telling to stop the
game first, undo and redo do nothing; *Save* writes the nodes edited, not the nodes
played; showing another tab, closing the scene, compiling the library of the game or going back to the project manager
stops the game first.

The game played reads the input actions of the project (`[actions]`, installed as the editor opens it and again once its
settings are saved), through the scene while the viewport has the focus: typing in a field of the inspector moves
nothing. Its requests are run at the updates of the editor (`PlayBar::update`) by the `SceneFlow` the runtime uses too:
`changeScene`, `addScene` and `removeScene` change the nodes played, the document shown staying the one played from, whose
nodes come back once the game stops; `quitGame` stops it. Nothing is played while the game is exported.

Play starts a run (`startRun`, see `doc/actors.md`), its seed told in the log: the one of the project settings (`[play] seed`),
the same random choices being made each time, or a new one when it is empty. To play a run again, type the seed of its log.

A **zone of a world** (see *Worlds* below) is played in its world, what the world follows put in it: at the spawn point of the
zone the closest to what the viewport looks at, or, when the zone has none, on the surface the viewport looks at, in the middle
of the zone when that is out of it (`ZonesMenu::startIn`, `World3D::moveFollowed`). The scenes of the other tabs are played as
they are edited, saved or not (`SceneFlow::useEdited`). A zone whose world has no node to follow is played from where the world
starts, the log telling it.

### Live tuning

A node played, selected in the outline, shows its values in the inspector as the game changes them, read ten times a
second (`PropertyRows::update`), the field being typed left alone. A field changed is given to the node played at
once, between two ticks, the shape of a body and the capsule of a character included; the projection of a camera and
the active camera, which replace or choose a node, wait for the game to stop, and a property without a setter is told.
These changes stay out of the history, and Stop drops them with the nodes played.

They are listed at the bottom of the inspector (`TuningPanel`), a box each, with the value of the scene edited and the
one given: `player: Dodge speed 6.5 → 6.7`. **Keep the checked** gives those checked to the nodes edited as one change
(`TuningCommand`), undone at once, while the game is played or once it is stopped; **Forget them** clears the list. The
list belongs to the document: it stays after Stop, and goes when the scene is played again or the library of the game
is reloaded.

What is kept is the part changed by hand (`Tuning`, `balder::scene::edit`), not the whole property: the height typed of
a node the game moved leaves its other coordinates as the scene has them, the speed of the second step of a combo leaves
its other steps; a list whose elements were added or removed is kept whole. The nodes played are matched with the nodes
edited by their ids: a node the game spawned has no counterpart, its changes are made but not listed, the status bar
telling so.

## Animated characters

A skinned mesh node owns the player of its skeleton (`MeshInstance3D.animation`), advanced while the scene is played.
Its *Animation* section gives the clip it starts with, among those of its files, and its speed; edited, the mesh holds
the first pose of that clip. *State machine* names a blueprint of the kind *Animation states* run instead of this clip, going from
a clip to another one and blending them (see *The states of an animation* in `doc/blueprints.md`); saved, it is read again by the meshes running it, the scene
played or not, each going on in the state it was in.

**Clip preview** (`AnimationPanel`), shown for a skinned mesh selected (the one under an actor is previewed in the tab of the actor),
poses the mesh at a time of any of its clips without playing the scene: *Play* plays the clip in a loop, the slider holds
it at a time, *Reset* gives the mesh its pose back, as selecting another node or playing the scene does. Nothing of it is
saved. *Add a clip file…* gives the mesh selected the clips of another file moving joints of the same names. *Edit the
events…* opens the clip picked on its timeline, in a tab of its own (see *Documents*).

A **socket** (a marker of the purpose `socket`) right under a skinned mesh follows one of its joints: *Follows the joint*
lists them, and *Add ▸ Socket* puts one under the skinned mesh selected. The nodes under the socket go with it: a sword in a hand, a hat on a head. Its transform is then the one from
the joint, whose position and rotation it takes but not the scale: what is under it keeps the scale of the mesh.

A **sensor** (`Sensor3D`, see *Sensors* in `doc/physics.md`) tells the bodies it meets, however fast it moves. *Add ▸ Sensor* puts
one under the socket selected, for it to move with the joint, or in the scene otherwise; it is sized with the white
squares of a volume. *Only during the event* lists the events of the clips above it that last, placed on their timeline:
the sensor detects while a clip is in one of that name. Its wireframe is red while it detects, in the clip preview, and
in the scene played once the overlays are shown. Its signal `hit`, and `hit-by` of the bodies, are connected in the panel
of the signals.

## Project settings

*Project → Settings…* (Ctrl+,) edits the settings of the project in a dialog (`ProjectSettingsDialog`,
`editor/ui/project_settings.gui`), written to its `project.toml` on OK, Cancel dropping them (they are not undone as
the changes of a scene are):

| Tab | Holds |
|---|---|
| General | the name of the project, its main scene, its loading screen (`loading-screen`, a `.gui` file), its flow (`flow`, a `.flow` file, see `doc/flow.md`), the files the export ships as they are (`[export] include`, separated by commas), the archive, the seed of the runs played from the editor (`[play] seed`, not read by the game exported), and the settings of the hulls the export decomposes |
| Window | the title of the window, its width and its height as a share of the screen and a minimum in pixels (written only when they are changed, the other entries of `[window]` kept), resizable, and the resolution the scene renders at |
| Input | the input actions, a row each with its bindings; *Add* and *Remove* an action, *Add a binding…* takes the next key (by its place on the keyboard), mouse button, notch of the wheel, gamepad button, or gamepad axis pushed past half its range as a binding of the action selected (Escape cancels), *Remove the last* drops its last binding, *Add a motion of the mouse…* binds the mouse moved one way; the dead zone, the sensitivity and the inversion of the action selected |

## Export

*Project → Export…* (Ctrl+Shift+E) exports the game to a folder chosen (the `export` folder of the project first, which
the templates ignore in git); `balder-editor --project <dir> --export <dir>` does the same without a window, printing each
step and the problems, exiting 1 when it fails. The export (`GameExport`, `balder::game`) runs in a thread of its own,
the status bar telling its step and the bar on its right how far it is, the cross beside it cancelling it (see
*Background tasks*); the game played is stopped first, and the library of the game is neither built again nor played
until it ends. Its steps, each told by its report (`ExportReport`):

1. **Check**: the files of the game are found from the scenes of the project (`ResourceSet`): the assets their nodes
   name (models, material files, data assets and the files they name, the maps of both, the hulls saved next to a model, the materials and the buffers an
   `.obj` or a `.gltf` reads beside it), the `[export] include`, and the files of the engine the runtime reads (its
   interface `engine:/config/game.gui`, the fonts, the images, the colour tables, the tooltips, the dialogs). A file
   missing and an actor of a class the library of the game does not declare (the dev build the editor loaded) are
   errors naming the scene and the node, and nothing is written.
2. **Decompose**: the models of the dynamic bodies shaped by their hulls are decomposed again when their file changed
   since (`ConvexDecomposition::isUpToDate`, by the checksum of the model), with the settings they were decomposed
   with, those of `[export] decomposition` for a model never decomposed; the hulls are saved in the project, next to
   their model, for the editor and the next export.
3. **Build the library and the runtime** in release (`gyllir build … --release --output-dir`, never replacing the dev
   library the editor loaded), the runtime from the sources of the engine (`getEnginePath`); their output goes to
   `.target/export.log` in the project, a failure showing its errors as a failed build of the library does.
4. **Compile the shaders** the game ships (`ShaderBuild`): every config of `DefaultShaders` but the gizmo of the editor,
   each SPIR-V file compiled again from its source with `glslc -O`, without `BALDER_DEBUG` (the debug views and the
   outline of the editor), stripped by `spirv-opt` when it is installed.
5. **Write** the folder, its scenes and its prefabs cooked (see *Cooked scenes*), in `<folder>.partial` renamed at the end,
   so that a failed export leaves the last folder as it was; then **pack** it in `<package>-<version>-linux-x86_64.tar.gz` when `[export] archive` is set.

```
export/my_game/
    my_game                  # balder-runtime, renamed after the game; finds the rest next to it
    project.toml             # the one of the project, naming the library: library = "lib/libmy_game.so"
    lib/libmy_game.so        # the release build of the library of the game
    plugins/terrain/…        # a plugin of the project: its library and its files (see doc/plugins.md)
    res/…                    # the files of the project the scenes name, the scenes cooked, and the [export] includes
    engine/res/…             # the files of the engine the runtime reads, and the shaders compiled for release
```

SDL3, Vulkan, assimp, harfbuzz and freetype stay libraries of the system.

### Background tasks

The export and the build of the library of the game (never both at once) show a bar on the right of the status bar,
with a cross cancelling them (`project::cancel`). The programs they run (`gyllir`, `tar`) are `LoggedProcess`es
(`balder::game`): each runs in a process group of its own (`setsid`), its pid written beside its log (`<log>.pid`), so
that a cancel stops gyllir and the compilers it started, SIGTERM first (the compilers removing the files they were
writing), SIGKILL 3 seconds later. An export cancelled (`ExportReport::cancel`) stops at its next step, or at the next
piece of the work of its step (a model decomposed, a shader compiled, a file copied), its `<folder>.partial` removed,
the last folder written staying; a build cancelled leaves the library loaded as it was.

## The runtime

`balder-runtime` (the target `runtime` of `gyllir.toml`, `runtime/`, linked with its symbols exported as the editor is)
plays a game: it reads its `project.toml`, installs it, loads its plugins (`Plugins`, see `doc/plugins.md`), then the library of the game (`GameLibrary::ofProject`: the
`library` the file names, else the shared target of its `gyllir.toml`), opens its window and plays its main scene in a
Scene3D filling it (`engine:/config/game.gui`) at the resolution of `[render]`, its active camera, or its first camera,
drawing it (`GameActivity`). The scenes the game asks for (`changeScene`, `addScene`, `removeScene`) are read in
the background, then built by `SceneFlow` (`balder::game`), under the loading screen of the project when it has one
(*Loading screen* in the project settings); `quitGame` closes the window. A run starts before the first scene, with the seed of `--seed`, or a new one.

```
target/bin/balder-runtime --project path/to/game               # a project, its dev library, the engine in the current directory
target/bin/balder-runtime --project path/to/game --scene level2 --engine-dir path/to/balder --library path/to/lib.so
target/bin/balder-runtime --project path/to/game --seed 1234   # the same random choices each time
export/my_game/my_game                                         # an exported game: the folder of the executable
```

## Documents

Each scene opened is a document (`SceneDocument`), in a tab of the top row (`TabBar`, see `doc/gui.md`): the name of
its file without its extension (`new scene` for a new one) after the icon of a scene, a dot while it has unsaved
changes, the tab shown on the colour of the panels and underlined in the accent. A document has its file, the history
of its changes (`EditHistory`), its selection and the eye of the editor camera (where it looks and the speed of its
flights), and switching tabs keeps them all.

- **One viewport.** The editor shows one document at a time, in its one scene (`SceneEditor::switchTo`): the nodes of
  the document left go out of the scene, under a root of their own, with the nodes it had selected and its active
  camera, and the nodes of the document shown come back, in their order, as Godot keeps the scenes of its other tabs
  out of its tree. The nodes keep their ids, their transforms and their meshes (an `EditableScene` keeps the vertices of
  its meshes, to enter it again), and the commands of the history keep naming them. The camera looked through is left
  for the editor camera first. The outline, the inspector and its panels follow the document shown.
- **Tabs.** A click on a tab, Ctrl+Tab (or Ctrl+PageDown) and Ctrl+Shift+Tab (or Ctrl+PageUp) show a document; a tab is
  dragged to another place among the tabs; its cross (on the tab shown and on the tab hovered), the middle button,
  Ctrl+W or *Scene → Close the tab* close it, and + after the tabs, Ctrl+N or *Scene → New scene* opens a new scene in
  a tab of its own.
- **Opening.** *Scene → Open a scene…* (Ctrl+O) opens a scene file in a tab of its own, or in place of the new scene
  shown when it was never changed (the editor starts on one), or shows its tab when it is open already. A scene file
  closed and opened again is flown at the speed it was.
- **Closing.** A document with unsaved changes is shown and asked about first: saved, discarded, or kept open. Closing
  the tab shown shows the tab after it, or the one before it when it was the last; closing the last tab leaves a new
  scene. *Quit* (or closing the window) and *Back to the project manager* ask about each document with unsaved changes
  in turn, each shown as it is asked about, Cancel keeping them all.
- **Saving.** Ctrl+S saves the document shown, Ctrl+Shift+S in another file; a scene of another tab that was saved in
  that file is no longer said to be in it, and becomes a new scene.
- **Compile.** Reloading the library of the game describes every document as its file would save it, drops their
  nodes, and builds the scene shown again once the library is loaded, the others when they are shown next, their
  unsaved changes staying unsaved.

A material is a document too (`MaterialDocument`, over `Document` as `SceneDocument` is), opened from the panel of the
materials of the inspector or by *Scene → New material…* and *Scene → Open a material…*, in a tab named after it: the
material editor (`MaterialPanel`, `editor/ui/material.gui`) takes the place of the outline, the viewport and the
inspector, and the *Add*, *View* and *Gizmo* menus go while it is shown. The material edited is the one of the cache of
the assets, shared by every mesh node drawing it, so a change is seen at once in the scenes (see the materials of
`doc/assets.md`); the scenes not shown draw it as it is when they are shown again.

- **Its kinds.** A `.material` file has the history of its own document, a dot on its tab while it has unsaved changes,
  Ctrl+S writing the file and Ctrl+Shift+S writing another one, which the tab edits from then on; its changes discarded
  (closing it, quitting) give it back the values it was saved with. A material local to a scene file belongs to that
  scene: its tab shows the scene in the background, its changes are commands of the history of the scene, saved with it,
  and it closes with the scene. A material embedded in a model file, or the default material, is read only: *Extract to
  a file…* writes a `.material` copy, the mesh nodes of the scene shown drawing it drawing the copy (one change of the
  scene), the tab editing the copy.
- **Preview.** A `Scene3D` of its own (`MaterialPreview`, an overlay of it) draws the material on a sphere, a cube, a
  plane, or the mesh it was opened from, under studio lights, the environment of the scene shown or an HDR map chosen,
  its background seen or a grey; the left or the middle button turns the eye around the shape (Shift slides it), the
  wheel brings it closer, *Frame* looks at the whole shape. *Lit* shows the material lit, the other choices one channel
  alone (the debug views of a camera, see `doc/render-graph.md`). Each tab keeps how its preview shows it.
- **Properties.** Grouped by what they do, each factor with the map multiplying it: the base colour (three fields, no
  colour picker yet, BAL-130), the metalness, the roughness and the specular with their map, the normal strength and
  the normal map, the blend mode with its opacity and its softness, the light going through, its colour and its map, the height map and its depth in metres, the occlusion, the emissive colour and its HDR strength, and the tiling and the offset of the texture
  coordinates. A map is a path, applied when Enter is pressed, chosen by … or removed by ×. The steps of one field are
  undone as one change (`MaterialCommand`). *Graph* names the blueprint giving the surface, and has a row for each of its
  parameters (see `doc/assets.md`).
- **Information.** The shader the material is drawn with and why, its textures (their size, the format of their file,
  the colour space they are read in, the memory they take with their levels of detail, `TextureInfo`), what looks wrong with them (a file missing,
  a normal map stored in sRGB, a grey metallic/roughness map, one file read as colours and as data, maps of different
  sizes), and the mesh nodes of the scenes opened drawing it, a row picked showing its scene and selecting it.

An actor of a scene is a document too (`ActorDocument`), opened from the inspector, by the button of its head or by the
row of one of its lists or structures, in a tab named after it: the actor editor (`ActorPanel`, `editor/ui/actor.gui`)
takes the place of the panels of the scene, as the material editor does. It belongs to its scene: its changes are
commands of the history of the scene, undone and saved with it, and it closes with the scene. The actor is looked for by
its id: the tab of an actor removed says so until the removal is undone, and shows the node played while the scene is
played, its changes tuning it as those of the inspector do.

- **Preview.** A `Scene3D` of its own (`ActorPreview`) shows a copy of the actor and of the nodes under it, built from
  their description as a scene played is, under studio lights, the eye turned as in the preview of a material (both are a
  `StudioPreview`). A change of properties is made on the copy too, another one builds it again. Its first skinned mesh
  plays its clips (`ClipPreview`, as in the inspector): one picked in the dropdown, or named by a property, the clip played
  as it is chosen there or by the *Play* button beside it. The game does not run in the preview.
- **Properties.** The rows of the inspector (`PropertyRows`), the sections of the class of the actor first, then those it
  has of the engine, the elements of the lists and the fields of the structures a row each: *Add* puts an element at the
  end of a list, `↑`, `↓` and `×` move it and remove it. A property referring to a node shows the scene to pick it, the tab
  coming back once it is picked or Escape is pressed.

The animation clips of a file are a document too (`ClipDocument`), for their events: what the game is told of as a clip is
played (see *Clips* in `doc/actors.md`). They are opened by *Edit the events…* in the clip preview of the inspector,
*Events…* in the one of the actor editor, or *Open* on a model in the Files panel. The clip editor (`ClipPanel`,
`editor/ui/clips.gui`) takes the place of the panels of the scene; its changes are in a history of its own, a dot on the
tab while they are unsaved, and Ctrl+S writes them in the `.events` file beside the one of the clips. They are given to the
clips at once: the game played signals them before they are saved.

- **Preview.** The mesh the clips are opened from (`MeshPreview`, a `StudioPreview`), posed at the time of the cursor; *Play*
  plays the clip in a loop, the cursor going along.
- **Timeline** (`Timeline`, see `doc/gui.md`). A row per name of event, a bar for an event that lasts, a mark for one of a
  single time. A click moves the cursor; a double click, or *Add an event*, adds one, *Add a window* one that lasts. An
  event is dragged, or an end of it, the mesh posed at what is dragged, and Delete removes it. The event selected has its
  name, its time and how long it lasts in the fields beside the preview.

A data asset is a document too (`DataDocument`), opened from the Files panel or by the `→` of a property naming it: the
data editor (`DataPanel`, `editor/ui/data.gui`) shows the fields of its class in the rows of the inspector
(`PropertyRows`), the asset being the only node of a schema of its own (`DataNode`), in no scene. Its changes are in a
history of its own, a dot on its tab while they are unsaved, and Ctrl+S writes its file. As the library of the game is
loaded again the document keeps its text and reads it with the new classes, unsaved changes kept and its history starting
again; when its class is gone, the tab says so and the text is kept as it was.

An effect of particles (`particle-effect`, see `doc/assets.md`) is played beside its fields (`EffectPreview`), over a ground its
particles hit, which *Ground* removes: the mouse turns the eye as in the other previews, an effect with an end is played again and
again, and *Restart* plays it from its start. A change is seen at once, in the preview and in the scenes opened playing the file
(`tuneEffects`), the particles there staying unless their number, their image or their mesh changed; closing the tab without saving
gives the scenes the effect of the file again. The effects of a scene are played in the viewport while it is edited.

A blueprint is a document too (`BlueprintDocument`), a `.blueprint` file made by *New blueprint* in the menu of the Files
panel, which lists the kinds registered (`registerBlueprints`, see `BlueprintView` in `doc/gui.md`), and opened from this
panel. The file says its kind, whose library gives the nodes. The blueprint editor (`BlueprintPanel`,
`editor/ui/blueprint.gui`) takes the place of the panels of the scene: the canvas, and beside it what keeps the blueprint
from being used, a problem clicked showing its node.

- **History.** The canvas leaves it to the document (`BlueprintView.setHistory`): each change is a command
  (`BlueprintCommand`) named after what it does (`changeOf`), a dot on the tab while some are unsaved, and Ctrl+S writes
  the file, the value being typed with it. Each tab keeps where its canvas was, and the graph it showed. An undo shows the
  graph it changes.
- **Compile.** The library of the game may declare kinds: as it is loaded again the document keeps its text, reads it with
  the kinds then registered, its history starting again, and tells why when it cannot, the text being kept as it was.

#### The blueprints watched

Showing the tab of a blueprint leaves the game going on. While it is played, the tab shows what the blueprint does
(`BlueprintWatch`, mounted as `watch`), ten times a second: the nodes run in the last 0.4 second of the game in green, those
that wait in blue, the links followed wider, and the last values on the links. *Play*, on the right, names the node of the
game watched, to choose among those having the blueprint, and tells whether it is running, held, or why it stopped.

- **Breakpoints.** F9, or *Breakpoint*, gives one to the nodes selected, or takes theirs away: a red disc in their title. The
  game coming to one is paused before the node is run, whichever node of the game it is for, and the blueprint is shown at
  this node, in orange. **Resume** (F5) and **Step** (F6) go on from it, in this tab too; those held at the same tick are
  shown one after the other. The rest of the tick is played before the game waits.
- They are kept by the tab: they are not in the file, and go away as it is closed.
- The state a behaviour is in stays green, the side naming it, and a transition is lit as it is taken. A breakpoint on a
  transition holds the game before it is taken, one on a state before it is entered.
- The game plays the file saved, which the side recalls while the blueprint has unsaved changes.
- **An animation.** The meshes of the game running the state machine shown are listed, the state of the one chosen lit, with the
  values of the parameters it follows. Its states and its transitions take no breakpoint.

- **The graph of a material** is compiled rather than run: its tab shows it on a sphere, a cube or a plane instead
  (`SurfacePanel`, mounted as `surface`), compiled again at each change, the last one that compiled staying while it has a
  problem. The node selected is shown alone, its first output as light; selecting *Surface*, or nothing, shows the whole. What
  `glslc` refuses is listed with the problems, at its node. Saving draws the materials of the scenes with it. It takes no
  breakpoint.

The script of the flow of the game, a `.flow` file, is opened by the same document as the graph it stands for, its text being
what is edited and saved (see *The script as a graph* in `doc/flow.md`). It has nothing of the library of the game, which can be
loaded again meanwhile.

### The interfaces

A `.gui` file is a document too (`GuiDocument`), made by *New interface* in the menu of the Files panel, opened from this
panel or by the `→` of the *Interface* of a layer or a screen (see *The interface over the scene* in `doc/actors.md`): its
editor (`GuiPanel`, `editor/ui/gui.gui`) takes the place of the panels of the scene, the preview between the tree of its
widgets and the fields of the one selected (`GuiStructure`).

- **The text is the model.** A change replaces a part of the text, which is read again (`GuiSource`): the comments and the
  formatting are kept, a comment glued over a widget moving and going away with it. The changes are in a history of their
  own, a dot on the tab while they are unsaved, and Ctrl+S writes the file. The preview shows the text edited, saved or not.
- **Tree.** The components of the file, then its widgets. *Add* puts a widget of the type chosen, one of Balder or a
  component the file can use, in the widget selected, or after it when it takes no more; what it cannot be without is given a
  value. The rows are dragged to another place, *Remove* or Delete removes one. A click in the preview selects the innermost
  widget of the file there, outlined.
- **Mouse.** The widget under the cursor is outlined in the preview, and the one selected has handles (`GuiPlacing`, over
  `GuiStage`). A child of a floating layout is dragged to another place and resized by any of its sides and corners; a child
  of a linear layout is dragged to another place among the others, a line showing which, and resized on the right and at the
  bottom, as the children of the other layouts are. A drag starting in the widget selected moves it whatever it holds there,
  a click selecting the innermost one. The widget is drawn where it goes, the status bar telling its place, and Escape gives
  the drag up; dropping it makes a single change.
- **Alignment.** With Shift held, the child of a floating layout dragged aligns its sides and its centre with those of the
  other children and of the layout, once they are 8 pixels away or less; a handle aligns the side it drags. A line goes
  through the widgets aligned. Shift can be pressed or released in the middle of a drag. The alignment is not kept: a widget
  put in the middle is written at a distance of a side, and is not centred on a screen of another ratio.
- **Place.** The sizes are written in the pixels of the screen the file is made for, whatever the size of the preview, a
  percentage staying one, in the rule of the widget alone (see *New rules*), made when it has none or when another one would
  override it. *Held by* chooses the sides of the floating layout a child keeps its distance from, left, right or both, top,
  bottom or both, without moving it: held by both sides it is stretched with the layout.
- **Fields.** The id, the classes, the attributes and what the parent asks of its children, checked as they are typed; an empty
  field removes the attribute. *Events* chooses the slot of a signal among those of the interfaces of a game: `screen::back`,
  `screen::open` with each screen of the scene edited, `screen::change-scene` with each scene of the project...
- **Components.** The fields of an instance are its parameters, of the kind of the attributes they are given to. The widgets
  of a component of another file are not in the tree: *Open* shows its file.
- **Styles.** Under the fields, the rules of the sheets that style the widget selected (`GuiStyles`, `GuiCascade`), the one
  overriding the others first, for the widget as it is or for one of its states or parts. The rule chosen is edited in its
  sheet, never in the `.gui` file: the panel tells the sheet, the line, how many other widgets of the file it styles and which
  other files use the sheet. A value is typed as the sheet writes it, a constant (`$accent`) by its name, and is refused when
  the sheet cannot be read with it; a colour is chosen in a dialog too. An empty field removes the property.
- **New rules.** Those with a `+` are made as a property is set: for the widgets of a type or of a class, or for *This widget
  only*, by its id when it has one of its own that would hide no rule of a state, by a class given to it otherwise
  (`push-button-1`), written in the file for all to see. They go at the end of the last sheet the file names that no other
  file uses, one named after the file being made, and named by it, when there is none.
- **Sheets shared.** The files opened share the changes of a sheet that are not saved (`GuiSheets`): each of their tabs has the
  dot, and saving one writes the sheet. Undoing a change in a tab keeps those made to the sheet in another one, and does
  nothing when they are on the same part of it.
- **As in the game.** The file is drawn as a layer draws it (`GuiView`, over `LayerView` as `SceneHud` is): its sheets do not
  reach the editor, nor those of the editor the file. Its buttons do nothing.
- **Size.** The image is as large as it fits in the tab. It starts at the size the file is made for, the one of the layer
  showing it in the scene (the layer selected first), 1920 by 1080 without one; the bar has other screens, wide, narrow or
  upright, and *W* and *H* give any size. The conditions of the sheets read this size.
- **Reload.** The file, those it imports and their sheets are read again as a file of the project changes, but for a file with
  changes not saved, which keeps them. One that cannot be read keeps the preview on its last version, the file, the line and
  the reason written over it.

*Show over the viewport*, in the inspector of a layer or of a screen, draws it over the scene edited, read again the same
way. It is neither saved nor undone, the clicks go to the scene under it, and it gives way to the game while the scene is
played, back once it is stopped.

## Using it

- **Grid**: a grid in metres lies on the ground (y = 0), a unit of the world being a metre: a line every step, every
  tenth line stronger, the X axis red and the Z axis blue. The step follows the height of the eye, a power of ten
  (10 cm, 1 m, 10 m...), told on the right of the status bar (`Grid: 1 m`); the grid is centred under the eye, fades
  away from it, and is hidden by the nodes standing over it (`GroundGrid`, drawn in the debug lines of the scene).
  *View → Hide the grid* hides it. Where nothing is drawn, a scene without an environment shows a grey.
- **Viewport**: a click selects the node under the cursor (Ctrl toggles it), the middle button turns the camera around
  the point it looks at, Shift and the middle button slide it, the wheel brings it closer. Once clicked, the viewport
  takes the keys Q, W, E and R (select, translate, rotate, scale, the key of the mode in use switching between the world
  and the local axes), Delete, Ctrl+D (duplicate) and F (look at the selection, or at the whole scene).
- **Viewport toolbar**: a bar over the viewport (`ViewportBars`, `editor/ui/viewport.gui`) holds, from the left:
  - the tools of the gizmo, Select (Q: no handles, a click selecting only), Move (W), Rotate (E) and Scale (R), one
    checked at a time, and the space it moves along (World or Local); the keys and the Gizmo menu check the tool they
    choose;
  - the snapping, a toggle and a step per kind of change: the moves (metres), the rotations (degrees) and the scales
    (the factor), each step typed or rolled by the wheel (from 0.05, by 0.05, up to 100 m, 180° and 10), 0.5 m, 15° and
    0.1 by default. A kind switched on snaps without a key, Ctrl moving, turning or scaling freely; a kind switched off
    snaps only while Ctrl is held. A face of a volume moves by the step of the moves;
  - on the right, the display: Lit (the materials lit), Unlit (their base colour) and Wireframe (the edges of the
    triangles seen, over a flat grey, see the debug views of `doc/render-graph.md`), through the camera of the editor
    and through a camera of the scene looked through, the status bar telling the one chosen;
  - *Overlays*, a menu of boxes showing or hiding the grid, the icons, the colliders of the bodies and the convex hulls,
    the same state as *View → Hide the grid* and *Hide the icons* and the box of the hulls panel, each following the
    others. The menu stays open while its boxes are checked. The colliders are drawn with the icons only: hiding the
    icons hides them too, and hiding the colliders leaves the icons;
  - *Zones*, for a scene of a world only, chooses the other scenes shown around it (see *Worlds* below);
  - *Maximize* (Shift+Space) maximizes the viewport, the docks and their rails out of the way, what they show kept, and
    restores them as they were; its icon and its name tell what it does next. Ctrl+F (the filter of the inspector)
    restores the docks to show the inspector, and so does a material shown.
- **Paint** (B, or the brush of the toolbar): present while the node selected is painted (a `PaintedNode3D`, see
  `doc/actors.md`). A disc follows the surface under the cursor; the left button paints it, Ctrl held
  removes what is painted, as the eraser of the bar does. The bar holds the radius of the brush (Shift and the wheel) and its
  strength, the part of what it paints with laid under it. A stroke, from the press to the release, is one change undone as any other.
  Another tool (Q, W, E, R) puts the brush away. A data asset saved in its tab is read again by the nodes using it.
- **Path bar**: a bar under the toolbar tells the path of the node selected last: the name of the scene, the parents
  of the node, then the node, its icon before its name, separated by chevrons. A click on a parent selects it, a click
  on the scene clears the selection. On the right, the position of the node in the world (`x 1.00 · y 0.00 · z
  -2.50`, metres with two decimals), following its moves; a rename or a move in the outline writes the path again.
- **Camera of the view**: over the top left corner of the viewport, ⋮ and a chip telling the projection of the view
  and its angle or its size (*Perspective · 60°*, *Orthographic · 12.4 m*) open the camera menu (`ViewportBars`):
  - *View through* lists the editor camera and the cameras of the scene, the one chosen drawing the view, as *View →
    Look through the camera selected* does;
  - the projection, Perspective or Orthographic, then the field of view (degrees) and the size (the height of the view,
    metres), the one the other projection reads greyed in place; near and far, a far plane before the near one told in
    the status bar and written back. The editor camera switches between its two cameras (`__editor_camera__`,
    `__editor_ortho__`), the orthographic one seeing at the point looked at what the perspective one sees there, so a
    switch keeps the scale. A camera of the scene looked through is changed by commands, as the inspector changes it,
    each drag of a field undone in one step; a change of its projection replaces it (`ProjectionCommand`), the view
    looking through the replacement;
  - *Align the view*: Top, Front, Right, Bottom, Back and Left (see *Axis views*);
  - *Frame the selection* (F), *Align the selection with the view* (Ctrl+Alt+M: the nodes selected turned as the view
    looks, their +Z toward the eye, a camera also moved to the eye so that it sees what the viewport sees, one change
    undone as any other) and *Reset the camera* (the editor camera as it is at first, perspective, 60°, looked through
    again).
- **Axis views**: 7, 1 and 3 of the numpad look from the top (+Y), the front (+Z) and the right (+X) of the point the
  camera looks at, Ctrl from the other side, through the orthographic editor camera; the image mirroring X, the right
  view shows the side on the left of the front view. Orbiting (the middle button, a drag on the orientation gizmo, a
  flight) leaves the axis view, the view taking back the projection it had; panning and zooming keep it. The
  orthographic camera stands half its far plane back from the point it looks at, so that nothing between the eye and
  the screen is cut; its near plane is then far behind the eye, and the view reaches half the far plane past the point.
  Looking through a camera of the scene, an axis view turns that camera, recorded as any move of it, its
  projection kept.
- **Orientation gizmo**: in the top right corner, the axes of the world as the camera sees them (`ViewGizmo`), X red,
  Y green, Z blue, the disc ringed under the cursor. A click on an end looks along its axis from that side, the hollow
  end from the other side; a drag on the disc orbits the camera. The axis view the view looks along is named under it
  (*Top · 7*).
- **Flight**: holding the right button flies the camera, the mouse captured turning it where it stands, W, A, S and D
  moving it forward, to the left, back and to the right, E and Q up and down, Shift four times faster, the wheel
  changing its speed. The keys are read by their place on the keyboard (Z, Q, S and D on an AZERTY one), and taken by
  the viewport alone while it flies. The speed is a share of the distance to the point the camera looks at, the one F
  frames, so that a room and a terrain are crossed alike, and each scene opened keeps its own while the editor runs
  (`CameraFlight`, `balder::scene::node::node3D::camera::flight`); the motion eases in and out. Releasing the button
  turns the camera again around the point in front of it, and F frames the selection from where the flight left it.
- **Icons**: the nodes without geometry, the lights (a sun, a bulb or a lamp, by their type), the cameras, the empties,
  the markers (by their purpose), the paths, their points (smaller) and the volumes, are drawn as icons over the
  viewport, a click on an icon selecting its node before the meshes behind it; a selected icon is orange, and the gizmo
  moves its node as any other. A selected light shows its shape (arrows along a direction light, the sphere of the
  range of a point light, the cones of a spot light), a selected camera its frustum. The wireframe of a volume and the
  curve of a path are drawn at all times, in blue, in orange once selected. The colliders of the bodies are drawn at
  all times too (`debug_view::drawCollider`), in the colours of the debug view of the physics: grey a static body, blue
  a kinematic one or a character, orange a dynamic one, yellow a trigger, fainter until the body is selected; a body
  without a mesh under it, and a character, have an icon of their own. *View → Hide the icons* hides them all, the
  wireframes, the curves and the colliders with them, and shows them again; *Overlays → Colliders* hides the colliders
  alone.
- **Cameras**: a scene holds any number of cameras (`PerspectiveCamera`, `OrthoCamera`), one of them active, the one
  the game draws the scene through (`Scene::getActiveCamera`, `setActiveCamera`): the first camera entering the scene,
  and when the active one leaves, the first of the others. The editor draws the viewport through its own camera
  (`Scene::setViewCamera`), never saved, the active camera of the scene only ringed in green among the icons. A camera
  looks along the -Z of its node, its top along Y, and follows its parents: a camera under a rig moves with it.
  *View → Look through the camera selected* draws the viewport through a camera of the scene instead: the middle
  button, the wheel, the flight and F then move that camera, each move recorded as a change of its transform, undone as
  any other, until *View → Look through the editor camera*, or until the camera leaves the scene (removed, or replaced
  by a camera of the other projection), the editor camera taking back the eye it had. The camera menu of the viewport
  chooses the camera looked through too, and edits it (see *Camera of the view*).
- **Nodes without a mesh**: an *empty* (`Empty3D`) only places the nodes under it. A *marker* (`Marker3D`) is an empty
  with a purpose (a spawn point, a waypoint, a socket, or none given) and tags, the game looking it up by its name
  (`Marker3D::find`), its tags (`tagged`) or its purpose (`ofPurpose`) under a node. A *path* (`Path3D`) is a curve,
  Catmull-Rom or Bézier, open or closed, through its points, the `PathPoint3D` under it in their order, sampled by the
  distance along it (`curve`, `pointAt`, `directionAt`, `Curve` of `balder::math::curve`): its points are nodes, moved by
  the gizmo, removed, copied and reordered in the outline as any other; *Add → Point of the path* inserts one after the
  point selected (halfway to the next one) or at the end of the path selected; a point of a Bézier path leaves along its
  X axis, as far as its scale along X, so the gizmo turns and stretches its handles. A *volume* (`Volume3D`) is a box, a
  sphere or a capsule standing along Y, a part of the compound of the body over it, or turned into a trigger (see the
  physics bodies below):
  selected alone, a white square on each face drags the face along its normal, the opposite face staying where it is (a
  sphere and the sides of a capsule growing about their centre). A *sensor* (`Sensor3D`) is a volume telling the bodies it
  meets (see *Animated characters*), no part of a compound and not turned into a body.
- **Spawners**: a *spawner* (`Spawner3D`) creates instances of prefabs under it while the scene is played, at the spawn points
  under it (see *The spawners* in `doc/actors.md`).
- **Worlds**: a *world* (`World3D`) loads and releases its *zones* (`Zone3D`), scenes of the project, around a node while the
  scene is played (see *Worlds and zones* in `doc/actors.md`). *Add ▸ World ▸ Zone* puts a zone under the world selected, or the one
  of the zone selected; it is sized as a volume, and the nodes put under it are its stand-in.
  A zone is edited in its tab **among the others**: they are shown around it at their place, greyed, so that the two sides of
  a door are aligned by eye (`ScenesAround`, `ZonesMenu`). *Zones*, in the bar of the viewport, shows its neighbours (the
  default: those it names, those naming it, and the scene of the world, with its lights), every zone, those checked one by one,
  or nothing. They are read in the background, as their tab holds them when it is open; they are neither in the outline nor
  saved, and a click selects nothing in them. A double click on one goes to edit it, the eye of the viewport staying where it
  is: each zone has its file, its tab and its history. *Edit its neighbours in the world*, in the same menu, opens the world and
  selects the zone in it, its `neighbours` being in the inspector; from the world, *Edit the zone selected* goes back. The
  world edited shows no zone around it until *Every zone* or boxes are chosen, the stand-ins then being drawn over the zones.
- **Physics bodies**: a *body* (`PhysicsBody3D`) is the parent of what it moves, the meshes under it drawing it: its
  collider is a box, a sphere, a capsule, a cylinder or a plane of its sizes, the hulls or the triangles of the model
  under it, or the compound of the volumes under it, each placed where it is (`PhysicsBody3D::reshape`, the shape
  described by a `BodyShape`). *Add → Physics → Physics body around the selection* puts each node selected under a new
  body at its place, as one change: the body stands at the centre of a shape fitted to the node (the box of a cube or of
  a model, the sphere of a sphere, the plane of a plane, a unit box for the other nodes), the node keeping its place in
  the world under it; a volume is turned into a static trigger of its shape, of its name and of its transform, the nodes
  under it going under the body (`WrapCommand`). A *character* (`CharacterBody3D`) is a kinematic capsule. Selected
  alone, a body of a box, a sphere, a capsule or a cylinder has the white squares of a volume on the faces of its
  collider. The editor never steps the physics (`Scene::simulates`, false in an `EditableScene`): the bodies are in the
  world of the scene, hit by the picking and the queries, but a dynamic body stays where it is placed; the simulation is
  the play mode (BAL-134). After each change, a body of a compound takes the volumes under it again.
- **Outline**: the nodes of the scene in their order, each after the icon of its kind (`editor/ui/icons`, coloured by
  family: the meshes blue, the lights yellow, the markers green, the paths cyan, the volumes and the sensors purple, the bodies and the
  characters orange),
  a click selecting a node, Ctrl and Shift selecting several, Enter or a double click looking at it. It follows the selection of the viewport. The rows selected are dragged: onto
  a row, their nodes go under its node, after its children; between two rows, to that place, under the parent of the
  line, which tells the level; below the rows, to the end of the first level. Each node keeps its place in the world,
  its transform computed again in the space of its new parent, or keeps its transform with Alt held at the drop. A node
  goes neither under itself nor under a node under it (the meshes drawing the parts of a mesh node are its own, and
  hidden: a node dropped on a mesh node goes under it as under any other), and a
  node named as a child of its new parent takes a free name (`cube_2`).
- **Files**: under the outline, the files of the `res/` of the project in a tree (`FilesPanel`, a `FileTreeModel`), the
  folders first then the files, each by name and after the icon of its kind (`editor/ui/icons/files`: the models blue,
  the materials purple, the textures yellow, the data assets green, the scenes and the other files grey), the scene shown in the colour of
  the focus. A watcher of the directories of `res/` reads them again as files are written, created, renamed or removed,
  by the editor or another program, the folders expanded and the files selected staying so. The kinds menu of its head
  shows the files a scene uses (*Placeable*: the models, the scenes, the materials, the textures and the data assets) or *Every file*;
  the filter keeps the names holding its text, whatever the case of their letters, the folders holding them expanded.
  The footer tells the path and the size of the file selected last (`res:/models/table.glb · 412 KB`), or the entries
  of a folder.
  - *Adding*: Enter, a double click, or *Add to the scene* adds the files selected to the scene shown (a data asset
    opens in a tab instead); a file dragged
    onto the viewport goes under the cursor, onto a row of the outline under the node of the row (the row marked while
    the file is over it), each a change undone as any other; the icon of the file follows the cursor while it is
    dragged, the cursor a hand. A model is a mesh node of its mesh, on the surface seen
    there (the ground, or the depth of the point looked at, where nothing is seen); a scene file is its nodes, copied
    under an empty named after it, with new ids and the materials local to it (a scene has no instances of another
    yet, and is not added into itself); a material goes on the part of the mesh under the cursor, on every part of a
    mesh node of the outline, or of the mesh nodes selected; a texture is the base colour map of a material local to
    the scene made from the material of each of those parts, as Godot does.
  - *Menu*: a right click opens the menu of the files selected: *Add to the scene*, *Open in a tab* (a scene, a
    material, a data asset, or a model for its clips), *Rename* (F2, in place, the name selected without its extension, Escape cancelling; the tabs of the
    files renamed follow them, the status bar telling the files still naming their old path), *Duplicate* (Ctrl+D,
    beside it, `crate_2.obj`), *Delete* (Delete: once confirmed, moved to the trash of the desktop, as Godot does, the
    question telling the scene files, the material files and the data assets naming them), *New folder* (in the folder
    right clicked, named in place), *New data asset* (of a class of the game, there too), *Copy the path* (`res:/…`), *Open in VS Code* and *Show in the file manager* (selected in its folder). The button
    beside the filter creates a folder too. The convex hulls of a model are shown by its mesh node (see below), not by
    its file.
- **Inspector**: a head telling the node selected last, its icon beside its name, edited in place (applied when
  Enter is pressed), over its kind (*Nothing selected* when no node is), then a section for each group of the
  properties its class declares (see the property schemas below), refreshed as the gizmo moves it: *Transform* for
  every node (its position, its rotation in degrees, its scale), then *Mesh* (the mesh drawn, whether the levels of detail of a model file are built, whether
  it casts shadows), *Light* (its type, its colour, its intensity,
  its direction, its range for a point or a spot light, the angles of its cone for a spot light, its shadows),
  *Marker* (its purpose, its tags separated by spaces, applied when Enter is pressed), *Path* (its curve, whether it is
  closed), *Volume* (its shape and the sizes it uses: the sides of a box, the radius of a sphere, the radius and the
  height of a capsule, its caps included), *Physics body* (its shape and the sizes it uses, the model of a hull or a
  mesh told, its motion, whether it is a trigger; the radius and the height of a character), *Physics material* (its
  friction and its restitution), *Dynamics* (the mass, the damping, the rolling and spinning frictions, the sleep and
  the bullet of a dynamic body), *Character* (how a character moves, its slope limit in degrees), *Collision layers*
  (the layers it is in and the layers it touches, 32 boxes each, folded at first) and *Camera* (its projection, its
  field of view in degrees or the height of its view, its planes, and whether it is the active camera of the scene, a
  box checked to make it active; the scene keeps one active camera while it has one, unchecking it does nothing). A
  row is shown when every node selected has its property and the property applies to the node selected last, so that
  several nodes of different classes show the properties they share; a field changed gives its value to every node
  selected, a component of a vector or a layer changing that component or that layer of each, its others kept. The
  properties a node takes at its creation only are told, not changed, but the projection of a camera (replacing it),
  and the shape of a body and the capsule of a character (their colliders built). One direction light casts shadows
  at a time. Each section is a `Collapsible` the user folds by its header.
  - *Rows*: a row holds the label of its property on the left, in a column of the same width in every row and cut
    before an ellipsis when longer, and its field filling the rest: a spin box, the three spin boxes of a vector
    lettered X, Y and Z (R, G and B for a colour) by their prefix, a box, a dropdown, a text, or the 32 boxes of the
    layers under their label.
  - *References*: a property naming a file of the project (the mesh of a mesh node, an exported field of an actor with
    `asset-> true`) or a node of the scene (an exported `Uuid`) is a field telling its name, `none` without one, a node no
    longer in the scene told missing. A click on the field of a file asks for one in a dialog, a file dragged from the
    Files panel being dropped on it too; a click on the field of a node waits for the next node clicked, in the viewport
    or in the outline (`NodePicking`), the selection staying as it is, and Escape, or the field clicked again, cancels
    it. `→` goes to it, the file shown in the Files panel or the node selected, and `×` clears it. Each is a change
    undone as the others.
  - *Actors*: the inspector keeps for an actor what every node has, its name and its transform, and *Edit the actor…*
    opens its tab, which has the properties of its class and the preview of its clips (see `ActorDocument`). All the
    properties are shown for several actors selected, which the tab does not edit together, and while the scene is played,
    to tune them with the game in view; a list or a structure is then one row telling what it holds, the number of
    elements of a list and the first field of each (`3: slice, stab, chop`), clicked to open the tab.
  - *Filter*: the loupe of the head, or Ctrl+F, opens a filter under the head while a node is selected, its text
    focused; each key typed keeps the rows whose label, or the name of whose section, holds the text, whatever the case
    of its letters, a section named by it keeping all of its rows, and the panels below (*Materials*, *Convex hulls*)
    whose title holds it. The first letter typed expands every section, their folds restored once the
    text is cleared; the loupe, or Ctrl+F, closes the filter again, the text cleared.
  - *Footer*: with several nodes selected, a note at the bottom tells how many, and that a change applies to all of
    them: `3 nodes selected: a change applies to all of them`, followed by `, 2 properties they don't all share are
    hidden` when the node selected last has properties another node selected does not (the rows the filter keeps
    only). It is absent with one node selected, or none.

  The head, the filter and the footer stay in place, the sections and the panels scrolling between them instead of
  growing the editor.
- **Materials**: a mesh node has a panel of the materials of its parts (`MaterialSlotsPanel`), a reference per part
  naming the material it is drawn with, its tooltip telling where it comes from (a file, local to the scene, embedded in
  the model, built in): a click chooses a material file, `→` opens the material in a tab of its own, its preview drawing
  the mesh, and `×`, present for a part given a material, gives it its own again. The part a material was opened from is
  named in the material editor, while it draws it, and is given a copy of it there, opened in turn: local to the scene
  (*Make unique*) or in a `.material` file (*Duplicate to a file…*). Each is a change of the materials of the node.
- **Convex hulls**: a mesh node of a model file has a panel of the convex decomposition saved next to its file (`teapot.obj` giving
  `teapot.hulls`, see the convex decomposition of `doc/physics.md`), the shape of a body of the hulls of the model: the
  hulls and their vertices, the settings they were made with, drawn over the model, each in its colour, in the `hulls`
  layer of the debug lines of the scene (*Show the hulls* hides them). The editor does not decompose the models: the
  export of a project decomposes the models of the dynamic bodies (see *Export*), the `decompose` tool any model; a model without hulls saved gives a body the hull
  of each of its parts (`MeshAsset.hulls`) (`HullsPanel`).
- **Signals**: the *Signals* tool of the right rail shows the connections of the signals of the node selected (an actor, a body, a sensor) to the
  slots of the actors of the scene (`ConnectionsPanel`, `Node3D.connections`), which the game makes as it builds the scene (`connectActors`), the editor
  only keeping them: a table of the connections (the signal, the actor receiving it, by its path, and its slot, an actor
  no longer in the scene told missing), *Remove the connection*, shown once one is picked in the table, removing it, and *Connect*
  making the one chosen below it: a signal of the actor (its payload told), an actor of the scene having a slot taking
  that payload (the actor itself among them), and one of those slots. A connection made twice is refused.
- **Menus**: *Scene* opens a new scene (Ctrl+N) or a scene file (Ctrl+O), each in a tab of its own, closes the tab
  shown (Ctrl+W), opens a new material or a material file in a tab of its own, saves the document shown (Ctrl+S) or saves it in another file (Ctrl+Shift+S), and goes back to the project manager,
  *Add* adds a cube, a sphere, a plane (mesh nodes of the built-in meshes, drawn with the default material), a model read from a file (a mesh node of its mesh), an empty, a marker (a spawn point, a waypoint, a socket), a path of three points, a volume, a sensor (under the socket selected), a body (a static unit
  box), a character or a light where the centre of the viewport meets a surface (or at the point the camera looks at),
  a camera where the eye of the viewport stands, looking where it looks, a point to the path selected, or a body around
  each node selected, its kinds grouped in submenus opening as they are hovered (*Mesh*, *Light*, *Marker*, *Path*,
  *Volume*, *Physics*, *Camera*), and Ctrl+E opening it under the cursor,
  then a submenu per category of the actor classes of the game (`#[actor (category-> "Gameplay")]`, *Actors* by
  default), listing its classes by their labels, each adding an actor of its properties' defaults where a cube goes
  (none in Balder's own editor),
  *Edit* undoes and redoes the changes, its items naming them (`Undo: Deleted cube`), then duplicates, deletes and
  frames the selection, and *View* hides or shows the icons and the grid, and looks through the camera selected; an
  item writes its shortcut on its right (`shortcut:` of a `PushButton`).
- **Undo**: Ctrl+Z undoes the last change of the document shown, Ctrl+Shift+Z or Ctrl+Y redoes it, wherever the focus
  is, each document having its own history (a local material sharing the history of its scene). Every change of the scene is undone, the nodes selected before it being
  selected again; the steps of one field of the inspector (its arrows clicked, its keys held, its wheel turned) are
  undone as one change. A scene opened starts a history of its own.

- **Saving**: a change marks the scene as unsaved, by a dot on its tab, a `*` in the title of the window and on the
  right of the status bar, which tells the file of the scene, until it is saved; undoing the changes made since the last
  save marks it saved again. A new scene starts blank, and has no file yet: its first save asks for one, in the
  `res/scenes` of the project, given the extension `.scene` when it has none. Closing a scene, Back to the project
  manager and Quit (from the menu or by closing the window) ask whether to save the changes first, to discard them, or
  to do nothing (see the documents above). The file dialogs create a folder (*New folder*) in the folder they show.

The nodes named `__…__` belong to the editor (its camera, the gizmo, the icons): they are neither shown, nor removed with the
scene, nor saved.

## Prefabs

*Edit → Save as a prefab…* writes the node selected and the nodes under it in a scene file of their own and puts an
instance of it in their place, in one change undone as one (the file stays). The nodes keep their ids, so what refers to
them still does. What the node refers to outside of it stays with the instance; a node under it referring outside is
refused, the status bar naming it. A prefab dropped from the Files panel is an instance too, while a scene of several nodes
is still copied under an empty.

An instance has the icon of the prefabs in the outline, folded, the nodes under it muted. They are changed in the prefab
only: every command refuses them (`EditCommand::refusal`), as it refuses a node put under an instance. A click in the
viewport selects the outermost instance. The inspector of an actor instance shows its transform and the properties its class
marks `instance` (see `doc/actors.md`), the one of another node all of them; a value that is not the one of the prefab has a
bold label and a button reverting it.

*Edit the prefab…* in the inspector, or *Edit → Open the prefab*, opens the file in a tab like a scene. Saving it updates
the instances of the other tabs (`InstanceUpdate`): their scenes are read again with the new prefab, keeping the values
their instances have of their own and whether they are unsaved, but not their history. *Edit → Unpack the prefab* makes the
nodes of an instance nodes of the scene, the instances under it staying instances.

A value given by hand to a node under an instance while the scene is played cannot be kept: it is one of the prefab.

## Commands

Every change of the scene is a command (`EditCommand`) run by `SceneEditor::execute`, which applies it, keeps it in
the history of the document shown (`EditHistory`) and emits `edited`; the outline, the inspector and the status bar
follow the changes from there. A drag of the gizmo moves the nodes while it lasts and is recorded as a `TransformCommand` once released.

Each command reverts the change it made (`revert`), on the scene as it left it, and makes it again when applied anew,
on the scene as it found it. `SceneEditor::undo` reverts the last command applied and `redo` applies again the last one
undone, both emitting `edited` with it as `execute` does, so nothing else follows them in a way of its own. A command
executed after commands undone drops them; an open starts the history again (`startsHistory`), and is not undone.

- **Nodes are kept, not rebuilt.** A removal keeps the nodes it detached and their parents, an addition, a copy and an
  open the nodes they built: undone or redone, they detach the nodes (`dispose`) or attach them again
  (`Node::attach`, the nodes under them entering the scene after them) at the place they had among their siblings. The
  other commands of the history keep naming the same nodes. A move keeps the nodes in the scene (`Node::moveUnder`),
  and undone moves them back, the last one first, each to its parent, its place, its name and its transform. The meshes of an `EditableScene` keep
  their vertices once uploaded (`Scene.keepsVertices`), to enter it again.
- **The selection** a command found is selected again when it is reverted.
- **Merging.** A command executed right after another one may merge into it (`merge`), the two being undone as one: the
  inspector names the field a change was typed in, and the changes of the same nodes in the same field merge
  (`PropertyEdit::extendedTo`). An undo, a redo or a save ends the merging.
- **While the scene is played**, `execute` takes the commands changing properties alone (`isLive`: `PropertyCommand` and
  `BodyCommand`), makes them on the nodes played without keeping them in the history, and gives their values to the
  `Tuning` of the document (`tune`); `SceneEditor::keepTuned` makes a `TuningCommand` of them.
- **Unsaved changes.** The editor keeps the position of its history at the last save (`markSaved`): the scene has
  unsaved changes while the history is elsewhere, and for good once the commands undone past that save are dropped.

| Command | Change | Reverted by |
|---|---|---|
| `PropertyCommand` | a property of nodes (see the property schemas below), typed in the inspector, every node checked first, a value one of them refuses changing none (a light along a null direction, a far plane before the near one) | the values before, merging the steps of one field |
| `TransformCommand` | the transforms of nodes dragged with the gizmo, or moved by the eye looking through a camera | the transforms before |
| `VolumeCommand` | the shapes of volumes dragged by a face with the gizmo, the centre following a face moved on its own; the faces of the collider of a body dragged | the shapes and the transforms before |
| `BodyCommand` | the shapes of bodies and the capsules of characters, typed in the inspector, the colliders built once (a model read, the volumes of a compound gathered) | the shapes and the colliders before, merging the steps of one field |
| `ProjectionCommand` | a camera replaced by a camera of the other projection, of its id, its name, its place, its transform, its planes and the nodes under it, seeing at the point it looks at what it saw there, active when it was, selected | the camera put back in place of its replacement |
| `ActiveCameraCommand` | the active camera of the scene, checked in the inspector | the camera active before made active again |
| `RenameCommand` | the name of a node, refused when a sibling has it | the name before |
| `AddCommand` | a node built from its description, at a place among the children of its parent (a point inserted in a path), selected | detaching the node |
| `RemoveCommand` | nodes and the nodes under them | attaching them again under their parents, at their places |
| `ReparentCommand` | nodes and the nodes under them moved under another parent or among their siblings, dropped in the outline | moving them back to their parents, places, names and transforms |
| `WrapCommand` | nodes put under new bodies at their places, of shapes fitted to them, a volume turned into a trigger, the bodies selected | the nodes moved back to their parents, places and transforms, the bodies detached |
| `DuplicateCommand` | copies of nodes beside them, sharing the geometry of their meshes, selected | detaching the copies |
| `ReplaceCommand` | a node replaced by another built from a description, at its place: saved as a prefab, or unpacked | the node put back |
| `TuningCommand` | the values changed by hand while the scene was played, those checked, given to the nodes edited, the shapes of the bodies first | the values and the shapes before |
| `ConnectionsCommand` | the connections of the signals of a node, one made or removed in the panel of the signals | the connections before |
| `OpenCommand` | the nodes of the scene replaced by those of a scene file | attaching the nodes replaced again |

## Property schemas

Each node class declares its properties once, beside the class, in a `NodeSchema` (`balder::scene::property`), as
the widgets declare their attributes in a `WidgetSchema`: `Light::schema()`, `Camera::schema()`... A property has the
name of its entry in the scene files, a kind (a number, a vector, a colour, a boolean, a choice, a text, texts, an
asset, a node, a count, the bits of the layers, a list, a structure), a default, a getter and a setter (none for a property a node takes at
its creation only: the file of a model, the projection of a camera, the shape of a body), a check telling why a node
refuses a value, the label and the group of its row in the inspector, the range of its fields, and the condition under
which it applies (the cone of a spot light, the sizes the shape of a volume uses). Every schema starts with the
transform; `Property!{N, T}` declares a property of a class `N` holding a `T`, `ChoiceProperty!{N, E}` one holding a
member of an enum, each named and labelled:

```
copy Property!{&Light, f32}("inner-angle", 20.0f, |dmut l| => l.innerAngle,
                            set-> (|dmut l, a| => { l.innerAngle = a; })?,
                            label-> "Inner angle (degrees)", group-> "Light",
                            when-> (Condition(property-> "light", choices-> copy ["spot"]))?,
                            range-> NumberRange(min-> 0.0f, max-> 90.0f, step-> 0.5f, decimals-> 1u32))
```

From the schemas, the scene files read and write the entries of a node (`NodeDescription` holds a value of each
property of its kind, the default until it is given another one, `d.value("intensity")`, `d:.set("intensity",
PropertyValue::number(2.0f))`), the inspector builds its rows, and `PropertyCommand` changes any property through a
`PropertyEdit` (`balder::scene::edit`, the value before and after). A new node class declares its schema, and the
scene files and the inspector take it with no other change but its kind (`description/kind.yr`). `schemaOf` makes the
schema of a kind once and gives the same one to every node: ask it, not `Light::schema()`, for each node. Two classes
declaring a property of the same group and name share it (the radius of a body and of a character), the inspector
showing it for nodes of both.

The value of a list or of a structure holds others (`PropertyValue.items`), each described by a part of the property
(`NodeProperty::parts`: the element of a list, the fields of a structure), and named by its address, `[2, 0]` being the
first field of the third element (`PropertyValue::at`, `replacing`). The tab of an actor adds the address to the key of the
row (`Attack/combo|2|0`) and gives the whole value to one `PropertyCommand`, an edit of an element being undone as any
other. Its rows are built again when the library of the game loads, with the properties of its actor classes.

## The files in VS Code

*VS Code*, after the tabs, opens the file behind the tab shown (`CodeMenu`): the scene, the blueprint, the material, the data
asset, the interface or the events of the clips; for the tab of an actor, the source of its class, at the line of its
`#[actor]`, looked for in `src/` of the project then of its plugins. *Open the class in VS Code*, in the tab of an actor and in
the inspector of one, does the same for a class. The file is a tab of the VS Code window which has the folder of the project
opened; a window is opened on that folder when there is none. What is opened is the file: changes not saved yet are not in it,
which the status bar tells. It needs the command `code`.

## Scene files

A scene file (`.scene`) is read by `SceneDescription` (`balder::scene::description`), which also writes it:
`SceneDescription::fromFile (path).build (root)` creates its nodes under a node, the root of a `Scene`, and
`SceneDescription (root).save (path)` writes the nodes under it, the nodes named `__…__` left out. The file opens with
the version of its format (`scene 2;`, a file of another version refused), declares the assets its nodes use (see
`doc/assets.md`), holds a block per material local to the file, then a flat block per node:

```
// a table and its light
scene 2;

asset cube mesh "engine:/meshes/cube";
asset table mesh "res:/models/table.glb";

material #5d1e0c2a-7b3f-4a9e-8c21-0f6e5d4c3b2a "red paint" {
    base-color: 0.8 0.3 0.2;
    roughness: 0.5;
}

node #87b7e0df-348c-4ee2-b5e4-a54c540e02bf light "sun" {
    direction: -0.3 -1 -0.2;
}

node #030e69b7-ba92-4e55-bd67-5381a2351926 empty "props" {
    position: 0 0 -2;
}

node #75e8622f-285e-414a-8e93-d82ecee1a614 mesh "crate" {
    parent: #030e69b7-ba92-4e55-bd67-5381a2351926;
    rotation: 0 30 0;
    mesh: @cube;
    materials: #5d1e0c2a-7b3f-4a9e-8c21-0f6e5d4c3b2a;
}

node #0c203f1a-b872-4e76-b3e0-0c7c95e00c74 mesh "table" {
    parent: #030e69b7-ba92-4e55-bd67-5381a2351926;
    mesh: @table;
}
```

A node is `node #<id> <kind> "<name>" { … }`, the kind being `empty`, `mesh`, `light`,
`marker`, `path`, `path-point`, `volume`, `sensor`, `body`, `character` or `camera`, the points of a path being the `path-point` nodes
under it, in their order, the parts of a compound body the `volume` nodes under it, or the type of an actor class
(see `doc/actors.md`): its entries are its transform, its properties (`#[export]`) and the connections of its signals,
`on-<signal>: #<id of the actor receiving it> <slot>;`, one line per connection:

```
node #22222222-2222-4222-8222-222222222222 lever "lever" {
    position: 4 0 0;
    on-pressed: #11111111-1111-4111-8111-111111111111 open;
}
```

The sensors, the bodies and the characters have signals connected in the same way (see `doc/actors.md`).

A node of a class the program does not know (a scene of a game opened in Balder's own editor) is kept as an
`UnknownActor`, an empty of its transform, its other entries and its connections written back as they were read.
Its id (`Node3D.guid`) is a uuid it keeps from one save to the next, and the nodes under another name it as their
`parent`, so the file stays flat however deep the tree is: moving a node under another parent changes one line, and a
node is named by its id rather than by its path. The blocks may come in any order; among siblings, the order of the file
is the order of the nodes (`Node::getChildrenInOrder`), which the outline shows and changes. Comments are those of the `.gui` files.

| Entry | Nodes | Value |
|---|---|---|
| `parent` | every node | the id of the node it is under, `#<uuid>`, none under the root |
| `position`, `rotation`, `scale` | every node | three numbers, in the space of the parent, the rotation in degrees |
| `mesh`, `materials`, `lods`, `shadows` | mesh | the mesh asset drawn (`@<key>`, required); the material of each part, an asset of the file (`@<key>`), a material local to it (`#<uuid>`) or `none` for the part's own (`materials: none @brick;`); whether the levels of detail of a model file are built (`true`); whether it casts shadows (`true`) |
| `animations`, `clip`, `machine`, `clip-speed` | mesh, skinned | the files of its clips besides its model file, assets of the kind `animation` (`animations: @moves;`); the name of the clip it starts with, played in a loop (none: its rest pose); the blueprint of the state machine it runs instead (`machine: @states;`); how fast it plays its clips (1) |
| `light`, `color`, `intensity`, `direction`, `range`, `inner-angle`, `outer-angle`, `shadows` | light | `direction`, `point` or `spot`, then as `Light` has them |
| `purpose`, `tags` | marker | `generic`, `spawn`, `waypoint` or `socket`; strings (`tags: "enemy" "boss";`) |
| `choices`, `active`, `total`, `together`, `delay`, `gone` | spawner | structures of a `prefab` and a `weight`; whether it creates instances; how many in all, at once, and the seconds between two; the numbers of those gone (see *The spawners* in `doc/actors.md`) |
| `effect`, `starts`, `event` | particles | the data asset of its effect (`effect: @fire;`); whether it is played as it enters the scene; the event of the clips above it that it is played at (see *Effects of particles* in `doc/assets.md`) |
| `joint` | marker, `socket` | the name of the joint it follows, of the skinned mesh it is right under (`joint: "handslot.r";`) |
| `curve`, `closed` | path | `catmull-rom` or `bezier`; whether the curve goes back to its first point (`false`) |
| `shape`, `size`, `radius`, `height` | volume, sensor | `box`, `sphere` or `capsule`; the sides of a box, the radius of a sphere or a capsule, the height of a capsule, its caps included (only the entries of its shape are written) |
| `active`, `event`, `once`, `triggers`, `mask` | sensor | whether it detects; the name of the event of the clips above it that it detects in, none for all the time; whether it meets a body once each time it starts detecting; whether it meets the triggers; the numbers of the layers it meets |
| `shape`, `size`, `radius`, `height`, `model` | body | `box`, `sphere`, `capsule`, `cylinder`, `plane`, `hull`, `mesh` or `compound`; the sizes of its shape as a volume has them, the height of a cylinder too; the asset of the model of a hull or a mesh (`@<key>`, required by them, refused by the others) |
| `motion`, `mass`, `friction`, `rolling-friction`, `spinning-friction`, `restitution`, `linear-damping`, `angular-damping`, `can-sleep`, `bullet`, `trigger` | body | `static`, `kinematic` or `dynamic`, then as `BodySettings` has them |
| `layer`, `mask` | body, character | the numbers of the layers, 0 to 31 (`layer: 0 2;`), or `none` |
| `projection`, `fov`, `size`, `near`, `far`, `active` | camera | `perspective` or `orthographic`; the vertical field of view of a perspective camera in degrees, the height of the view of an orthographic one; its planes; whether it is the active camera of the scene (`true`, one camera of the file at most) |
| `radius`, `height`, `up`, `slope-limit`, `step-offset`, `snap-distance`, `skin`, `coyote-time`, `push-mass`, `max-slides`, `depenetrations` | character | its capsule (0.4 and 1.8 by default), then as `CharacterSettings` has them, the slope limit in degrees |

An asset is `asset <key> mesh "<path>";`, `asset <key> material "<path>";`, `asset <key> data "<path>";` (a data asset),
`asset <key> blueprint "<path>";` (the logic of a node, see `doc/blueprints.md`) or
`asset <key> animation "<path>";` (a file of clips, possibly a model file declared as a mesh too), the path a `res:/…`, an absolute one, a
built-in mesh (`engine:/meshes/cube`) or a material embedded in a model file (`res:/models/table.glb#0`), named by the
`mesh` and the `materials` of a mesh node and the `model` of a body, each reading assets of its kind. A file
named inside a list or a structure is not declared: its path is written there, `surfaces: "res:/a.data" "res:/b.data";`. A material block,
`material #<uuid> "<name>" { … }`, is a material local to the file, of the entries of a `.material` file (see
`doc/assets.md`), named by its id in the slots of the meshes; building the scene puts it in the cache of the assets. The
kinds of the files of version 1, `model`, `cube`, `sphere` and `plane`, are refused, the error telling the mesh node
replacing them. The writer writes the same file for
the same nodes, so a scene diffs well under version control: the assets in the order of their paths, keyed by the name
of their file (`table_0` for the first material of `table.glb`); the materials local to the file in the order of their
names, their entries holding their defaults left out; the nodes parents first, siblings in their order; the entries of a node in the order of
the schema of its kind, those that do not apply (the cone of a point light, the sizes another shape uses, the dynamics
of a body that is not dynamic) and those holding their default left out; each number the shortest decimal reading back
the same float. A scene
started from a template (the main scene of a new project, see `ProjectTemplate`) gives its nodes and its local materials
ids of their own (`SceneDescription.withNewIds`).

The file is the source of a scene, the one edited and versioned; the game will load a binary file cooked from it
(BAL-187).

The built-in cube, sphere and plane stand in the unit box of the models, as a model loaded from a file does: x and z in
[-0.5, 0.5], y in [0, 1]. The scale of a mesh node drawing one is its size, and its position the centre of its base. An
entry its kind does not read, an entry given twice, a value of the wrong type, two nodes of one id, a parent, an asset
or a local material the file does not declare, an asset of another kind than its entry reads, or a node under itself is
an error telling the file, the line and the column, and why.

### Cooked scenes

The text is the source, what the editor edits and what version control keeps. An exported game ships a cooked scene in its
place, under the same name (`SceneDescription::cooked`): a binary file read without lexing a text, the same description
about 7 times faster (the scenes of a level of 2800 nodes: 124 ms as texts, 18 ms cooked, in release).
`SceneDescription::fromFile` reads either, told apart by their first bytes, so a scene in a folder of the `[export] include`,
shipped as it is, is still read.

It is a packet of `std::pack` (`CookedFormat` tells its layout): the texts, each once, and words of 32 bits. Each type of
node lists its properties once, by their names and the kinds of their values; a node then holds a bit per property and the
values that differ from the defaults, untagged, an instance of a prefab those that differ from its prefab. What the text is
checked for is checked by the export. A class that gained a property, or orders them otherwise, reads the file; one that lost
a property a node gives, or changed its kind, refuses it, and so does another version of the layout: the game is exported again.
