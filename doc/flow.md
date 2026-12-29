# The flow of a game

The states a game goes through (a title, playing, paused, over) and what goes from one to the next are written in a script, a
`.flow` file named by the project. It outlives the scenes, and needs no code:

```
# project.toml
main-scene = "title"
flow = "res:/game.flow"
```

```
// the state the game starts in
start title;

state title {
    enter { change-scene("title"); }
    on menu.chosen("play") -> playing { change-scene("arena"); }
    on menu.chosen("quit") -> leaving;
}

state playing {
    on player.died -> over;
    on pause -> paused;
}

state paused {
    enter { open("pause"); }
    leave { close-all; }
    on pause -> playing;
}

state over { after 3s -> title { start-run; } }
state leaving { enter { quit; } }
```

The states are flat: going back from `paused` to `playing` does not load the arena again, what loads it being on the transition
from `title`.

## The script

| Written | What it is |
|---|---|
| `start title;` | the state the game starts in, first in the file |
| `state title { … }` | a state, in any order |
| `any { … }` | transitions leaving every state but the one they lead to |
| `enter { … }`, `leave { … }` | what is done as the state is entered, and left |
| `on player.died -> over;` | a transition taken by a signal of a node |
| `on menu.chosen("play") -> playing;` | the same, for the first values of the signal: texts, numbers, `true` or `false` |
| `on pause -> paused;` | a transition taken by an input action pressed |
| `after 3s -> title;` | a transition taken after some time in the state |
| `on … -> playing { … }` | what is done between the two states |

A node is named by its path from the root of the scene played, `arena/player`, a part of it between quotes when it is not a name
(`"the hero"/arm.broken`). When several transitions could be taken at a tick, the first written is. A comment is `//` to the end
of the line, or between `/*` and `*/`.

| Action | Effect |
|---|---|
| `change-scene("arena")` | plays another scene of the project (see *Asking the runtime* in `doc/actors.md`) |
| `add-scene("cave")`, `remove-scene("cave")` | adds a scene to the one played, removes it |
| `drop-persistent` | the persistent nodes go with the others at the next change of scene: the game starts again |
| `save-game("1")` | saves the game in a slot (see *Saves* in `doc/actors.md`) |
| `load-game("1")` | loads the game saved in a slot, what follows waiting for its scene; the flow stops when there is no such save |
| `forget("foe")` | the nodes of a type are as their scenes describe them again, once entered |
| `start-run` | starts another run, its seed drawn from the one before; the program starts the first one itself, with the seed it is given |
| `open("pause")`, `close("pause")`, `close-all` | the screens of the scene |
| `wait(1.5)` | waits before what follows, in seconds |
| `quit` | quits the game |
| `door.open`, `player.heal(20)` | calls a slot of a node |

## As it runs

- **The scene changing.** What follows a `change-scene` waits for the scene to be played: `change-scene("arena"); open("intro");`
  opens the screen of the arena. No transition is taken meanwhile, whoever asked for the scene, and the time in the state does
  not go by.
- **At the start** the main scene is played already: a `change-scene` naming it, before anything else, does not load it again. The
  main scene is to be the one of the first state.
- **A screen pausing the game** does not stop the flow, which goes on at each tick.
- **Errors.** A script that cannot be read, or that names a scene or an input action the project does not have, keeps the game
  from starting, telling the line. An action that cannot be done (a screen the scene does not have) stops the flow, not the
  game, the log telling the line. A state waiting for a node the scene does not have is a warning.
- **In the editor**, Play runs the flow from the main scene; another scene is played alone, without it. The same goes for
  `balder-runtime --scene`.

## The script as a graph

A `.flow` file opens in the editor as the graph of its states, from the Files panel, whose menu makes a new one (*New blueprint*,
*Game flow*). It is edited on the canvas of the blueprints (see *The behaviours* in `doc/blueprints.md`): a state holds what
*On enter* and *On leave* do, a transition what takes it, linked to *Take it*, and what *On take* does. The `order` of *Take it*
is the order the transitions of a state are written in.

- **The script is the document.** An edit changes the part of the text it is about: the comments and the formatting of the rest
  stay as they are. What is removed goes with the comments glued over it and the one ending its line; a transition moved to
  another state is written again, without the comments it held.
- **What a script cannot hold** is listed among the problems: a transition nothing takes yet, an action nothing leads to, a name
  that is not one. The text stays the last one it could be meanwhile, and the file is not saved until they are solved.
- **The places of the states** are in a file beside the script, `game.flow.layout`, written once a state is moved or added, so
  that moving one leaves the script as it is. Without it the states are placed by themselves. The Files panel renames, copies
  and removes it with the script. The nodes inside a state or a transition are always placed by themselves as the file is
  opened.
- **Edited elsewhere**, the script is read again when the graph has no unsaved changes; otherwise the first save tells it, and
  the second one writes over it.
- **In Play**, the graph shows the state the game is in, and F9 gives breakpoints to its states, transitions and actions, as for
  the blueprints. The game runs the script it started with: once another one is saved, the graph is watched again from the next
  Play.

`FlowSource` holds the text and the graph: `FlowDraft` reads the states back from the graph, and `FlowWriter` edits the text to
hold them.

`GameFlow` makes of the script a machine of states run as the behaviours (see `doc/blueprints.md`): `FlowScript` reads it, each
part telling its place in the text, and `FlowGraph` gives the machine.
