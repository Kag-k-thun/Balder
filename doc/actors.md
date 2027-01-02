# Creating an actor

An actor is a node of a class the game declares: a door, a lever, an enemy, a pickup. Its class is a class over
`Node3D` tagged `#[actor]`, its fields tagged `#[export]` its properties, its signals tagged `#[emits]` and its methods
tagged `#[slot]` its slots. The class registers itself at the start of the program in the registry of the node
classes (`balder::scene::actors`, `nodeClasses`), beside the built-in ones (a light, a camera…). From there, the
scene files save its nodes, the editor adds them, edits their properties and connects their signals to the slots of
other actors, and the game builds them and makes their connections.

This page walks through a door opened by a lever; `doc/editor.md` tells the editor and the scene files. The logic of a
node can also be drawn as a graph rather than written, see *The logic of a node* in `doc/blueprints.md`.

Actors shared by several games go in a plugin, see `doc/plugins.md`.

## 1. A project

Create the project in the project manager of the editor (*New project…*): `My Game` gives the folder `my_game`, and
the package `my_game`.

```
my_game/
    project.toml             # its name and its scenes
    gyllir.toml              # the library of the game, a shared one
    src/my_game.yr           # the root module of the library: the actor classes go under it
    res/scenes/main.scene
```

The library of the game (`my_game`) holds its actor classes. It is a shared library (`target/lib/libmy_game.so`) that
the editor builds and loads when it opens the project (`gyllir build my_game`, about a minute the first time, Balder
being built with it), the tags of its classes registering them as it is loaded; **Compile** (Ctrl+R) builds it again
and reloads it after a change of the code. Its target in `gyllir.toml` leaves Balder to the editor loading it:

```
[targets.my_game]
type = "shared"
package-root = "my_game"
dependencies = ["Balder"]
host-provided = ["Balder"]
output-dir = "target/lib"
```

A project made with an editor target (the template of BAL-128) opens with the actors of its scenes kept as unknown
ones: give its library the `type` and the `host-provided` above, the `[compiler]` of the template, and remove its
`[targets.editor]` and its `editor/main.yr`.

## 2. The class

An actor class goes in a module of the library, declared by the root module:

```
// src/my_game.yr
in my_game;

pub mod ::door;
pub mod ::lever;
```

```
// src/my_game/door.yr
in door;

use balder::core::application::signal;
use balder::scene::actors::tags;
use balder::scene::node;
use balder::scene::node::node3D;

/**
 * A door, opened by the signals connected to its slot `open`
 * */
#[actor ("door", category-> "Gameplay")]
pub class Door over Node3D {

    #[export (label-> "Opening speed", min-> 0.0f, max-> 10.0f, step-> 0.5f, decimals-> 1u32)]
    let mut _speed: f32 = 2.0f;

    #[export]
    pub let mut locked: bool = false;

    #[emits]
    pub let dmut opened: &Signal!{()} = copy Signal!{()} ();

    pub self (name: [c8], dmut parent: &Node)
        with super(name, alias parent)
    {}

    pub over onEnter(mut self, dmut _: &Scene) {}
    pub over onExit(mut self, dmut _: &Scene) {}

    #[slot]
    pub fn open(mut self) {
        if self.locked { return; }
        // … move the panel, at self._speed
        self.opened:.emit();
    }
}
```

```
// src/my_game/lever.yr
in lever;

use balder::core::application::signal;
use balder::scene::actors::tags;
use balder::scene::node;
use balder::scene::node::node3D;

#[actor ("lever", category-> "Gameplay")]
pub class Lever over Node3D {

    #[emits]
    pub let dmut pressed: &Signal!{()} = copy Signal!{()} ();

    pub self (name: [c8], dmut parent: &Node)
        with super(name, alias parent)
    {}

    pub over onEnter(mut self, dmut _: &Scene) {}
    pub over onExit(mut self, dmut _: &Scene) {}

    pub fn press(mut self) {
        self.pressed:.emit();
    }
}
```

What a class needs:

- **Over `Node3D`**, or over another actor class (see *Inheritance*). `Node3D` leaves `onEnter` and `onExit` to its
  classes: an actor overrides them, empty when it has nothing to do as it enters or leaves its scene.
- **The constructor `self (name: [c8], dmut parent: &Node)`**, which builds the nodes of the scene files and of the
  editor; their properties are then given the values of the file, so the constructor sets nothing a property holds.
- **The tags** in scope: `#[actor]`, `#[export]` and `#[emits]` of `balder::scene::actors::tags`, `#[slot]` of
  `balder::core::application::signal` (`use balder::scene::actors::tags;`, `use balder::core::application::signal;`).
- **A type** (`"door"`) of lowercase letters, digits and `-`, starting with a letter, that no other class has (a
  built-in kind, `mesh`, `light`…, or another actor class): a class refused is logged at the start (`Actor class
  'door' refused: …`) and left out.

## 3. The tags

### `#[actor (name, label, category)]`, on the class

