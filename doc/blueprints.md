# Running blueprints

The first part tells how any program runs its blueprints, the last one what those of the nodes of a scene do (*The logic of a
node*). A blueprint is drawn with a `BlueprintView` (see `doc/gui.md`) and run by the program with three classes of
`balder::blueprint::run`, which know nothing of the actors nor of the scene:

- `BlueprintProgram` tells what the nodes of a library do, declared with their kinds.
- `BlueprintPlan` is a blueprint ready to be run, its links followed and its typed values read once. The runs of the same
  blueprint share it. `problems` tells what keeps it from being run.
- `BlueprintRun` runs a plan for an owner (`BlueprintOwner`), with variables of its own.

```
let dmut program = copy BlueprintProgram(copy BlueprintLibrary("door", "Door"));
addBasics(alias program);
program:.addEvent(BlueprintKind("start", "Start", outputs-> copy [BlueprintPin("then", "flow")]));
program:.addKind(
    BlueprintKind("open", "Open", inputs-> copy [BlueprintPin("in", "flow")], outputs-> copy [BlueprintPin("then", "flow")]),
    &open,
);

let plan = copy BlueprintPlan("door.blueprint", graph, program);
let dmut run = copy BlueprintRun(plan, alias door);
run:.start("start");
```

## The nodes

- **An event** has outputs of flow and no action. The owner starts it by its kind (`start`), with the values of its outputs;
  `matching` keeps the ones whose inputs have some values, the event of one action for instance.
- **A node with a pin of flow** is run as the flow reaches it. Its outputs keep their values for the nodes run after it, in
  what the same event started.
- **A node without any** only gives values. It is computed each time a node reads it, once for the inputs of that node.

What a node does is a function given a `BlueprintCall`: it reads its inputs (`number`, `flag`, `text`, `vector`, `value`),
gives values to its outputs (`output`), and tells what comes next:

| Call | Effect |
|---|---|
| `follow ("then")` | runs what is after an output, all of it before what is after the next one followed |
| `again ()` | runs the node again after those followed, `turn` being one more: a loop |
| `wait (seconds)` | waits before the nodes followed, until a later `update` at least |
| `waitFor ("opened")` | waits for a signal, whose values go to the outputs of their names |
| `fail ("why")` | stops the run |

`addBasics` declares the types `flow`, `number`, `flag`, `text` and `vector`, the nodes *Branch*, *Sequence*, *Repeat*, *While*
and *Delay*, the variables, and the operations on numbers and flags.

## Time and errors

The owner calls `update` at each tick, and `receive` for each signal: nothing blocks, a part of a sequence or the body of a
loop that waits making what follows it wait. An event started again while it waits runs beside itself.

A node that fails, that reads a node which has not run before it, or a loop that neither ends nor waits (100 000 nodes in a
call) stops the run, not the game: `problem` tells the node, its input when it is about one, and why, and it is logged. A
run stopped by an error starts nothing any more.

## Machines of states

The pins of a kind are the same for all its nodes, and a state has any number of transitions: they are arrows, each holding
the graph of its condition. A program declares the kinds of a machine (`BlueprintStates`) with the names of its types:

```
program:.addStates("flow", "flag", "number");
```

| Node | What it is |
|---|---|
| *Entry* | where the machine starts: a single transition leaves it, without a condition |
| *State* | its `name`, and a graph, what it does |
| *Any state* | what leaves it leaves every state |
| a transition | an arrow from a state to another one, its graph ending at *Take it*: whether it is taken (`if`), and its `order` among the others, the lowest first |

On the canvas, a transition is dragged from the handle in the title of a state to another state, or to an empty place to add
one; pressed, it is selected, its closest end being dragged to another state. A double click on a state or on an arrow opens
its graph, and the path at the top left corner goes back. A state removed goes away with its graph and its transitions, and a
copy keeps the ones between the states copied.

In the model, the nodes of every graph are in the same list, `within` telling the node whose graph each one is in (`nodesIn`,
`linksIn`), and a transition is a node having its two states, `from` and `to` (`addTransition`, `transitionsOf`). A kind says
the name of the graph its nodes hold (`inner`), and the graphs they can be in (`scopes`, none for any but a machine); one that
is `single` is put in its graph as it is made, and is missed when it is removed. `problems` tells an entry leading nowhere and
the states without a name or sharing one.

A `BlueprintMachine` takes a run from a state to another, the owner advancing it at each tick, between the update of the run
and the events of the tick:

```
let dmut machine = copy BlueprintMachine(alias run, plan);   // plan.isMachine
run:.update(seconds);
machine:.advance();
run:.start("tick");
```

- **The events** started and the signals received are those of the graph of the state it is in. *On enter* and *On leave* are
  started by the machine. What still waits in a state, a delay for one, is dropped as it is left, *On leave* being run up to
  the first node that waits.
- **The conditions** are read at each step, from the one after the state is entered: a transition is taken at most, the one
  of the lowest `order` among those that are true, then the first made. *Time in the state* gives the seconds since it was
  entered. A condition only reads values: what a signal says is kept in a variable by the graph of the state.
- **What a transition does.** A program whose transitions act (`addStates (…, acting-> true)`) has the event *On take* in
  their graphs, which then hold nodes of flow too: it is started once the state is left, and the next state is entered once its
  nodes are over, those that wait included. The behaviours do not have it, the flow of a game does (`doc/flow.md`).
