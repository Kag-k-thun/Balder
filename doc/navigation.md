# The navigation of a scene

Where a character can walk is told by a **navigation mesh**: the ground of the scene cut in rectangles, any two points of one
joined by a straight line. It is baked from the static bodies of the scene in the editor, kept in a `.nav` file, and read by
the game, which finds paths over it. The meshes of the zones of a world are baked apart, and joined while they are loaded.

The code lives in `balder::scene::navigation`, and the node in `balder::scene::node::node3D::nav_region`.

## The region

A `NavRegion3D` (*Add ▸ World ▸ Navigation*, `navigation` in a scene file) names the file of the mesh and who it is baked for
(`NavSettings`): the **radius** and the **height** of the character, the highest **step** it climbs, the steepest **slope** it
walks, the size of the **cells** the ground is cut in, and the area under which an **island** reached from nowhere is dropped.

```
node #… navigation "ground" {
    file: "res:/navigation/castle.nav";
    radius: 0.5;
}
```

Its place changes nothing, the mesh being in the coordinates of the world. A scene has one region, a zone of a world its own:
its mesh joins the graph of the scene when the node enters it and leaves with it. The zones share the size of their cells; a
region whose cells are not those of the others is left out, logged.

## Baking

**Bake**, in the inspector of a region, finds the ground again: nothing does it by itself when a body moves. The mesh is
drawn over the viewport while the region is selected. The scenes shown around the one edited (the *Zones* menu) tell where the
ground goes on past it: with a neighbour hidden, no opening to it is found.

```
target/bin/balder-editor --project path/to/game --bake-navigation  # bake every scene having a region, without a window
```

The command reads the neighbours of each zone from its world, and ends with an error when a mesh is not baked.

What is baked is what stops a character: the **static bodies**, the terrain among them. A mesh without a body, a trigger, a
kinematic or a dynamic body, a character, and the stand-in of a zone are left out. A plane has no end and is left out too.

1. `NavSolid` gives the triangles of the colliders. Those of the scene are *owned*; those around are not, and only tell where
   the ground goes on.
2. `NavColumns` cuts them in columns, one over each cell: the spans that are full, and whether their top is walked. What is too
   steep but no higher than a step over a ground walked in the same column is stepped on, as the bevel of a step.
3. `NavBaker` keeps the spans high enough under what is over them, links each to the ones beside it no higher than a step,
   leaves out those closer than the radius to a wall or to a drop, drops the small islands, and gathers the rest in rectangles
   (`NavRect`), with the sides they share (`NavLink`) and those opening on the ground around (`NavDoor`).

The cells are counted from the origin of the world, so that the doors of two meshes baked apart meet.

## Paths

`Scene::navigation` is the `NavGraph` of the regions in the scene:

```
let path = scene:.navigation().findPath(foe.position, player.position);
if path.whole { … } // else it stops as close to the player as the ground goes
```

A `NavPath` holds the corners of the way, the start and the end included, on the ground. `findPath` looks for the ground at most
`reach` metres (2 by default) from each end, goes from rectangle to rectangle by A*, then pulls the way tight around the
corners. A path to a place that cannot be reached looks at the whole ground reached before it is told: ask for it now and then,
not at each tick.

## Following a path

A `NavFollower` tells a character which way to go at each tick to reach a target that may move. It moves nothing: the game gives
the way a speed, and moves its character through its controller, which keeps it out of what the mesh does not know.

```
let feet = self.position - makeVec3(0.0f, self.shape.height / 2.0f, 0.0f);
let way  = self._follower:.steer(scene:.navigation(), feet, target, seconds);
self._fall = self:.moveAndSlide(makeVec3(way.x * speed, self._fall, way.z * speed), delta).y;
```

It looks for another path when the target moved, when it was pushed off its path, and at once when the ground changed, a zone
being loaded or released; `NavFollowing` tells how often, how close it stops (`stop`) and over how much it slows down (`slow`).
Without a whole path it goes as close to the target as the ground does, and tries again every `retry` seconds.

## Not done yet

- the links jumped or climbed, and the areas costing more than others;
- the paths found on another thread;
- the followers avoiding each other: only their colliders keep them apart;
- the bodies that move: a door closed does not cut a path.