| Parameter | Default | Meaning |
|---|---|---|
| `name` | required | the type of its nodes in the scene files, `door` |
| `label` | the name made a sentence (`Door`) | its name in the editor, in the Add menu |
| `category` | `Actors` | the submenu of the Add menu listing it |

### `#[export (…)]`, on a field: a property

The field is mutable, private ones included, of one of the types of the properties:

| Type | Row of the inspector | In the scene file |
|---|---|---|
| `f32` | a number | `speed: 2.5;` |
| `vec3` | three numbers (a colour with `color-> true`) | `tint: 1 0.5 0;` |
| `bool` | a box | `locked: true;` |
| `u32` | a whole number (the 32 layers with `layers-> true`) | `keys: 2;` |
| `[c8]` | a text (a file of the project with `asset-> true`, chosen in a dialog or dropped from the Files panel) | `label: "north";` |
| `Uuid` | a node of the scene, clicked in the viewport or in the outline | `partner: #<id>;` |
| an enum | a dropdown of its members | `opening: slide-up;` |
| a structure (see `#[structure]`) | its fields, a row each | `swing: { clip: "chop"; speed: 1.2; };` |
| a list `[T]` of any of these but a list | its elements, a row each, moved, removed and added | `tags: "red" "big";` |

| Parameter | Default | Meaning |
|---|---|---|
| `name` | the field in kebab case (`_openSpeed` gives `open-speed`) | the name of its entry in the scene files |
| `label` | the name made a sentence (`Open speed`) | the label of its row in the inspector |
| `group` | the label of the class | the section of the inspector holding it |
| `min`, `max`, `step`, `decimals` | -10000, 10000, 0.01, 2 | the range of a number or a vector, and how it steps |
| `color` | `false` | a `vec3` holding a colour |
| `asset` | `false` | a `[c8]` holding the path of a file of the project (`res:/…`) |
| `data` | none | a `[c8]` holding the path of a data asset, the name of its class (see `#[dataAsset]`): another file is refused |
| `prefab` | `false` | a `[c8]` holding the path of a prefab, a scene file: what an actor adds to the scene while it is played (see *In the game*) |
| `scene` | `false` | a `[c8]` naming a scene of the project (see *Asking the runtime*): a dropdown of its scenes |
| `layers` | `false` | a `u32` holding the bits of the collision layers |
| `degrees` | `false` | an angle in radians, given in degrees by the scene files and the inspector |
| `clip` | none | a `[c8]` naming a clip of a mesh, the property of the actor giving that mesh (see *Clips*): a dropdown of its clips |
| `instance` | `false` | meant to differ from an instance of a prefab to another: shown by the inspector for an instance (see `doc/assets.md`) |
| `hidden` | `false` | written by the scene files and shown by no row of the inspector: what is painted in the viewport (see *What is painted*) |
| `set` | none | a method `(mut self, T)` giving the value instead of the field being written |

The default of a property is the value of the field in a node just built. The members of an enum are named in kebab
case (`SLIDE_UP` is `slide-up`, labelled `Slide up`). A field of another type is refused at compilation (`a field
tagged #[export] is a f32, a vec3, …`).

### `#[structure]`, on a record: a value of several fields

A record tagged `#[structure]`, built without argument, groups values that go together; its fields tagged `#[export]`
are the ones the editor edits, in the tab of the actor, and the scene files hold, of the types above, with the
same parameters (`group` and `set` apart). A property holds one, or a list of them:

```
#[structure]
@data
pub record ComboStep {

    #[export]
    pub let mut clip: [c8] = "chop";

    #[export (min-> 0.0f, max-> 5.0f)]
    pub let mut speed: f32 = 1.1f;
}

#[export (group-> "Attack")]
pub let mut combo: [ComboStep] = copy [ComboStep(clip-> "slice"), ComboStep()];
```

A scene file writes each structure between braces, a field at its default left out: a field added to the record later
takes its default in the scenes already saved.

```
    combo: { clip: "slice"; }
           { speed: 1.4; };
```

The range, the colour, the angle, `asset` and `data` given to the `#[export]` of a list are those of its elements.

### `#[dataAsset (name, label)]`, on a record: a class of data assets

Values that belong to no actor (a surface, a vehicle, a line of a dialog) go in files of their own, the data assets, each
of a class the game declares: a record tagged `#[dataAsset]`, built without argument, whose fields tagged `#[export]` are
the properties of its files, with every type and parameter above but `set` (`group` makes a section):

```
#[dataAsset ("surface", label-> "Surface")]
@data
pub record Surface {

    #[export (min-> 0.0f, max-> 1.0f)]
    pub let mut grip: f32 = 1.0f;

    #[export (asset-> true)]
    pub let mut sound: [c8] = "";
}
```

An actor names one with `data`, or several with a list, and reads it through the cache of the assets:

```
#[export (data-> "surface")]
let mut _surface: [c8] = "";

let surface = Assets::data(self._surface).to!{Surface}();
```

A data asset names others the same way. It belongs to no node, so a `Uuid` or a `clip` means nothing in it. Its format,
its cache and its editing are described in `doc/assets.md`.

### `#[emits (name)]`, on a field or a method: a signal