- **Any state** does not lead to the state the machine is in, which would be entered again at each step.
- **The variables** are those of the run, shared by the states and the conditions. One read before it is set stops the
  machine, so the first state sets them as it is entered.

## Watching a run

A run given a `BlueprintTrace` (`run.trace = alias trace`) writes in it what it does: the nodes run and when
(`ranWithin`), and the last value of each output (`valueOf`); `waiting` tells the nodes that wait. Its `breaks` are the
nodes having a breakpoint: the run is held before one (`held`), what is started meanwhile waiting its turn, until `goOn`,
the next update going on from this node. A node that only gives values has no place in the order of the others, and holds
nothing. A run without a trace, as those of a game exported, keeps nothing.

## The logic of a node

Any node of a scene takes a blueprint of the kind `actor`, or `behaviour` (below): its property *Blueprint*, in the group *Logic* of the inspector,
names the `.blueprint` file (`blueprint: "res:/door.blueprint";` in the scene file). The game runs it from the first tick the
node is played until it leaves the scene, before the nodes are ticked (`SceneLogic`); the nodes sharing a file have a run and
variables each. In the editor, *New blueprint ▸ Actor logic* makes one, and it is run in Play from its saved file.

Its nodes (`actorProgram`) are the basic ones, and those made from the classes of the nodes, the ones of Balder and the
actors of the game, without more code:

| Member of a class | Nodes |
|---|---|
| a signal (`#[emits]`) | *On pressed*, an event, and *Wait for pressed*; `from` is the path of the node emitting it, empty for the node itself |
| a slot (`#[slot]`) | *Call open*, its parameters as inputs |
| a property (`#[export]`) | *Get Speed* and *Set Speed*, the angles in degrees |

- **Events**: *On begin*, *On tick*, and *On action pressed* and *released*, naming an input action of the project.
- **The node acted on** is the input `node`: the node of the blueprint when nothing is linked to it, or the one another node
  gives (*Find a node*, *This node*, a signal, a property holding a node).
- **A path** (`reach`, `arm/hand`) is looked for under the node first, then from the root of the scene.
- **What a blueprint does not hold** is left out: a list, a structure, collision layers, a parameter of another type than those
  of the properties. A slot taking one is not listed, a value of a signal has no pin.
- **A signal** is received at the tick after it is emitted, as by a slot.

A member the node does not have, a value its property refuses or a node gone from the scene stops the blueprint, the log
telling the node and why. A signal that cannot be listened to is a warning. Nodes missing after a member is renamed in the
code are told when the file is opened.

### Behaviours

A blueprint of the kind `behaviour` (*New blueprint ▸ Behaviour*) is a machine of states run for a node, set in the same
property: what a character does in each state, and what makes it go to another one. It has the same nodes, in the graphs of
its states, *On enter* taking the place of *On begin* (`behaviourProgram`). *Distance* gives the one between two nodes of the
scene, the node itself when nothing is linked. At each tick the signals and the actions are received, then the state changes,
then *On tick* is started in the state it is in. There are no behaviour trees yet.

In the editor the tab of the blueprint shows what it does while the scene is played, and its breakpoints pause the game
(`SceneLogic.setTraced`, `setBreaks` and `goOn`, see *The blueprints watched* in `doc/editor.md`).

## The states of an animation

A blueprint of the kind `animation` (*New blueprint ▸ Animation states*) is the state machine of a skinned mesh, named by its
property *State machine* (`machine: @states;` in the scene file). It is not run as the others: `MachineAsset` reads it and
builds an `AnimationStateMachine` with the clips of each mesh, found by their names, so that characters whose clips have the
same names share a file.

- **A state** ends at *Play*, given a *Clip*, or clips blended by one parameter (*Blend by a number*, each *Clip at a number*
  linked to its `clips`, which takes any number of links) or by two. `looping` and `speed` are those of the motion.
- **A transition** ends at *Take it*: `if`, its condition, on the parameters (*Number above*, *Number below*, *Flag on*,
  *Flag off*, *Triggered*, joined by *All of* and *Any of*); `played`, how much of the motion of the state left must be played,
  1 for the whole of it, 0 for no wait; `fade`, in seconds; and `order`. It needs a condition or a part played. Those of *Any
  state* are tried first, whatever their orders, and do not wait for a motion.

The game sets the parameters, a number never set being 0. The blends follow them at once: a speed that jumps is smoothed by
the game.

```
mesh:.setNumber("speed", speed);
mesh:.setFlag("grounded", grounded);
mesh:.setTrigger("jump");                               // until a transition takes it
mesh:.play("Attack", looping-> false, fade-> 0.1f);     // in the place of the machine
mesh:.playMachine(fade-> 0.1f);                         // back to its first state, with the same parameters
```

A blueprint sets them too, by the slots of the mesh: *Call animation-number*, *Call animation-flag* and *Call
animation-trigger*. A file that is not complete, or names a clip the mesh does not have, is told by the log, the mesh starting
with its clip (`startClip`).

## The surface of a material

A blueprint of the kind `material` gives the surface of the materials naming it. It has no order of execution, only values, and is
compiled in a shader rather than run: see *The graph of a material* in `doc/assets.md`.
