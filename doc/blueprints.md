# Running blueprints

A blueprint is drawn with a `BlueprintView` (see `doc/gui.md`) and run by the program with three classes of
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