A field holding a `&Signal!{…}`, or a method `(mut self)` returning one, as Balder gives its own signals:

```
#[emits]
pub let dmut opened: &Signal!{()} = copy Signal!{()} ();

#[emits (name-> "hit")]
pub fn hitSignal(mut self)-> dmut &Signal!{f32} { alias self._hit }
```

Its name in the scene files is the field or the method in kebab case, unless `name` gives one. What it gives (its
payload) is the type of the signal: nothing for `Signal!{()}`, a number for `Signal!{f32}`.

The nodes of Balder have signals too, connected in the same way, those of an actor over them included:

| Nodes | Signal | Payload |
|---|---|---|
| sensor | `hit`, a body met | `SensorHit` |
| body, character | `hit-by`, a sensor meeting it | `SensorHit` |
| body, character | `contact-began`, `contact-stayed`, `contact-ended` | `&PhysicsBody3D` |
| interface layer | `chosen` | a text |
| screen | `opened`, `closed`, and `chosen` as a layer | none, a text |
| spawner | `spawned`, an instance created; `emptied`, all of them gone | a node, none |
| particles | `finished`, the last particle of the effect gone | none |

A `SensorHit` tells the sensor, the body, the point, the normal and the direction (see *Sensors* in `doc/physics.md`). A
signal of the class of one of these names hides it.

### `#[slot (name)]`, on a method: a slot

The screens have slots of their own, `open` and `close` (see *The screens*), an actor over `GameScreen` too, and the spawners
`start`, `stop` and `restart` (see *The spawners*). The systems of particles have `play`, `stop` and `restart` (see *Effects of
particles* in `doc/assets.md`).

A method taking the payload of the signals connected to it: `open (mut self)` takes the signals of no payload,
`push (mut self, force: f32)` the signals of a number. A signal is connected to a slot only when the types match
exactly.

## 4. In the editor

Open the project from the project manager: the editor opens on it, builds the library of the game in the background,
the status bar telling how far, then loads it, the scene built again with its classes; a library newer than its
sources is loaded right away. A build that fails tells its first error in the status bar and in a dialog showing it as
the compiler wrote it, with buttons opening the file of all its errors (`.target/game-build-errors.txt`) and its whole
output (`.target/game-build.log`).

- **Compile**, on the right of the menu bar (Ctrl+R), builds the library again and reloads it: a change of the code of
  the door is taken without leaving the editor, the actors of the scene and their connections kept. What a class no
  longer declares (a property renamed, a signal or a slot removed) is dropped from the scene and logged, the scene
  left unsaved; an actor whose class is gone is kept as an unknown one.
- **Add** lists the classes by category, after the built-in kinds: *Add → Gameplay → Door* adds a door where a cube
  goes, its properties holding their defaults.
- **The tab of the actor**, opened by *Edit the actor…* in the inspector, shows its properties in the section of its class
  (or of their groups), edited and undone as any other. The elements of a list are numbered rows, with buttons moving one up or down and removing it, and
  *Add* under them. The inspector shows the properties too while the scene is played, or with several actors selected.
- **Connections**: the *Signals* panel, a tool of the right rail, has the connections of the node selected, an actor, a body, a sensor or a screen. Choose a signal of the node, an
  actor or a screen of the scene having a slot taking it, then the slot, and click *Connect*; pick a connection in the table and
  click *Remove the connection* to remove it. Select the lever, choose `pressed`, the door, `open`: once the game
  builds the scene, pressing the lever opens the door. Each change is undone as the others (Ctrl+Z).

The editor does not run the actors: it keeps their properties and their connections, the game makes them.

## 5. In the scene file

The nodes of an actor are written under the type of their class, their properties and their connections among their
entries, a connection being `on-<signal>: #<id of the actor receiving it> <slot>;`:

```
node #11111111-1111-4111-8111-111111111111 door "door" {
    position: 3 0 0;
    speed: 4;
}

node #22222222-2222-4222-8222-222222222222 lever "lever" {
    position: 4 0 0;
    on-pressed: #11111111-1111-4111-8111-111111111111 open;
}
```

A property holding its default is left out. A node of a class the program does not know (a class renamed, the scene
opened while the library of the game is not loaded) is kept as an `UnknownActor`: an empty of its transform, its other
entries and its connections written back as they were read, so that nothing is lost.

## 6. In the game

The game builds a scene file as any other; the build connects the signals of its actors to the slots their
connections name, emitted in the thread of the scene:

```
SceneDescription::fromFile(path).build(alias scene:.getRootNode());
```

A connection that cannot be made is logged (`Scene` warning) and left out: the node it names is not in the scene,
has no such slot, or its slot does not take the payload of the signal; the actors of an unknown class keep their
connections without them being made. The actors built in code connect their signals themselves:
`lever.pressed:.connect(alias box, &door:.open)`, or give a node its connections (`node.connections = …`) before
building, as the scene files do.

An actor adds an instance of a prefab to the scene it is in, and removes a node from it:

```
if let Ok(dmut scene) = alias self:.getScene() {
    scene:.instantiateLater("res:/prefabs/crate.scene", RigidTransform(marker.transformation), (&self:.placed)?);
    scene:.removeLater(alias old);
}
```

Both wait until every actor ticked, and are made before the physics steps, no frame being drawn meanwhile: an actor
never ticks in a scene half changed. The instance goes under the root of the scene, named after its file (`crate`,
`crate_2`…), its signals connected; its actors tick from the next tick on. The last argument is given the instance once
it is in the scene (`fn placed(mut self, dmut node: &Node3D)`), `none` when nothing is done with it. A prefab that
cannot be read is logged as an error, and left out.

A tick creates one instance at least, then others for a few milliseconds (`SceneChanges::SLICE`), those left waiting for the
next ticks in the order they were asked for: many asked for at once, as the spawners of a zone entered do, make no tick long.

Reading the files of a prefab takes a while the first time: `Assets::preload(path)` loads them as the scene starts (see
`doc/assets.md`). The places are the markers of the scene, by their purpose for one:
`Marker3D::ofPurpose(alias self:.getRoot(), MarkerPurpose::SPAWN)`.

`scene:.instantiateUnder(alias node, path, place, placed)` puts the instance under a node instead, its place in the space of
that node: it leaves with it.

### The spawners

Most of what a game adds needs no code: a `Spawner3D` (*Add ▸ World ▸ Spawner*, `spawner` in a scene file) creates instances of
prefabs while the scene is played, under itself.

```
node #33333333-3333-4333-8333-333333333333 spawner "wolves" {
    position: 12 0 4;
    choices: { prefab: "res:/prefabs/wolf.scene"; weight: 3; }
             { prefab: "res:/prefabs/bear.scene"; };
    total: 4;
    together: 2;
    delay: 1.5;
    active: false;
    on-emptied: #11111111-1111-4111-8111-111111111111 open;
}
```

- **What**: `choices`, each as likely as its weight. The choice follows the seed of the run (see `startRun`): the same instance is of
  the same prefab each time it is created in a run.
- **Where**: at the spawn points (markers of the purpose `spawn`) right under the spawner, each in turn, or at the spawner without any.
- **How many**: `total` in all, 0 for no end (1 by default); `together` at once, 0 for all of them; `delay` seconds from one to the next.
  With neither a total nor a number at once, there is one at a time.
- **When**: from the start, or, `active` being false, once its slot `start` is called, by a sensor or a lever for one. `stop` creates no
  more, those there staying, and `restart` removes every instance and begins again.
- **Signals**: `spawned`, with each instance, and `emptied`, once all those of a total are gone.

An instance is gone once it is removed from the scene, or once the game tells it: an actor whose body stays where it fell calls
`spawner:.leave(self)`, the spawner being its parent. The instances leave with the zone of the spawner. A zone loaded again, or a save
read, has those not gone, new, at their places; `forgetState("spawner")` brings them all back.

## Clips

A skinned mesh of the scene plays its clips by itself (see *Animated characters* in `doc/editor.md`): an actor finds the
mesh and asks for a clip by its name, the time it takes given back. `mesh:.animation()` gives its player, for the layers,
the state machines, the events and the end of the clips.

```
#[export]
pub let mut model: [c8] = "pivot/knight";      // the path of the mesh under the actor

#[export (clip-> "model")]
pub let mut attack: [c8] = "Attack";            // one of the clips of that mesh, chosen in a dropdown

let lasts = mesh:.play(self.attack, looping-> false, speed-> 1.0f, fade-> 0.1f, layer-> 0us);
```

A mesh may run a state machine made in the editor instead, `mesh:.setNumber("speed", speed)` giving it what it follows (see
*The states of an animation* in `doc/blueprints.md`).

`clip` names the property of the actor giving the mesh, its path or its id. It holds for a list of texts and for the
fields of a structure too, the property being one of the actor.

A clip has events, each a name at a time (a footstep), or lasting from it for a while. They are set on the timeline of the
clip in the editor (see *Documents* in `doc/editor.md`), or added by the code (`AnimationClip.addEvent`), and signalled by
the player of the mesh as the clip goes through them: once for an event of a single time (`AnimationEventPhase::INSTANT`),
as it begins (`BEGIN`) and as it ends (`END`) for one that lasts, which ends too when the clip is stopped or replaced before.
What an event does is up to the game.

## Ticks

An actor runs code at each tick of its scene by asking for its ticks (`self.ticked = true`, in its constructor) and
overriding `onTick (mut self, delta: Duration)`: it moves, reads the input actions, emits its signals. The editor ticks the
actors only while the scene is played (see *Playing* in `doc/editor.md`), the nodes of the editor ticking still: an
actor placed in a scene does nothing until Play, and Stop puts it back where it was placed.

```
#[actor ("spinner", category-> "Gameplay")]
pub class Spinner over Node3D {

    #[export (degrees-> true)]
    pub let mut speed: f32 = 1.0f;

    pub self (name: [c8], dmut parent: &Node)
        with super(name, alias parent)
    {
        self.ticked = true;
    }

    pub over onEnter(mut self, dmut _: &Scene) {}
    pub over onExit(mut self, dmut _: &Scene) {}

    pub over onTick(mut self, delta: Duration) {
        let r = self.rotation;
        self.rotation = makeVec3(r.x, r.y + self.speed * cast!f32(delta.allMicros) / 1_000_000.0f, r.z);
    }
}
```

An actor can be over a built-in class of Balder rather than over `Node3D`, keeping what the built-in class does: the
player of the *Third person* template is over `CharacterBody3D` (its capsule, its controller and its body entering the
physics of the scene as any character), moved by `moveAndSlide` at each tick. Its properties start with those of the
built-in class, in their own sections of the inspector (its capsule, its slope limit, its step offset, its collision
layers), then come those of the actor class, all saved by the scene files. The default of a built-in property is what the
constructor of the actor gives (`super(name, alias parent, radius-> 0.3f)`): an entry left out keeps it. An exported field
of the name of a built-in property replaces it. The projection of an actor over a camera is the one of its class, over
`PerspectiveCamera` or `OrthoCamera`: the inspector does not change it.

## Input

An actor reads the input actions of the project (`[actions]` of `project.toml`, edited in *Project → Settings… →
Input*) by their names, through the actions of its scene for this tick (`self:.actions()`, none outside a scene), never
the keys themselves, so that the player rebinds them and a gamepad works as the keyboard does:

```
pub over onTick(mut self, delta: Duration) {
    if let Ok(dmut a) = alias self:.actions() {
        let front = a:.axis("back", "forward");    // -1 to 1, a key 1, a stick pushed as far as it is
        let running = a:.held("run");               // a key held, or an axis past its dead zone
        if a:.pressed("jump") { self:.jump(); }     // went down since the tick before, once
        if a:.released("aim") { self:.stopAiming(); }
        let trigger = a:.strength("shoot");          // 0 to 1
        let walk = a:.vector("left", "right", "back", "forward"); // a stick or four keys, no longer than 1
        if a:.released("throw") { self:.throw(a:.heldTime("throw")); } // the time it was held, in seconds
    }
}
```

`vector` reads four actions as one direction, the dead zone being a disc around the rest of the stick and a diagonal of
keys no faster than a straight line. The mouse moves by amounts, which no strength tells: `motion` is how far it went the
way of an action during this tick (in the units of the screen, the notches of the wheel), `motionAxis` and `motionVector`
its two and four action forms. A speed is multiplied by the time of the tick, an amount is not:

```
let turn = a:.vector("look-left", "look-right", "look-down", "look-up") * (self.lookSpeed * seconds)
         + a:.motionVector("look-left", "look-right", "look-down", "look-up") * self.turnByUnit;
```

A binding is `key:<name>` (the place of the key, named as SDL names it: `key:W` is Z on an AZERTY keyboard, `key:Left
Shift`, `key:Space`), `mouse:left` (`middle`, `right`, `x1`, `x2`), a motion of the mouse (`mouse:x-` to the left, `mouse:x+` to the right,
`mouse:y-` up, `mouse:y+` down, `mouse:wheely+` the wheel away from the user, `mouse:wheelx+` to the right; a whole notch
of the wheel reads as pressed, for a next weapon), `pad:<button>` (`pad:a` the south button,
`pad:start`, `pad:dpup`, any gamepad) or `pad:<axis>+` / `pad:<axis>-` (`pad:lefty-` the left stick up,
`pad:righttrigger+`). The devices are counted (`InputDevices`) and each scene copies them once a tick (`ActionState`),
so a tap between two ticks still reads as pressed and released, and two scenes read the same press. A scene whose
Scene3D has not the focus reads nothing. An unknown action reads as never acted, logged once.

An action takes a table to be tuned, `{bindings = ["mouse:y-", "pad:righty-"], dead-zone = 0.3, sensitivity = 1.5,
inverted = true}`: the sensitivity multiplies the strength of its gamepad axes and its motions, not its keys; inverted, it
reads the other way of its sticks and of its motions, both actions of an axis being inverted together (up and down).

### The mouse

A scene asks for the mouse with `capturesMouse`: its cursor is hidden and held in place, its motions going on past the
edges of the window, until the scene gives it back (a menu shown):

```
if let Ok(dmut s) = alias self:.getScene() { s.capturesMouse = true; }
```

The Scene3D drawing the scene captures the mouse while the scene has the focus, once the cursor is over it
(`Scene3DLayout::grantsMouse` keeps it from the scene). In the editor, the mouse is given to a game played through a
camera of its scene, not to one watched through the editor camera; Escape gives it back, a click in the viewport gives it
to the game again, and it is free while the game is paused.

### The camera

A **camera rig** (`CameraRig3D`, *Add ▸ Camera ▸ Camera rig* in the editor) holds a camera around a node: the character
it is under, or the node picked in *Follows*. Nothing of it is a number to guess: the rig stands at the point it turns
around, over the head of the character, and the first camera right under it stands at the end of the arm, behind, above
or over a shoulder, both placed in the viewport. Its rotation is the one it starts from.

While the scene is played, once the bodies of a tick are placed (`CameraRig3D::advance`), it turns by its four look
actions, the keys and the sticks at a speed (*Stick speed*, degrees a second) and the mouse by an angle (*Mouse turn*,
degrees for a unit of the screen), between *Lowest* and *Highest*; it goes where the node followed is, without turning
with it; and a body between the point it turns around and the camera pulls the camera in at once, letting it back out
slowly (*Return time*). The bodies of the node followed never do; those of the layers unchecked neither (the other
characters, on a layer of their own). The times are those closing most of a gap, in seconds, 0 for none. A rig asks for
the mouse as the scene starts (*Takes mouse*).

The game drives the rest:

```
let forward = rig.yaw + atan2(walk.x, walk.y);                       // walk from the view
if a:.pressed("lock") { rig:.lockClosest(alias foes, within-> 0.8f); } // the closest node to the middle of the view
if a:.pressed("lock-right") { rig:.lockNext(alias foes, right-> true); }
rig:.unlock();
rig:.shake(0.02f, 0.3f);                                              // radians, seconds
rig:.restart();                                                       // the character was sent elsewhere
```

Locked, the rig turns toward its node, the nodes it may be locked on being chosen by the game, and the lock ends when the
node leaves the scene.

### The interface over the scene

An **interface layer** (`HudLayer`, *Add ▸ Interface layer* in the editor) draws a `.gui` file over the image of the
scene while it is played: gauges, texts, buttons. Its look comes from the sheets the file names:

```
@style "hud.style";

FloatingLayout .hud {
    ProgressBar #health .health 100;
    Label #hint .hint "";
}
```

```
.hud { width: 100%; height: 100%; }
.health { left: 48; top: 48; width: 480; height: 22; }
.hint { right: 48; bottom: 48; font-size: 32; }
```

A child of a `FloatingLayout` is anchored to the sides its style sets: `left` and `top` to a corner, `right` and
`bottom` to the opposite one, two opposite sides stretching it.

- **Sizes.** The pixels of the sheets are those of a screen of the size the layer is *made for*, 1920 by 1080 by default.
  The whole layer, its fonts and its borders included, is scaled so that this screen fits in the image, whatever the
  size of the window and the scale of the desktop. *Zoom* makes it larger or smaller, for a setting of the player.
- **Sheets.** They style the widgets of the layer only, and the sheets of the interface around the scene (the editor) do
  not reach them: a layer looks the same played in the editor and in the game. A widget given no colour is transparent.
  Their conditions read the size of the image as the one of the window, `@when (window.width < 1000)`, before *made for*
  scales it.
- **Mouse.** The scene takes the clicks and the cursor but over the widgets that use them (a button, a field, a widget
  with a tooltip or whose click is listened to), and everywhere while it holds the mouse (`capturesMouse`).

The nodes find the widgets by their ids once the scene is played, from its first tick on:

```
if let Ok(dmut hud: &HudLayer) = self:.getRoot():.find(Path("hud")) {
    if let Ok(dmut bar: &ProgressBar) = hud:.find("health") { bar:.setValue(self.health); }
}
```

An `on-…` attribute names one of the slots every layer has, those of the screens (see below); for the rest, a node listens to
the signals of the widgets it finds (`button:.clicked():.connect(…)`). A widget inside another one with an id is found by its
path, `hud:.find("card-1/title")`. `shown` hides a layer and keeps its widgets. Several layers are drawn in the
order they enter the scene, the last one over the others, and leave it with the nodes they are under.

The editor edits the file in a tab, previewed in an image of any size, and shows it over the viewport (see *The
interfaces* in `doc/editor.md`). A file that cannot be read keeps the last version read, `problem` telling why.

An export ships the file with what it and its sheets name: the files they import, their fonts and their images.

### The screens

A **screen** (`GameScreen`, *Add ▸ Screen* in the editor) is an interface layer opened over the scene and closed again: a
title, a pause menu, its options, an inventory, a map. The screens opened are stacked: the last one is over the others and
the only one taking the mouse, and closing it goes back to the one under it.

| Property | Default | Meaning |
|---|---|---|
| `opened-by` | none | the input action opening it while no screen is open |
| `closed-by` | none | the input action closing it while it is the last one opened, the same one or another |
| `open-at-start` | `false` | open as the scene starts: a title |
| `pauses` | `true` | the game waits while it is open, until it went out |
| `covers` | `true` | the screens under it are hidden meanwhile |
| `transition` | `fade` | `none`, `fade`, `from-left`, `from-right`, `from-top` or `from-bottom`, the other way round as it closes |
| `transition-time` | `0.2` | in seconds |

The buttons of a layer or of a screen need no code, its file naming the slots every layer has:

```
PushButton "Resume"   { on-click: screen::back; }
PushButton "Options"  { on-click: screen::open("options"); }
PushButton "Title"    { on-click: screen::change-scene("title"); }
PushButton "Quit"     { on-click: screen::quit; }
PushButton "Play"     { on-click: screen::choose("play"); }
```

`back` closes the screen, with those opened over it, `close-all` goes back to the game, and `open` takes the name of the node of
the screen. `choose` only emits the signal `chosen` of the layer, with the name given: what it does is told by what listens to
it, an actor, a blueprint or the flow of the game (`doc/flow.md`).

- **The game paused.** The nodes are not ticked and the physics is not simulated, but for the open screens and the nodes under
  them. A loading screen makes the game wait too (`Scene.held`), neither lifting what the other holds.
- **The mouse** the scene captured is given back while a screen is open, and captured again once none is.
- **Connections.** A screen has the slots `open` and `close` and the signals `opened`, `closed` and `chosen`, connected in the *Signals*
  panel as those of an actor: `on-cleared: #<id of the screen> open;`.
- **In code**, a class over `GameScreen` writes what it shows in `onOpened`, called before it is seen, and calls `close`.
  `Scene.getScreens` is the stack: `named`, `last`, `back`, `closeAll`.

## Asking the runtime

The game asks the program running it (the runtime, or the play mode of the editor) to play another scene of the project
by its name in `[scenes]`, or to quit, both run at its next update, never inside a tick (`balder::game::requests`):

```
if self.reachedTheDoor { changeScene("level2"); }
if a:.pressed("menu") { quitGame(); }
```

The files of the scene are read in the background, the scene played going on meanwhile. With a loading screen
(`loading-screen` of `project.toml`, a `.gui` file), the screen covers the image at once and the game waits under it, its
`ProgressBar` of the id `progress` (`max: 1`) told how far the scene is. A screen without a bar moves what it likes by its style
sheet: the variable `app.loading` goes from 0 to 100, smoothly, `@when (app.loading >= 50) { display: normal; }`.

A node under the root of the scene marked `persistent` ("Kept by the next scene" in the inspector, group *Scenes*) goes
to the next scene as it is, with the nodes under it: a player and what it holds, the score, a music. When the next scene
has a node of the same name under its root, the node kept takes its place and its connections, so that each scene can be
played alone. A game over sets `persistent` to false before it asks for the first scene.

A scene is added to the one played, and removed, by its name too: the rooms of a building near the player, the next part
of a track, an interior.

```
#[slot]
fn onNear(mut self) { addScene("cave"); }

#[slot]
fn onFar(mut self) { removeScene("cave"); }
```

Its nodes are built a few at each update under a node of the name of the scene, and nothing ticks in it, nor is any of its
meshes drawn, until they are all there: they appear in the same frame, and the scene played is not recorded again for each of
them. Its cameras draw nothing. A scene removed leaves the same way, its nodes over several updates, nothing ticking in it any
more from the start. `changeScene` drops the scenes added.

What goes from a scene to the next (a title, the levels, the end) can be written in a script, without code: see `doc/flow.md`.

### Worlds and zones

A world too large to be loaded whole is cut in **zones**, each a scene of the project, loaded and released around the player
without a loading screen. The scene played holds a **world** (`World3D`) and, under it, a **zone** (`Zone3D`) for each of them
(*Add ▸ World* in the editor):

```
node #… world "world" {
    target: #…;
    margin: 4;
    budget: 1024;
}

node #… zone "castle" {
    parent: #…;
    scene: "castle";
    neighbours: "road" "crypt";
    size: 80 60 80;
}
```

- The world follows the node `target`, or the active camera without one.
- The zones the node followed is in are loaded, with those they name as `neighbours`: what matters is where the player can
  go, not what the camera sees. A zone is left once the node is out of its volume by `margin`, so that walking along a border
  loads nothing twice. Out of every zone, the last one stays.
- `budget` is the memory, in MB, under which the zones left are kept, for a player coming back: over it, the furthest goes
  first. `0`, the default, releases them at once.
- The nodes under a zone are its **stand-in**, a light mesh of what is seen from afar: drawn while the scene of the zone is
  not there, out of the scene while it is.
- The scene of a zone is laid out in the coordinates of the world: moving the zone does not move it. Its name must not be
  the one of another node under the root of the scene played.

A zone entered before all its nodes are there, its colliders included, is **late**: the game waits (`Scene.held`) while the
rest is built faster, rather than letting the player fall through the ground. Seeing it happen means that the zones are too
small for the speed of the player, or that a neighbour is missing. The first zones are loaded under the loading screen.

`moveFollowed(place)` puts the node followed somewhere else in the world, in another zone maybe, whose scene is then waited for
as one entered late: `standing-> true` when the place is a surface it stands on, rather than where its origin goes.

What is saved of a zone is kept when it is released, and given back when it is loaded again (see *Saves*).

## The files of the player

What the game keeps for its player (its settings, its saves) goes in the folder `user:/` names, as toml
(`balder::game::user_files`):

```
let dmut settings = copy Dict();
settings["volume"] = (0.8f).to!{&Config} ();
writeUserFile("settings.toml", settings);

if let Ok(s) = readUserFile("settings.toml") { … }   // none when it was never written
```

`writeUserFile` never waits for the disk: a game can write whenever something happens, a file asked for again before it was
written being written once. A crash or a power cut leaves the file as it was or the new one, never a part of it. A file that
cannot be written is logged and told by `takeUserFileFailures`; `readUserFile` throws for a file that is not a toml.

The folder is `~/.local/share/<user-folder>` (`$XDG_DATA_HOME` when it is set) for a game run by itself, `user-folder` being
told by `project.toml` or made from the name of the project: a game renamed keeps its saves by telling the folder it had.
Played from the editor, the game uses `target/user` of its project instead, which can be removed to start afresh.

## Saves

An actor marks the properties that change as the game is played; how it is tuned stays in the scene files, so that an update
of the game reaches the players who have a save:

```
#[export (saved-> true)]
pub let mut opened: bool = false;     // kept

#[export (min-> 0.0f)]
pub let mut speed: f32 = 2.0f;        // the one of the scene, always
```

A scene left (`changeScene`, `removeScene`) then entered again is as the player left it: the values marked, and the nodes
removed. A node with *Place kept by the saves* (group *Scenes* of the inspector, `saved` in the code) keeps its position and
its rotation too, and one the game added is kept only when it has it (an item dropped, not a projectile): an instance of a
prefab, or an actor. The rest starts again as the scene tells it: the clips, the blueprints, the velocities, the physics.

The game saves and loads whenever it asks (`balder::game::requests`), from an actor, from a node of its blueprint (*Save the
game*, after any signal) or from the flow of the game (see `doc/flow.md`):

```
#[slot]
fn onOpened(mut self) { saveGame("1"); }        // as often as something happens

if hasSave("1") { loadGame("1"); }              // the scene it was saved in is loaded, as changeScene does
setGameValue("boss", "beaten".to!{&Config} ()); // what is of no node; gameValue("boss") reads it
forgetState("foe");                             // the foes are back once their scene is entered again, the doors staying open
```

The state is taken between two updates, once a second at most, and written in the background; the save waiting is made before
the scene changes and before the game ends. `saveSlots()` lists the saves with their dates, `removeSave` removes one
(`balder::game::saves::save_slots`). They are in `user:/saves/<slot>.toml` (see *The files of the player*).

Another run (`startRun`) forgets the state of the scenes and the values of the game: a new game starts with one. A save made
before an update gives back what the scenes still have; one made by a later version of the engine is refused.

## What is painted

An actor painted over the surfaces of the scene (grass, stones, decals) is a `PaintedNode3D`: selected, it gives the editor its
*Paint* tool (see `doc/editor.md`). It tells the property holding what is painted, a text of any form, and receives the strokes:

```
#[actor ("moss", category-> "Gameplay")]
pub class Moss over PaintedNode3D {

    #[export (hidden-> true)]
    pub let mut places: [c8] = "";

    pub over paintedProperty (self)-> [c8] { "places" }

    pub over beginStroke (mut self) { … }
    pub over paint (mut self, hit: SurfaceHit, brush: Brush) { … }   // where the brush is, once per place it goes through
    pub over endStroke (mut self) { … }                              // the property is written here
}
```

What `paint` changes is shown at once, by the actor itself; the property is read before the stroke and after `endStroke`, the
two being one change of the history. `paintRefusal` tells why nothing can be painted (*choose a plant first*), in the status bar.

`Scene::surfaceUnder (ray)` gives the surface a ray hits first, its point and the way it faces, by the triangles drawn: it needs no
body, unlike `raycast`. Thousands of instances of a mesh are one `InstancedMesh3D` (see `doc/render-graph.md`) rather than a
node each, and `PlaceText` writes their places as a text.

## Random choices

What a game draws at random comes from its run (`balder::game::run`): a seed, and a stream of numbers for each use, by
its name. The same seed gives the same choices, and the choices of a use do not depend on how many numbers the others
drew:

```
let dmut rooms = alias randomStream("rooms");
if let Ok(i) = weightedIndex(alias rooms, copy [r.weight for r in self.rooms]) { changeScene(self.rooms[i].scene); }
```

`weightedIndex` draws an index as often as its weight, from a list of structures edited in the inspector for one:

```
#[structure]
@data
pub record Room {
    #[export (scene-> true)]
    pub let mut scene: [c8] = "";

    #[export (min-> 0.0f)]
    pub let mut weight: f32 = 1.0f;
}
```

The program starts a run before the first scene and logs its seed; the run goes on from a scene to the next. `Play` starts
one with the seed of the project settings, a new one when it has none (see `doc/editor.md`), and the runtime with the one of
`--seed`. A game starts another with `startRun(newSeed())`. `runNumber()` tells whether what a game kept from a scene to the
next is of the run going on.

## Inheritance

An actor class over another actor class has the properties, the signals and the slots of the other one, then its own:

```
#[actor ("locked-door", label-> "Locked door", category-> "Gameplay")]
pub class LockedDoor over Door {

    #[export]
    pub let mut key: [c8] = "";

    pub self (name: [c8], dmut parent: &Node)
        with super(name, alias parent)
    {}

    #[slot]
    pub fn unlock(mut self) { self.locked = false; }
}
```

A node is of the class the furthest from `Node3D` among those it is of (`actorClassOf`): a locked door is written
`locked-door`. Actors are built by inheritance only, Balder having no components.
