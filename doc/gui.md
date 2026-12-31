# The .gui and .style language

A `.gui` file says which widgets exist, what they say and how they behave. A `.style` file says how they look and
where they go. Both share one lexer and one grammar of values. This page describes the language as Balder reads it
today; [gui-v2.md](gui-v2.md) is the design it comes from.

The second half of the page, from [Widget types](#widget-types) on, is generated from the widget registry and the
property table by `gyllir run reference` in `tools/`, and a test fails when it no longer matches the code.

## Loading the files

```
self.gui:.loadStyleFile ("res:/config/app.style")?;
self.gui:.loadGUIFile ("res:/config/app.gui")?;
```

- `loadStyleFile` reads a sheet after the sheets it imports, decodes every rule against the widget types, registers
  the fonts of its `@font-face` blocks and computes the styles of the widgets already loaded again. A sheet refused
  adds no rule.
- `loadGUIFile` reads a `.gui` file and the files it imports, unfolds its [components](#components), checks every
  node against the widget types and every `on-…` attribute against the [slots](#signals) of the activity, then
  creates the widgets, connects their signals and makes the root the content of the manager. The sheets the
  components name with `@style` are loaded the first time a file names them.
- `loadComponents` reads only the components of a file and of those it imports, a file holding only components being
  a library of widgets, and `instantiate` creates an instance of a component from code (see
  [Instances written by code](#instances-written-by-code)).
- A path is qualified (`res:/`, `shaders:/`, …, relative to the project) or relative to the working directory.
- An error names the file, the line and the column, and says what was expected:
  `example/form/form.gui:5:32: unknown attribute 'len' of 'InputText' under 'LinearLayout'`.

### Hot reload

In a debug build, a file loaded with `watching-> true` is loaded again when it is saved, with the window running:

```
self.gui:.loadStyleFile ("res:/config/app.style", watching-> true)?;
self.gui:.loadGUIFile ("res:/config/app.gui", watching-> true)?;
self.gui:.reloaded ():.connect (self.box, &self:.onContentLoaded);
```

- The files a watched file imports are watched with it, and so are the `@style` sheets of the components of a watched
  `.gui` file. `loadComponents` takes `watching` too.
- A `.style` file saved runs the cascade again: the sheets of every file are added again in the order the files were
  loaded, so its rules keep their place, and the widgets are restyled and repainted where their style changed.
- A `.gui` file saved builds the content again, its components read again from their files, and emits `reloaded`
  once the new content is set. The widgets the activity found in the former content are disposed with it, and the
  instances it created by code are gone: the slot of `reloaded` finds them and creates them again, as after the first
  load.
- A file that cannot be read or decoded any more keeps its last good version: the error is logged, located in the
  file, and the window goes on with the sheets or the content it had until the file is saved again.
- The files are watched through inotify, a thread waiting for the writes in their directories, so a file saved through
  a temporary one renamed over it is seen as well. The changes run in the thread of the activity, from the slot
  emitter of the widget manager. A release build watches nothing, `watching` being ignored.

## Lexical rules

- Spaces and line breaks separate the tokens. Comments are `// to the end of the line` and `/* … */`.
- Identifiers are made of letters, digits, `_` and `-`: `min-content`, `on-click`, `FILE_MENU`.
- Strings use double quotes only, with the escapes `\"`, `\\`, `\n` and `\t`.
- Numbers need a leading digit (`0.5`, not `.5`) and may carry a unit, glued: `12`, `12px`, `40%`, `1fr`.

## The structure file

```
LinearLayout #DIALOG .dialog .dialog-message {
    Label #QUESTION .dialog-question "";
    LinearLayout .dialog-buttons {
        Box .dialog-fill;
        PushButton #NO .dialog-cancel "No" { on-click: no; }
        PushButton #YES .dialog-accept "Yes" { on-click: yes; }
    }
}
```

```
document  = { directive | component } [ node ] ;
directive = "@import" string ";" | "@style" string ";" ;
component = "@component" Type "(" [ param { "," param } ] ")" "{" node "}" ;
param     = "$" ident [ ":" values ] ;
node      = Type { "#" ident | "." ident } [ values ] ( ";" | "{" { member } "}" ) ;
member    = attribute | node | slot ;
attribute = ident ":" values ";" ;
slot      = "@slot" [ ident ] ";" ;                (* only inside a component *)
```

- **A node** is its type, then an optional id after `#`, then its classes after `.`, then an optional default value,
  then `;` or a block. Inside the block, `name: value;` is an attribute and anything starting with a type is a child.
- **The default value** sets the default attribute of the type: the text of a `Label`, a `PushButton`, a `MenuButton`
  or an `InputText`. Setting the same attribute in the block too is an error.
- **Ids are optional.** Only the widgets the code looks up need one. An anonymous widget adds no segment to a find
  path: `find ("BODY/NAME")` reaches `Label #NAME` through an unnamed `LinearLayout`. Two named widgets reachable by the
  same path are an error at load.
- **Attributes of the children** belong to the parent's type: `tab: "Form";` under a `TabLayout`,
  `cell: 1 0;` under a `GridLayout`, `capture-events: false;` under a `FloatingLayout`. A grid child without a `cell`
  takes the next free cell, row by row.
- **Every length is in the style.** Sizes, margins, directions, tracks and positions are style properties; the only
  size in a `.gui` file is the `resolution` a `Scene3D` renders at before being scaled to the widget.
- **The post-process chain of a `Scene3D`** is described by `post: taa, bloom, lut("res:/lut/film.png"), fxaa, invert(off);`:
  each effect is a kind registered in the post registry of the manager (`WidgetManager::getPostRegistry`, `taa`,
  `vignette`, `bloom`, `invert`, `lut` and `fxaa` in Balder, an application registering its own before loading the
  file), followed by its parameters, numbers and texts (the path of a LUT), `off` adding it disabled. The effects are
  added to the chain of the scene when the widget is attached (see `doc/render-graph.md`), the temporal anti-aliasing
  running first among the effects in HDR space wherever it is in the list.

### Components

A component is a group of widgets declared once and used like a widget type. An instance is written as any node,
with an id, classes, a default value, attributes and children.

```
@component FieldRow ($label, $max-length: 64, $only-numbers: false) {
    LinearLayout .field-row {
        Label .field $label;
        InputText #INPUT .input {
            max-length: $max-length;
            only-numbers: $only-numbers;
        }
    }
}

LinearLayout #FORM {
    FieldRow #NAME "Name";
    FieldRow #AGE "Age" { max-length: 3; only-numbers: true; }
}
```

- **Parameters** are `$name`, with an optional default after `:`. The default value of an instance sets the first
  parameter, and an attribute of the instance named like a parameter sets it. A parameter without a default is
  required. The value is substituted whole where the parameter is written, a tuple being spliced as a constant of a
  sheet, and checked against the kind of the attribute it lands in: a value of the wrong kind is an error where the
  value was given, in the instance or in the default of the parameter.
- **The instance is the root** of the component: the root takes the id of the instance (it keeps its own when the
  instance has none), and the classes of the instance after its own. The other attributes of the instance are those
  its parent gives its children, so `tab: "Form";` works on an instance under a `TabLayout`; an attribute of the root
  itself is not reachable from the instance.
- **The ids are scoped to the instance**: `find ("FORM/AGE/INPUT")` reaches the input of the second row, and two
  instances may use the same inner ids. An anonymous instance adds no segment, as an anonymous widget.
- **The style selects the root** by its type and by the name of the component: `FieldRow`, `LinearLayout.field-row`
  and `#AGE` all match it. A selector naming a component is checked against the type of its root, so the sheet has to
  be loaded after the `.gui` file declaring the component; the `@style` sheets of the components always are.
- **A cycle** between components is an error naming the chain: `component 'A' used in its own expansion: A -> B -> A`.
- **A code-backed component** takes as its root the widget type registered under its own name: in
  `@component Collapsible (…) { Collapsible .collapsible { … } }`, the root is the registered `Collapsible`, given its
  inner structure by the component.

#### Slots

`@slot;` marks where the children of an instance go, and `@slot tools;` receives the children that say `slot: tools;`,
the unnamed slot receiving the others.

```
@component Panel ($title) {
    LinearLayout .panel {
        LinearLayout #BAR .panel-bar { Label .panel-title $title; @slot tools; }
        LinearLayout #BODY .panel-body { @slot; }
    }
}

Panel #INSPECTOR "Inspector" {
    PushButton #PIN .tool "Pin" { slot: tools; }
    Label #SELECTION .info "Nothing selected yet.";
}
```

- **The widgets put in a slot are found under the instance**, not under the container of the slot:
  `find ("INSPECTOR/SELECTION")`, so the component can move its slots without breaking the paths of the code.
- A child naming a slot the component does not have, or given to a component without slots, is an error. The container
  of the slot still checks the children it receives.
- `@slot;` written in the block of an instance inside a component passes the children of that slot on, to the unnamed
  slot of the instance: they stay found under the outer instance.

#### Libraries

```
// res:/widgets/field-row.gui, a library of widgets
@style "field-row.style";

@component FieldRow ($label, $max-length: 64) { … }
```

```
// the application
@import "res:/widgets/field-row.gui";

LinearLayout #FORM {
    FieldRow #NAME "Name";
}
```

- `@import "file.gui";` brings in the components of another file, and those it imports itself. The path is relative to
  the importing file unless it is qualified or absolute. A file imported twice is read once; a file importing itself is
  an error naming the chain, and two components of the same name reaching a file from two files are an error.
- `@style "file.style";` gives the components of a file their default look. The sheet is loaded the first time a file
  names it, at the origin of the components: every sheet of the application wins over it, whatever the specificity of
  its selectors.

#### Instances written by code

```
self.gui:.loadComponents ("res:/widgets/field-row.gui")?;
self.gui:.instantiate ("FieldRow", "Phone", parent-> "BODY/FORM", id-> "PHONE", attributes-> "max-length: 20;")?;
```

`instantiate` creates an instance of a component of the files loaded after the children of the widget at `parent`,
the root of the interface when it is `""`, as if it were written there. The value is the text of the default value,
and `attributes` the block of the instance in the syntax of the `.gui` files. A path already taken, a parent that takes
no more children and an instance refused are errors.

#### Many changes at once

A change that can move the widgets around it (a text, a class, a widget shown or hidden) lays the whole interface out
again at once. Code writing many of them in a row, the fields of a panel refreshed each time a node moves, holds the
layout around them so the interface is laid out once, when the outermost hold is released, and only when a change
asked for it; a text set to the one it already has asks for nothing.

```
self.gui:.holdLayout ();
self:.writeFields ();
self.gui:.releaseLayout ();
```

### Signals

The code registers its handlers under names, the slots, and an `on-…` attribute says which slot a signal of the widget
calls. The loader checks and connects them, so no handler is connected by looking a widget up first.

```
over onStart (mut self) {
    self:.slot ("quit", &self:.onQuitClicked);                     // fn onQuitClicked (mut self, button: u8)
    self:.slot ("describe", &self:.onDescribe);                    // fn onDescribe (mut self, text: [c8], button: u8)
    self:.behavior ("form", copy FormBehavior (alias self.gui));   // its slots are form::submit, form::reset, …
    self.gui:.loadGUIFile ("res:/gui/gallery.gui")?;
}
```

```
PushButton #QUIT "Quit" { on-click: quit; }
PushButton "Label" { on-click: describe ("Label: a text in UTF-8"); }
PushButton "Submit" { on-click: form::submit; }
FieldRow #NAME "Name" { on-validate: form::name-set; }
```

- **The signals are registered by the widget types**, each with the type of its payload: every widget emits
  `on-click` with the mouse button (`u8`, the left one for a button pressed with the [keyboard](#keyboard)), `on-focus`
  and `on-blur` when it gains and loses the focus; the others are listed under [Widget types](#widget-types).
- **The slots are registered by the activity**: `Activity.slot (name, delegate)` records the types of the parameters
  of the delegate, which runs in the thread of the activity. The loader looks no slot up anywhere else.
- **A behavior groups slots under a name.** A class over `Behavior` tagged `#[behavior]` tags its slots `#[slot]`,
  private methods included, named by the tag or by the method in kebab case (`#[slot (name-> "submit")]` on
  `fn onSubmit (mut self, button: u8)`), and the activity mounts it with `Activity.behavior (name, behavior)`, which
  registers them; a dialog registers its own as it opens. A class over a behavior class has its slots, then its own. A
  slot name is then a path, `form::submit`, which is looked up only where it leads: `submit` does not find it.
  `Activity.slot ("view::reset", …)` registers a slot by its path, the behaviors missing on the way being created, and
  `Behavior.slot` a slot registered dynamically.
- **A slot takes the bound arguments, then the payload.** `describe ("Label: …")` binds constants of the
  [value grammar](#values) (strings, numbers, `true` and `false`) to the first parameters of the slot, and the signal
  gives the last one. A slot binding every parameter suits a signal without payload. A parameter of a type no value
  decodes to (a `vec2`) can only be given by a payload.
- **The connection is checked at load**, before any widget is created. A slot that does not exist, a slot whose
  parameters are not the bound arguments then the payload, and a bound argument of the wrong kind are errors naming
  the file, the line, the signal and the slot:
  `gallery.gui:12:30: the slot 'quit' takes (u8), the attribute 'on-validate' of 'InputText' gives ([c8])`.
- **`none` leaves a signal unconnected.** A component forwards a signal of an inner widget through a parameter
  defaulting to `none`: `@component FieldRow ($label, $on-validate: none)`, with `on-validate: $on-validate;` on its
  input, lets `FieldRow #AGE "Age" { on-validate: age-set; }` reach it. An error about the slot is reported at the
  instance.
- **The connections belong to the widgets**, dropped with them. `connect` stays available for the widgets created by
  code, and `instantiate` connects the `on-…` attributes of the instances it creates.

### Controls

```
CheckBox #SHADOWS "Shadows" { checked: true; on-toggle: toggled; }        // fn toggled (mut self, checked: bool)
RadioButton "Low" { group: "quality"; }
RadioButton "High" { group: "quality"; checked: true; }
Slider #VOLUME 40 { max: 100; step: 1; on-change: volume; }             // fn volume (mut self, value: f32)
SpinBox #COUNT 3 { min: 1; max: 12; decimals: 0; on-change: count; }
SpinBox #X 0 { prefix: "X"; decimals: 2; on-change: moved; }            // the letter of an axis before the value
InputText #FIND { on-edit: search; on-validate: found; }                // fn search (mut self, text: [c8])
ProgressBar #LEVEL 0.25 { max: 1; }
ColorPad #HUES "hues" { on-change: hue; }                               // fn hue (mut self, at: vec2), from 0 to 1
RadialGauge #CHARGE 0.4 { max: 1; start: -135; sweep: 270; }             // a dial open at the bottom, in degrees from the top
Dropdown #THEME "Dark", "Light" { selected: 0; on-change: theme; }      // fn theme (mut self, index: usize)
ListView #FILES { multiple: true; on-select: picked; on-activate: open; }  // fn picked (mut self, rows: [usize])
TreeView #FOLDERS { on-select: browsed; on-activate: reached; }         // fn browsed (mut self, nodes: [[usize]])
TableView #SONGS { multiple: true; on-select: listed; on-activate: play; }  // fn play (mut self, row: usize)
Collapsible #ADVANCED "Advanced" { expanded: false; on-toggle: folded;  // fn folded (mut self, expanded: bool)
    CheckBox "Vertical sync";
}
TabBar #DOCUMENTS { tabs: "main", "level_2"; on-select: shown; on-close: closing;  // fn closing (mut self, tab: usize)
                    on-move: moved; on-add: added; }                     // fn moved (mut self, m: TabMove)
Timeline #EVENTS { on-seek: at; on-move: moved; on-add: added; }           // fn moved (mut self, m: TimelineMove)
BlueprintView #GRAPH { on-edit: edited; on-select: shown; }               // fn shown (mut self, node: u32)
Separator;
Image "res:/images/logo.png";
```

- **A blueprint is edited on a canvas.** A `Blueprint` (`balder::blueprint`) is made of nodes whose kinds, pins and types
  come from a `BlueprintLibrary`: `addType` declares a type of pin and its colour, `flow` for the order the nodes run in,
  `editable` or `choices` for a value typed in the node, `convert` lets an output enter an input of another type, and
  `addKind` declares a node. The code gives the blueprint to a `BlueprintView` with `setBlueprint`; the canvas changes it
  and emits `on-edit`. `Blueprint.save` writes it in a `.blueprint` file, a toml, and `Blueprint::read` reads it back.
  A library made with a name is a kind of blueprints, which its files say: once it is given to `registerBlueprints`,
  `Blueprint::open` reads them with it, and the editor makes and edits them in a tab. The canvas undoes its own changes,
  unless `setHistory (false)` leaves that to the code, `changeOf` telling what a change did.
  `doc/blueprints.md` tells how a program runs them.
  What it makes (a shader, a script) is up to the code: `ordered` gives the nodes after those they read, `linksOf` and
  `valueOf` what enters an input, `problems` what is missing. `example/blueprint` writes a fragment shader that way.
  A link is dragged from a pin to another pin or to a box, `::hint` telling why a pin refuses it, and to an empty place to
  choose the node it goes to; a link in place is dragged by its closest end, or dropped on an empty place to be removed.
  A node may hold a graph of its own: the canvas shows one graph at a time, a double click or Enter opening the one of a node
  and the `::path` at the top left corner, or Page Up, going back. A library having the kinds of `BlueprintStates` draws
  machines of states, see *Machines of states* in `doc/blueprints.md`: a transition is an `::arrow` dragged from the handle
  of a state.
  While a program runs the blueprint, `setMarks` shows what it does: the nodes run a moment ago (`::node:ran`), those that
  wait (`:waiting`) and the one it is held at (`:held`), the links followed, the last value of each output on its links
  (`::value`), and the breakpoints (`::breakpoint`).
  The right and the middle buttons move the canvas, the wheel zooms, and a right click opens the palette. The fields are
  input texts of the classes `blueprint-edit` and `blueprint-search`.
- **A button writes its shortcut after its text.** The `shortcut` of a `PushButton` or a `MenuButton`
  (`PushButton .item "Save" { shortcut: "Ctrl+S"; }`), the keys doing what it does, is its part `::shortcut`, at the end
  of its content box and as wide as its text and its margins (a `margin-left` keeps it apart from the label), the
  `::label` taking the rest: the items of a menu, stretched to the widest one, line their shortcuts up on its right
  edge, `text-color` muting them. A button without a shortcut gives it no room; `setShortcut` changes it by code.
- **A toggle is checked by a click.** `CheckBox` and `RadioButton` draw a `::box` on the left of their `::label`,
  16 pixels when its style sets no size, and a `::mark` in the content box of the box, filling it unless sized. They
  are in the state `:checked` while checked, so `CheckBox:checked::mark` colours the mark. `on-toggle` gives the new
  state when the user changes it, not when `checked:` or the code sets it.
- **A radio button is only unchecked by another one.** A click checks it, and unchecks the radio buttons of the same
  `group` in the interface, which emit `on-toggle` with `false`. A radio button without a group is never unchecked by
  another one. The last radio button of a group attached checked stays checked.
- **A colour pad chooses a part of the colours painted in it**, told by `paint`: `shades` those of the hue of its colour,
  from white on the left to the hue on the right, down to black, `hues` a strip of them, `opacity` a strip of its colour
  from transparent to opaque, `swatch` its colour alone, which emits `on-click`. Its `::thumb` is dragged over its
  `::area`, `on-change` giving where it is from the top left corner. `setColor` and `setPoint` set the colour and the
  thumb, `setThumbColor` what fills it.
- **A slider, a spin box and a progress bar show a value between `min` and `max`** (0 and 100 by default), a whole
  number of `step` from `min` (any value without one, 1 for a spin box; `snaps: false` lets a spin box take any value,
  its step only moving it), the value given by any attribute order. A
  slider drags its `::thumb` along its `::track`, the part under the value being its `::fill`; its style property
  `direction` lays it along a row (the lowest value on the left) or a column (the lowest value at the bottom). The wheel
  moves a slider by a step, a hundredth of the range without one, and a spin box only while it has the focus, the
  wheel over a spin box without it scrolling the layout around it. A spin box reads the text typed when it
  loses the focus, and writes the value again with its `decimals`; its arrows are `::up` and `::down`, in the states
  `:hover` and `:pressed`. `on-change` gives the value the user chose. Its `prefix` (`setPrefix` by code) is a text
  written at the left of its padding box, its part `::prefix`, as wide as the `width` of the part or as its text when
  the part sets none (`SpinBox::prefix { width: 16; text-color: #e06c75; }`); the value is laid out between the prefix
  and the arrows. A spin box without a prefix gives it no room.
- **An input text tells each edit and its validation.** `on-edit` gives the text after each change the user makes to
  it (a key typed, a deletion, a paste, a cut), not when `text:` or `setText` sets it, nor when a change leaves it as it
  was; `on-validate` gives the text when Enter or Escape is pressed or the input loses the focus.
- **A label cuts a line too wide before an ellipsis** when its style sets `text-overflow: ellipsis` (inherited, `clip`
  by default): a text of one line, not wrapped (`text-wrap: nowrap`), wider than the content box of the label keeps the
  graphemes that fit with `…` after them, a space before the cut left out (`Inner…`, not `Inner …`), the ellipsis
  alone when no grapheme fits. The text of the label is kept whole (`getText`), only its drawing is cut; a wrapped
  text, or one of several lines, is clipped.
- **A dropdown opens its list in its menu layout**, as a menu button its popup, so it works only inside a `MenuLayout`
  (an [overlay](#dialogs-and-overlays) being one, its dropdowns and menu buttons open over it).
  The list is its `::popup`, at least as wide as the dropdown, its items its `::item` in the states `:hover` and
  `:selected`. It opens under the dropdown, or above it when its items do not fit under it and there is more room above,
  at most as high as the room on that side and as the `max-height` of `::popup`. Higher items are scrolled with the
  wheel or the `::scrollbar` (8 pixels wide unless its style sets a width), shown only then, in the states `:hover`
  under the cursor and `:pressed` while dragged. The selected item is scrolled to when the list opens. `on-change` gives
  the index of the item the user selected.
- **A click on a button of an open menu closes the menus, a toggle keeps them open.** A `PushButton` or an `IconButton`
  in a menu is an item: its action done, every menu closes (`Widget.closesMenuOnClick`). A `CheckBox` or a
  `RadioButton` switches a state in place, so its menu stays open and several of its toggles are switched at once; a
  `MenuButton` opens a menu and keeps the menus open too. Another widget opens the menu of a menu button by
  `MenuButton.open`, as a click on the button would (the ⋮ beside the camera chip of the editor).
- **A list view shows the items of a model given by the code**, a .gui having no loops: `setModel` takes a class over
  `ListModel`, whose `len` and `text (index)` the list reads on demand (`TextListModel` holds a list of texts), and a
  model whose items change calls `changed`, the lists showing it reading it again. Only the rows shown exist, recycled
  as the list scrolls, so a million items cost no more than a dozen. The rows are its `::row`, all of the height of a
  single line of their style, in the states `:hover` under the cursor, `:selected`, and `:current` for the row the keys
  move from (`ListView:focus::row:current` rings it while the list has the focus). Rows higher than the list are
  scrolled with the wheel, three rows a notch, or the `::scrollbar` (10 pixels wide unless its style sets a width, twice
  as long as wide at least), shown only then, in the states `:hover` and `:pressed`. It is drawn in the right padding,
  as the scrollbar of a linear layout, the rows narrowing by what the padding does not leave it. A click selects a row
  alone. With `multiple: true`, Ctrl (or Command) toggles the row clicked, Shift selects the rows from the one clicked
  last without Shift, and Ctrl-Shift adds them. `on-select` gives the selected rows in increasing order when the user
  changes them; `setSelected`, `clearSelection` and a model that changes do not emit it. `on-activate` gives the current
  row when Enter is pressed on it, or the row double clicked (`fn open (mut self, row: usize)`). A list fits in any
  height, its min-content being 0, as a linear layout that scrolls: a list in a layout that shrinks its children needs a
  `min-height`.
- **A tree view shows the nodes of a model as rows**, a node expanded showing its children under it. A node is named by
  its path, the index of each of its ancestors among the children of the one before then its own, `[]` being the root,
  never shown, whose children are the first level. `setModel` takes a class over `TreeModel`, whose `len (node)` (the
  number of children) and `text (node)` the tree reads on demand, for the root and the nodes expanded and for the rows
  shown only (`TextTreeModel` holds `TreeItem`s, a text and its children). Every node starts collapsed; `expandNode`
  expands a node and its ancestors, `collapseNode` collapses it, forgetting the nodes expanded under it. The rows,
  recycled as in a list view, are its `::row` in the same states, a node having children being preceded by its
  `::marker`, ▸ collapsed and ▾ in the state `:expanded`, in the states of its row as well; a marker whose style has an
  `image` (a chevron, another one under `::marker:expanded`) draws it in place of the glyph, `image-fill: false` fitting
  it in the box of the marker and `image-color` tinting it. A level indents the rows by the style property `indent` of
  the tree (`indent: 14;`), the width of the margin box of the marker when it is not set, and the leaves keep the room
  of a marker, so that they line up with the text of their siblings having children. A click on the marker, or a double
  click on the row, expands or collapses the node; the rows are selected as in a list view, the rows under a node
  collapsed being unselected. `on-select` gives the paths of the selected nodes in the order of the rows, `on-activate`
  the path of the current node when Enter is pressed on it, or of a leaf double clicked
  (`fn reached (mut self, node: [usize])`).
- **A tree view `draggable: true` drags its selected rows**, once the cursor pressing one of them moves a few pixels
  (a click on a row among several selected selects it alone at its release only, so that they can be dragged
  together). The nodes under another node selected follow it. Over a row, the top quarter drops before its node, the
  bottom quarter after it (before its first child when it is expanded), shown by the `::drop` line, indented at the
  level they would go to and as high as its style sets, and the middle drops under its node, the row taking the state
  `:drop`; below the rows they go after the last node of the first level, and under one of the nodes dragged nowhere.
  A node collapsed hovered a moment expands, the rows scroll while the cursor is in their top or their bottom row, and
  Escape cancels the drag. `on-drop` gives a `TreeDrop`: the paths of the nodes dragged, the path of the parent they
  go under, their place among its children (the paths and the place counted before the drop), whether they were
  dropped on the row of the parent, and the modifiers held; the model decides what the drop does
  (`fn dropped (mut self, drop: TreeDrop)`).
- **A tree view `drag-out: true` drags its selected rows out of it**, onto another widget (the files of a project into
  a scene). Each move of the cursor emits `on-drag-out` with a `TreeDrag`: the nodes dragged, the cursor in the layout
  pixels of the window, whether it is out of the tree, and whether the drag ended, released or cancelled (Escape, the
  focus lost: never out of the tree then); the receiver marks the place under the cursor while it is out, and takes the
  nodes released there. While they are dragged, the icon of the first of them (`TreeModel::icon`) follows the cursor,
  drawn over the other widgets in the part `::ghost`, and the cursor is a hand. A tree both `draggable` and `drag-out`
  drops its rows inside it as well. A widget receiving the
  drag of something else over a tree finds the node under the cursor (`nodeAt`) and marks its row in the state `:drop`
  (`showDropOn`).
- **The rows of a tree view are marked, edited and right clicked.** The model marks the nodes to tell apart
  (`TreeModel::marked`, the file opened...), their rows, markers and icons taking the state `:marked`. A right click on
  a row selects it alone, unless it is selected, then emits `on-context` with its path (`[]` below the rows), the
  application opening its menu (`MenuButton::openMenuAt`). `editNode` edits the text of a row in place, in an
  `InputText` of the class `tree-edit` over its text, focused, a part of the text selected (`InputText::selectText`, a
  name without its extension): Enter or a click elsewhere emits `on-edit` with a `TreeEdit` (the node and the text
  typed), Escape cancels it. The keys the tree does not use (F2, Delete...) are emitted by `keyPressed`.
- **A `FileTreeModel` shows the files of a directory** and of the directories under it: the directories first, then the
  files, each by name, the entries starting with a dot left out. It reads the whole tree (`setRoot`, `reload` once the
  files change, `FileWatcher::watchTree` telling when), keeps the files of some extensions (`setKinds`) and the names
  holding a text (`setFilter`, a directory kept while it holds one, or while its own name holds the text), marks a file
  (`setMarked`) and gives the entries the icons a function tells (`setIconOf`). Its nodes change with the files and the
  filters: the application keeps the absolute paths of the entries (`fileAt`) and finds their nodes again (`nodeOf`).
- **A table view shows the rows of a model in columns**, under their headers. `setModel` takes a class over
  `TableModel`, whose `len`, `columns`, `header (column)` and `text (row, column)` the table reads on demand, for the
  rows shown only (`TextTableModel` holds the headers and the texts of the cells). The headers are its `::header`, in
  the states `:hover` and `:ascending` or `:descending` for the column the rows are sorted by, whose header is followed
  by ▲ or ▼. The rows are its `::row`, in the states of a list view, and their cells its `::cell`, in the states of
  their row. A click on a header sorts the rows by its column, in increasing order then, on a second click, in
  decreasing order, the selection moving with its rows; `sortBy` and `clearSort` do it by code. The rows equal keep
  their order, and the cells are compared by `compare (a, b, column)`, their texts as people read them unless the model
  knows better: case left aside and the numbers by their value, "Row 9" before "Row 10". The columns share the width of
  the table until a column is resized by dragging the right edge of its header (the cursor showing it) or
  `setColumnWidths` sets them, their widths being kept from then on. Rows wider than the table scroll horizontally with
  Shift and the wheel, or a second `::scrollbar` in the bottom padding, as thick as its `height`. `on-select` gives the
  selected rows of the model in increasing order, whatever their order in the table, and `on-activate` the row of the
  model Enter is pressed on, or the row double clicked.
- **A collapsible is a section folded under its header**: its `title` follows the marker, ▾ while it is expanded and
  ▸ while it is collapsed, on a single line spanning its content box, the part `::header` (and `::marker`) in the states
  `:hover` and `:pressed`; the collapsible is in the state `:expanded` while it is expanded (`expanded: true` by
  default), so `Collapsible:expanded::header` styles an open section. The marker draws its background and its border,
  and an `image` in place of its glyph, as the marker of a tree view (`Collapsible:expanded::marker` naming the image of
  an open section); a seam between stacked sections is a border on top of the header (`border-width: 1 0 0 0;`). Its
  children are laid out under the header in a column, each as high as its content and an auto width stretched to it,
  and are out of the layout while it is collapsed, a collapsible being as high as its header then. A click released on
  the header expands or collapses it, as do Enter and Space while it has the focus, Right expanding it and Left
  collapsing it; `on-toggle` gives true iif the user expanded it, not when `expanded:` or `setExpanded` does. Sections
  taller than their panel go in a linear layout that scrolls (`overflow: scroll`), whose min-content is 0 so it never
  grows its ancestors.
- **A tab bar is a row of tabs** naming documents, one of them selected, which it does not show: the code adds, removes,
  moves, renames, marks and selects the tabs (`addTab`, `removeTab`, `moveTab`, `setTitle`, `setUnsaved`, `select`)
  without a signal, and the user asks. A press of the left button on a tab selects it, `on-select` giving its index; a
  click released on the cross of a tab, or of the middle button on a tab, asks to close it, `on-close` giving its index,
  the tab staying until the code removes it (after asking about its unsaved changes); a tab dragged moves past a
  neighbour as the middle of the tab passes the middle of the neighbour, `on-move` giving each move (`TabMove`, its
  `from` and its `to`), Escape ending the drag; a click released on the + after the tabs asks for a new one, `on-add`.
  Removing the tab selected selects the one taking its place, or the one before it when it was the last. The tabs are
  its `::tab`, each as wide as its content and as high as the bar, in the states `:hover`, `:pressed`, `:selected`,
  `:unsaved` and `:dragged`; in a tab, the title follows the `::icon` (drawn when its style has an `image`), then come
  the `::dot` of a tab unsaved and the `::close`, drawn on the tab selected and on the tab hovered, its room kept on the
  others (`closable: false` gives it none). The three parts take the states of their tab, but `::close`, in `:hover` and
  `:pressed` of its own and `:selected`. The `::add` follows the tabs (`addable: false` leaves it out), in `:hover` and
  `:pressed`. The cross writes × and the + writes +, unless their style has an `image` (`engine:/images/ui/close.svg`,
  `engine:/images/ui/plus.svg`), drawn in place of the glyph. The bar is as wide as its tabs at most and has no
  min-content width, the tabs past its end being cut. `tabs:` gives it its first tabs, the first one selected.
- **A separator is a rule** a pixel thick across its `direction`, a row (horizontal) by default, drawn with its
  background colour. An auto size stretches it along the layout it is in.
- **An image shows a picture** as the background image of its inline style, so that `image-fill`, `image-keep-ratio`
  and `image-color` apply to it. Sized to its content it is as wide as the picture and as high as the picture scaled
  to its width; its min-content width is 0.

### Keyboard

```
LinearLayout #FORM {
    InputText #NAME;                                    // the order of the tree
    InputText #CODE { tab-index: 1; }                   // focused before the widgets of the index 0
    PushButton #HELP "?" { tab-index: -1; }             // never focused by Tab, clicked all the same
    PushButton #SUBMIT "Submit" { on-click: submit; }   // Enter and Space emit on-click with the left button
}
```

- **Tab moves the focus** to the next widget taking it from the keyboard, Shift-Tab to the previous one, wrapping
  around: the input texts and the spin boxes, the push buttons, menu buttons, check boxes, radio buttons and dropdowns,
  the sliders, the colour pads, the list, tree and table views, and the tab layouts, whose headers come before the content of their
  selected tab. The widgets not drawn (`display: none`, the content of a tab not selected) are left out. Without a focused widget, Tab moves on from the
  widget clicked or focused last.
- **`tab-index` changes the order**, an attribute of every widget: the widgets of a positive index come first, by
  increasing index, then those of the index 0, the default one, in the order of the tree. Tab never focuses a widget of
  a negative index, which a click still focuses. It does not make a widget that takes no focus focusable.
- **The focused widget uses a key first**, the manager using Tab, Shift-Tab, Escape, Up and Down only when it did not:

  | Widget | Keys |
  |---|---|
  | `PushButton` | Enter and Space emit `on-click` with the left button |
  | `CheckBox`, `RadioButton` | Enter and Space check as a click does; the arrows check the radio button of the group before (Up, Left) or after (Down, Right) the focused one, wrapping around, the focus following |
  | `MenuButton` | Enter and Space open its menu, the focus moving to the first widget of the menu |
  | `Dropdown` | Up and Down select the item before or after the selected one, emitting `on-change`; Enter and Space open the list, which takes the focus: Up, Down, Home and End move the item under the keyboard, Enter and Space select it |
  | `ListView` | Up and Down move the current row by a row, Page Up and Page Down by the rows shown, Home and End to the first and the last row, selecting it alone; in a multiple list Shift selects the rows from the one clicked last instead, and Ctrl moves without selecting; Space selects the current row, Ctrl-Space toggles it, Ctrl-A selects every row of a multiple list. The current row is scrolled to, and `on-select` is emitted when the selection changes; Enter emits `on-activate` with the current row |
  | `TreeView` | the keys of a list view; Right expands the current node, or moves to its first child when it is expanded, and Left collapses it, or moves to its parent when it is collapsed |
  | `TableView` | the keys of a list view, over the rows in the order they are shown |
  | `Slider` | the arrows move the value by a step, up for Up and Right; Page Up and Page Down by ten steps; Home and End to `min` and `max` |
  | `ColorPad` | the arrows move the thumb by a hundredth of the colours, by a tenth with Shift |
  | `SpinBox` | Up and Down move the value by a step, Page Up and Page Down by ten steps, from the number typed; Left and Right move the caret |
  | `Timeline` | Left and Right move the cursor by a hundredth of a second, Home and End to the start and the end, emitting `on-seek`; Delete and Backspace emit `on-remove` with the item selected; Escape takes the item dragged back where it was |
  | `BlueprintView` | Delete and Backspace remove the link or the nodes selected; Ctrl-Z undoes, Ctrl-Y and Ctrl-Shift-Z redo; Ctrl-C, Ctrl-X, Ctrl-V and Ctrl-D copy, cut, paste and duplicate the nodes, Ctrl-A selects them all; Home shows the whole graph; Enter opens the graph held by the node selected, Page Up goes back out of it; Escape gives a drag up |
  | `TabLayout` | Left and Right select the tab before or after the selected one, wrapping around; Home and End the first and the last one |
  | `InputText` | the keys of the text; Enter and Escape validate it, the focus leaving the input |

- **A group of radio buttons is a single stop**: Tab focuses its checked radio button only, every one of them when none
  is checked.
- **An open menu keeps the focus**: Tab, Shift-Tab, Up and Down move it among the widgets of the menu opened last (the
  list of a dropdown is one), and Escape closes that menu, the focus going back to the widget that opened it.
- **An overlay keeps the focus too**: Tab and Shift-Tab move it among the widgets of the top
  [overlay](#dialogs-and-overlays), and Escape, when no menu is open in it, dismisses it. Without an overlay, an Escape
  nothing uses emits `WidgetManager.escaped`, which closes the window of a dialog.
- **The focused widget is in the state `:focus`**, which the sheets style as a focus ring, a shadow moving nothing:
  `PushButton.submit:focus { shadow: 0 0 0 2 #388bfd; }`, `CheckBox:focus::box { border-color: #388bfd; }`. A linear
  layout that scrolls shows the widget given the focus.
- **A widget type of the application** takes the focus from the keyboard by overriding `isFocusableByKeyboard`, and
  uses keys by overriding `onKeyPressed (key, mods)`, returning true when it used the key. A layout keeping the focus in
  a child overrides `getFocusTrap` and `dismissFocusTrap`, and a layout that scrolls `reveal`.

### Dialogs and overlays

```
fn onClearClicked (mut self, button: u8) {
    let dmut d = copy ConfirmDialog ("Clear every field of the form?", accept-> "Clear");
    d:.answered ():.connect (self.box, &self:.onClearAnswered);    // fn onClearAnswered (mut self, accepted: bool)
    d:.open (DialogMode::OVERLAY, alias self.gui)?;                 // or DialogMode::WINDOW
}
```

- **A dialog asks something and emits the answer**, it never waits for it: `open` returns at once, and the signal
  `answered` of the dialog runs the slots connected to it in the thread of their activity once the user answers. A
  dialog answers once, closing before it emits. Closing its window, pressing Escape or its cancelling button dismisses
  it, which answers it as cancelled.
- **`DialogMode::OVERLAY` shows it over the interface of the caller**: the manager opens an `Overlay`, a backdrop filling
  the window with the dialog centred over it at the size of its content, fitted in it. The content and the overlays
  under it keep being drawn and ticked but receive nothing: the top overlay takes the mouse, a click on the backdrop
  goes to no widget, and Tab moves the focus among its widgets. The slots of the dialog run in the thread of the
  caller. `WidgetManager.openOverlay (widget)` and `closeOverlay (overlay)` open and close one for any widget, and its
  `on-dismiss` is emitted by Escape. An overlay is the content of a `MenuLayout` of its own, the lists of its dropdowns
  and the popups of its menu buttons opening over it.
- **`DialogMode::WINDOW` shows it in a window of its own**, opened by the application with the configuration of the
  dialog (`res:/dialog/*.toml`), its title given to the dialog (`title->`); the other windows keep their input. Its
  slots run in the thread of that window, its answer in the thread of the caller as well.
- **The dialogs of Balder**, in `balder::interface::dialog`:

  | Dialog | Answers |
  |---|---|
  | `MessageDialog (message, yes-> "Save", no-> "Discard", cancel-> "Cancel")` | a question answered by its yes and no buttons (Yes and No by default), and by a cancelling button when it is given a text: `MessageDialogStatus::YES`, `NO`, or `CANCEL` when cancelled or dismissed |
  | `ConfirmDialog (question, accept-> "Clear", cancel-> "Cancel")` | an action confirmed by the button named after it, Enter accepting it: `true`, or `false` when cancelled |
  | `FileDialog (FileDialogMode::OPEN, directory-> "res", filters-> copy ["png"])` | the absolute path of a file to open, of a file to save (`SAVE`, `name->` proposing one) or of a directory (`DIRECTORY`), or `none` when cancelled |
  | `ColorDialog (color-> c)` | a colour (`vec4`, its channels from 0 to 1) chosen in the square of the shades of a hue and in the strips of the hues and of the opacities, or by its channels, its hue, saturation and value, or its code typed as in a sheet (`#3380e6`, `steelblue / 50%`), next to the twelve chosen last, or `none` when cancelled |

- **A file dialog browses the directories in a table**, the directories first: a double click or Enter on a directory
  enters it, on a file chooses it; Up goes to the parent, and the path typed above the table goes to that directory.
  The name typed under the table is read from the directory shown, `..` going up, an absolute path as it is: a
  directory is entered, a file to open must exist, a file to save must be in a directory that exists. The filters keep
  the files of their extensions, whatever the case, and the check box shows the entries whose name starts with a dot.
- **A dialog of the application** derives from `Dialog`, a `Behavior` registering the slots its `.gui` file names, and
  gives its constructor that file and the configuration of its window. It fills its widgets in `onShow`, finding them
  by `find` from its root, implements `dismiss`, and calls `close` before emitting its own signal.
- **The look of the dialogs** is `res:/dialog/dialog.style`, which their `.gui` files load at the origin of the
  components (`@style`): every sheet of the application wins over it. Their widgets have classes of their own
  (`.dialog`, `.dialog-question`, `.dialog-accept`, `.dialog-cancel`, `.dialog-entries`, …), so that the rules of the
  application select them by these names only, and `Overlay { background-color: … }` sets the backdrop.

### Tooltips

```
PushButton #COMPILE "Compile" { on-click: compile; tooltip: "Build the library of the game"; tooltip-shortcut: "Ctrl+R"; }
```

```
Tooltip { background-color: #202328; radius: 4; padding: 4 8; max-width: 320; text-wrap: wrap; delay: 500ms; }
Tooltip::shortcut { text-color: #9aa3ab; margin-left: 16; }
```

- **Any widget can carry a tooltip**: the text of `tooltip`, and the shortcut of `tooltip-shortcut`, shown muted on its
  right; `w:.setTooltip ("Build the library of the game", shortcut-> "Ctrl+R")` sets both from code, `""` removing it,
  and the tooltip shown takes the change at once. A widget without one shows the tooltip of its nearest ancestor that
  has one.
- **It is shown once the cursor rests on the widget for the delay**, the property `delay` of the rules selecting
  `Tooltip` (half a second when none sets it). Within half a second of a tooltip hidden by the cursor leaving its
  widget, the tooltip of the next widget is shown at once, so that the cursor moving along a toolbar reads its buttons
  one after the other. The delay is counted by the ticks of the interface, which only asks for a frame when the
  tooltip appears: an idle interface stays idle while it waits.
- **It is hidden** when the cursor leaves the widget, leaves the window, when a button of the mouse, the wheel or a
  key is pressed, and when an overlay opens or closes. After a press, it is not shown again until the cursor enters
  another widget.
- **It is drawn over everything**: the manager shows it in a layer of its own laid out after the overlays, over the
  content, the popups of the menus and the dropdowns, and the dialogs, and the layer never takes the mouse. The
  tooltip is placed under the cursor, where it was when the delay ended, above it when there is no room under it,
  moved back inside the window past its right side, and stays there until the cursor leaves the widget.
- **Its look is the type `Tooltip`**, its text the part `::label` and its shortcut the part `::shortcut`, which is
  never wrapped and is set apart from the text by its margin. `engine:/tooltip/tooltip.style`, loaded with the
  first tooltip at the origin of the components, gives it a look every sheet of the application wins over. A
  `Tooltip "Save" { shortcut: "Ctrl+S"; }` written in a .gui file is laid out by its parent as any widget, to show the
  look in a gallery.

### Picking and selecting in a Scene3D

```
Scene3D #scene { resolution: 1280 720; editable: true;
    ScenePicker #picker { selectable: true; }
}
```

```
if let Ok (dmut p : &ScenePicker) = self.gui:.find ("scene/picker") {
    p:.picked ():.connect (self.box, &self:.onPicked);     // fn onPicked (mut self, instance: (&VisualInstance3D)?)
    p:.hovered ():.connect (self.box, &self:.onHovered);   // fn onHovered (mut self, instance: (&VisualInstance3D)?)
}

if let Ok (dmut scene : &EditableScene) = alias scene3D:.getScene () {
    let dmut selection = alias scene.selection;
    selection:.changed ():.connect (self.box, &self:.onSelectionChanged);   // read scene.selection.nodes there
}
```

- **A `Scene3D` takes no input of its own**: its child, optional, is an overlay covering it and taking the mouse over
  it. A `ScenePicker` is the overlay picking the instances under the cursor; a scene without one (a game, a preview)
  picks nothing. Any widget can be the overlay, a `SceneOverlay` being bound to the scene it covers (`getScene`,
  `renderPixel`, `pickUnder`).
- **A left click on a `ScenePicker` emits `picked`** with the visual instance the camera sees first under the cursor,
  or `none` when it sees none there. **`hovered`** is emitted when the instance under the cursor changes, `none` when
  the cursor leaves the instances or the picker; the instance under the cursor is looked for at each move only once
  `hovered` was asked for. Both are connected by code: a payload that may be `none` has no type a slot of a `.gui` file
  can name yet.
- **Only an editable scene selects**: `editable: true` makes the `Scene3D` render an `EditableScene`, the `Scene` that
  owns a selection; a plain `Scene` (the default, a game, a preview) renders what it is given and selects nothing.
- **`selectable: true` makes a left click select**: the instance clicked alone, Ctrl (or Command) toggling it, and a
  click on no instance clearing the selection (a Ctrl click on none leaving it). A click on a mesh drawing a part of a
  `MeshInstance3D` selects the mesh node, the node placing and scaling its parts (`selectedOnClick`); `picked` and
  `hovered` still give the mesh. The selection is the `Selection` of the editable scene, `scene.selection`, holding
  `Node3D`s in the order they were selected; the code selects through it too (`select`, `add`, `toggle`, `remove`,
  `clear`). Its `changed` signal is emitted at each change, and a node removed from the scene leaves it.
- **The selected instances are outlined**, with the visual instances under the selected nodes (the meshes drawing the parts of a mesh node):
  the editable scene gives them to `Scene.outline (instances)`, and the composition draws `scene.outlineColor` around
  their pixels, `scene.outlineWidth` pixels of the render resolution
  wide (3 by default, up to 6, 0 for none). The outline is an edge detect on a bit of the material word of the
  g-buffer, with no extra geometry pass; it is drawn where the selected surface is in front, so the objects in front
  of a selected one cut its outline, and the objects standing on a selected ground are not outlined.
- **The cursor is mapped to the resolution the scene renders at**: the image is drawn over the square of the larger side
  of the widget, centred on it, so `Scene3DLayout.renderPixel (cursor)` gives the pixel of the image under a position
  of the window, from its top left corner, `none` off the image. `Scene.pick (pixel)` picks from a pixel, and
  `Scene.rayThroughPixel (pixel)` gives the ray the camera sees through it, from the first depth drawn to its far
  plane: Vulkan draws from a depth of 0, the near plane of an orthographic camera (`ortho` writes its depths in
  [0, 1]) and twice the near plane of a perspective one (`perspective` maps its near plane to -1, the depths before 0
  clipped).
- **The instances are told apart by their triangles**: the ray goes down the hierarchy of the world boxes the culling
  uses, the closest box first, and each instance whose box it enters tells where the ray hits it
  (`VisualInstance3D.raycast (ray)`); the closest hit gives the instance, and the boxes entered past it are skipped. A
  mesh brings the ray to its local space and tests the triangles of its full mesh, whatever the level drawn, through a
  hierarchy of their boxes built at its first pick; an instance with no surface of its own is hit where the ray enters
  its box. So an instance around the camera (a room seen from inside) is picked where its walls are seen, behind what it
  contains, and a ray through the empty corner of a box picks what is behind. A `MeshGeometry` keeps the positions and
  the indices of its full mesh once its vertices are released only when its scene picks (`scene.keepsTriangles`): an
  `EditableScene` and the scene of a `Scene3D` with an overlay do, any other scene releases them with the vertices, its
  meshes then told apart by their world boxes. Code picking in a scene without overlay sets `keepsTriangles` before the
  meshes enter it. The rays and their tests are in `balder::math::bounds`: `Ray` (`transformed (m)` to change its
  space), `Aabb.intersect (ray)`, the slab test, `Triangle.intersect (ray)`, the test of Möller and Trumbore,
  `Bvh.raycast (ray, hit)`, the leaf whose content the ray hits first, giving a `RayHit`, and `TriangleBvh`, the
  triangles of a mesh.

### Icons of the nodes without geometry

```
Scene3D #scene { resolution: 1280 720; editable: true;
    ScenePicker #picker { selectable: true; icons: true; }
}
```

```
picker.showsIcons = false;                       // hides them all, true shows them again
picker.showsColliders = false;                   // hides the colliders of the bodies, the icons still shown
```

- **`icons: true` draws the nodes without geometry as icons**: the lights, the cameras, the empties, the markers, the
  paths and their points, and the volumes, which have no
  surface to click, get a glyph on a dark disc at their origin, at the same size on screen wherever they are, drawn
  over the image (never by the rendering of the scene). The picker spawns a `NodeIcons` under the root of the scene
  (named `__icons__`) while they are shown, and disposes it when they are hidden (`showsIcons`); a `SceneGizmo` takes
  the attribute too.
- **The icon comes from the class of the node**: `Node3D.editorIcon ()` gives a `NodeIcon`, the shapes of a glyph in
  the square from (-1, -1) to (1, 1), `none` for a node seen by its geometry. `Empty3D`, `Light` (a sun, a bulb or a
  lamp, by its type), `Camera`, `Marker3D` (a cross, a figure, a flag or a ring about a dot, by its purpose), `Path3D`,
  `PathPoint3D`, `Volume3D`, and `PhysicsBody3D` and `CharacterBody3D` without a visual instance under them override
  it, and so does any class of nodes without geometry that wants one (`NodeIcon::sun ()`, `bulb ()`, `spot ()`,
  `camera ()`, `empty ()`, `marker ()`, `spawnPoint ()`, `waypoint ()`, `socket ()`, `path ()`, `pathPoint ()`,
  `volume ()`, `body ()`, `character ()`, or shapes of its own). `NodeIcon.size` scales the disc, the glyph
  and the distance the icon is picked within: the points of a path, many and close, are 0.55 of the others. The nodes
  of the tools (named `__…__`, and those under them) and the camera the scene is seen through have none.
- **A click on an icon selects its node before the instances**: an icon covers what is behind it, so a left click within
  14 texels of its centre (times its size) selects its node as a click on an instance does (Ctrl toggling it), the icon closest to the eye
  winning, as it is drawn over the others; `picked` emits `none` then. The icon under the cursor is drawn in white, and
  the icons of the nodes selected in orange, ringed. A node selected by its icon is dragged by a gizmo as any other.
- **A selected node shows its shape**: `Node3D.editorGuides (size)` gives lines in world space (`NodeGuide`), drawn
  under the icons while the node is selected: five arrows along a direction light, `size` world units long (90 texels on
  screen), the three circles of the range of a point light, the cones of a spot light up to its range (its light, then
  its full light fainter), the frustum of a camera from its near plane to its far plane. A line crossing the near plane
  of the eye is cut there.
- **A shape without geometry is drawn at all times**: `Node3D.editorWires ()` gives lines in world space drawn under
  the guides whether the node is selected or not, light blue, orange once selected: the wireframe of a volume (the
  edges of a box, three circles of a sphere, the circles, the sides and the caps of a capsule), the curve of a path
  through its points with, for a Bézier one, the handles of its points fainter.
- **The colliders of the bodies are drawn at all times**, in the layer `colliders` of the debug lines of the scene
  (`debug_view::drawCollider`), in the colours of the debug view of the physics by their settings
  (`debug_view::colorOfSettings`: grey static, blue kinematic, orange dynamic, yellow a trigger), fainter until their
  body is selected; the layer is drawn again only once a body moved, changed or was selected, and cleared with the icons.
  `picker.showsColliders = false` leaves them out while the icons stay, their layer cleared, and true draws them again
  from the next tick; the picker keeps the choice and gives it to each `NodeIcons` it spawns (`NodeIcons.showsColliders`,
  its twin).
- **The icons are drawn as the gizmo is**, by a `GizmoEffect` of their own (`icons`), placed before the gizmo in the
  chain so the gizmo is drawn over them. It draws 1024 shapes at most: past them the wires are left out first, then the
  guides, then the icons farthest from the eye.

### Moving the selection with a gizmo

```
Scene3D #scene { resolution: 1280 720; editable: true;
    SceneGizmo #gizmo { selectable: true; size: 110; }
}
```

```
if let Ok (dmut gizmo : &SceneGizmo) = self.gui:.find ("scene/gizmo") {
    gizmo.mode = GizmoMode::ROTATE;              // TRANSLATE, ROTATE, SCALE
    gizmo.space = GizmoSpace::LOCAL;             // WORLD, LOCAL
    gizmo.snap = GizmoSnap (translation-> 0.25f, angle-> radian (10.0f), scale-> 0.1f,
                            rotating-> true);    // the rotations snap without a key, Ctrl turning freely
    gizmo.showsHandles = false;                  // the select tool (Q): no handles, a click selecting only
    gizmo:.transformed ():.connect (self.box, &self:.onTransformed);   // read gizmo.edits there
    gizmo:.toolChanged ():.connect (self.box, &self:.onToolChanged);   // a key changed the tool, the mode or the space
}
```

- **A `SceneGizmo` is a `ScenePicker` moving the selection** of an editable scene: a left click on a handle grabs it
  instead of picking, and a click off the handles picks and selects as the picker does (`selectable`, `picked`,
  `hovered`).
- **The gizmo is a node of the scene, there only while nodes are selected**: when the selection gets a node, the
  `SceneGizmo` spawns a `TransformGizmo` under the root of the scene (named `__gizmo__`) moving the nodes selected, and
  disposes it when the selection empties or the handles are hidden (`showsHandles`, below). A scene with nothing
  selected holds no gizmo, and draws none. The overlay
  keeps the mode, the space, the size and the snapping between two gizmos, and `gizmo.gizmo` gives the one spawned,
  `none` while there is none.
- **Three modes**: translate (arrows along the axes, squares in the planes between them), rotate (rings about the axes,
  the halves facing the eye, and a ring about the view around them) and scale (boxes at the end of the axes, one in the
  centre scaling every axis, the cursor moving right or up growing them). A click gives the gizmo the focus: `W`, `E`
  and `R` then switch to each mode, the key of the mode in use switching between the world and the local space.
  Escape cancels a drag, the nodes taking back their transforms.
- **The select tool hides the handles**: `gizmo.showsHandles = false` (or `Q`) disposes the gizmo, a drag under way
  cancelled, while the selection stays, a click picking and selecting only; true spawns it again over the selection.
  `W`, `E` and `R` show the handles again in their mode (the key of the mode in use switching the space only while they
  are shown). `toolChanged` is emitted when a key changed the tool, the mode or the space, so that a toolbar showing
  them follows; setting them from the code emits nothing.
- **The drag follows the ray through the cursor**: projected on the axis grabbed, on the plane of the square grabbed,
  or turning about the ring grabbed (on the plane facing the eye when the ring is seen edge on). The change from the
  grab is given to every node selected, those under another node selected moving with it: the same translation in the
  world, the same rotation and the same factors of scale about the origin of each.
- **Snapping, per kind of change**: a change snaps to the steps of `gizmo.snap` (`GizmoSnap`), 0.5 world units along
  each axis, 15° and a tenth of the scale by default. Each kind is switched on or off on its own (`translating`,
  `rotating`, `scaling`, all off by default): a kind switched on snaps without a key, Ctrl (or Command) held moving
  freely, and a kind switched off snaps only while Ctrl is held, the modifier inverting the toggle
  (`GizmoSnap::snaps (snap, mode, face, modifier)`). A face of a volume snaps as a translation, whatever the mode.
- **A volume selected alone shows the squares of its faces**, and so does a body of a box, a sphere, a capsule or a
  cylinder, on the faces of its collider (`TransformGizmo.faceAt`, `GizmoHandle::FACE`, `VolumeEdit::shapeOf`), picked
  before the handles of the gizmo, within 7 texels of their centre, the one closest to the eye winning. A face dragged
  follows the ray through the cursor projected on its normal (snapped to the step of the translation): a face of a box
  or an end of a capsule or a cylinder moves on its own, the centre of the volume moving half as far so the opposite
  face stays where it is; a face of a sphere or a side of a capsule or a cylinder changes its radius about its centre
  (`BodyShape::movedFace`, in the space of the volume, its scale counted). The change is a `VolumeEdit` (the shape, as a
  `BodyShape`, and the transform before and after),
  kept in `gizmo.volumeEdit`, `reshaped` being emitted when the drag ends having changed the volume; Escape gives it
  back its shape.
- **The gizmo stands on the node selected last**, at the same size on the image wherever it is: an axis spans `size`
  texels of the render resolution (110 by default), from `Camera::screenSize`. An axis pointing at the eye and a plane
  seen edge on are hidden. In local space it follows the axes of the node; the scale of a `Node3D` acts along its own
  axes (its matrix is `translation (position) * rotation * scaling (scale)`), so the gizmo scales along those whatever
  its space, about the origin of the node, and a rotation turns the node as a whole, however unevenly it is scaled. A
  node under a parent scaled unevenly turns in the space of that parent and is sheared by its scale.
- **A rotation turns the matrix of the node and reads its angles back**: the node keeps Euler angles (`rotationX (x) *
  rotationY (y) * rotationZ (z)`, `eulerRotation`), so a ring turns that matrix about the axis grabbed, in the world or
  the node's own, and `eulerAngles` gives the angles of the result, y from -π/2 to π/2.
- **Every change goes through a `TransformEdit`**, the transform of a node before and after it (`NodeTransform`), applied
  and reverted as a whole. The edits of the last drag that changed the nodes are kept in `gizmo.edits`, and
  `transformed` is emitted when a drag ends having changed a node: the place an undo would start from.
- **The gizmo is drawn after the post-process chain**: a `GizmoEffect` (`gizmo`), added to the chain the first time a
  gizmo enters the scene and skipped while there is none (`PostChain.enable`), runs last in display space (`PostEffect::runsLast`), after the grading and the
  anti-aliasing, so its colours are its own and its lines stay sharp. Its compute pass copies the image and blends the
  shapes of the gizmo over it (segments, triangles and rings in texels, `GizmoShape`, 1024 at most, their edges smoothed,
  48 bytes each in a uniform block of 49184 bytes, within the 64 KiB most devices allow),
  testing no depth; the texels outside the box the shapes cover are only copied. The gizmo writes its shapes in its
  parameters at each tick of the scene when they change, without recording the frames again.
- **The shapes are measured on screen**: the image is scaled to the aspect of the scene on screen, so its texels are
  wider or narrower than high (`GizmoView.texelAspect`, given to `GizmoEffect.setShapes`). The widths of the lines and
  the radii of the rings (`GizmoShape::ring`) are in heights of a texel and the distances are taken on screen, so a line
  keeps its width whatever its direction and a ring is round when the square enclosing it is square on screen
  (`GizmoShape.placed` with a scale divided by the aspect along x).

### The orientation gizmo

- **A `ViewGizmo` draws the axes of the world as the camera of the view sees them**, in the top right corner of the
  image: a disc, ringed while `hovered`, and the six ends of the axes in the colours of the handles of the gizmo (X red,
  Y green, Z blue), a positive end a disc with the letter of its axis at the end of a shaft from the centre, a negative
  end hollow, the ends pointing at the eye drawn over the others. It is a node of the scene, spawned under its root by
  the overlay showing it (the viewport of the editor names it `__view_gizmo__`), drawn by a `GizmoEffect` of its own
  (`axes`, after the others) from the camera the scene is seen through, at each tick.
- **It is sized in pixels on screen**, whatever the resolution of the image: a disc of 40 pixels 12 pixels from the
  corner, the texels a pixel covers taken from the aspect of the scene on screen (`Scene::setAspect`).
- **An end gives an axis view**: `endAt` gives the `AxisView` of the end under a point of the image, the end closest to
  the eye first, and `covers` tells whether the point is on the disc, for a drag orbiting the eye. The ends are computed
  by `ViewGizmo::ends` (`endsOf` from the axes of a camera, `endUnder` for the end under a point), testable without a
  scene. An end along d is drawn at (-x·d, -y·d) from the centre, x and y the axes of the camera, as the view matrix
  mirrors x and the rows go down.
- **`AxisView` names the six views along the axes**, by the side of the scene the eye stands on (`sideOf`): Top (+Y),
  Bottom, Front (+Z, the front of a glTF model), Back, Right (+X) and Left. The image mirroring X, the right view shows
  the side on the left of the front view. `oppositeOf`, `nameOf`, `keyOf` (7, 1 and 3 of the numpad, Ctrl for the
  other side), `isPositive` and `axisOf` describe them, `AXIS_VIEWS` lists them.

## The style file

```
$surface: #202328;
$font: "Noto Sans", sans-serif;

LinearLayout.root, LinearLayout.inner {
    background-color: $surface;
}

PushButton.yes::label       { font-family: $font; text-color: #4c98fd; }
PushButton.yes:hover        { background-color: #cccccc; }
PushButton.yes:hover::label { text-color: #2fc49f; }
```

```
sheet       = { import } { constant | font-face | rule | when } ;
import      = "@import" string ";" ;
constant    = "$" ident ":" values ";" ;
font-face   = "@font-face" "{" { declaration } "}" ;
rule        = selector { "," selector } "{" { declaration | rule-when } "}" ;
rule-when   = "@when" "(" condition ")" "{" { declaration } "}" ;
when        = "@when" "(" condition ")" "{" { rule } "}" ;
declaration = ident ":" values ";" ;
selector    = compound { [ ">" ] compound } ;
compound    = [ Type | "*" ] { "#" ident | "." ident | ":" state } [ "::" part { ":" state } ] ;
```

### Selectors

- **A compound is glued**: `PushButton.yes:hover::label`. A space between two compounds means a descendant
  (`.sidebar PushButton`), `>` a direct child, and `,` separates selectors sharing one block.
- **A type**, `#id`, `.class` and `:state` all have to hold. `*` or no type selects every type. The name of a
  component selects the roots of its instances, as their type does.
- **States** are registered by the widget types: `:hover`, `:focus` and `:pressed` (held by a mouse button) for every
  widget, and `:checked` for the check boxes and the radio buttons.
- **Parts** style a piece of a widget, `PushButton::label`, and end their selector. A part with states of its own takes
  them after it: `TabLayout::tab:selected` is the selected tab, `TabLayout:hover::tab` every tab of a hovered layout.
- **Checked at load**: a type, a state, a part or a state of a part that none of the types a compound can select
  registers is an error, as is a property affecting the layout in a rule testing a state (hovering must not move
  anything).

### Cascade

- The rules matching a widget apply by origin (the `@style` sheets of the components, then the sheets of the
  application), then by specificity (ids, then classes, states and parts, then types, summed over the compounds), then
  in the order they were loaded, the later one winning a tie. A rule matching through several of its selectors takes
  the specificity of the most specific one.
- The inherited properties (`text-color`, the `font-*` properties, `text-xalign`, `text-yalign`, `text-wrap`, `text-overflow`, and those
  a widget type registers as inherited) pass from a widget to its children and to its parts. Set the font once on a
  container.
- The inline style a widget is given by code (`Widget.setInlineStyle`) comes after every rule.

### Constants and imports

- `$name: values;` defines a constant at the top level, used as `$name` in any later value. A constant may use the
  ones defined before it; a tuple or a list it holds is spliced where it is used: with `$pad: 6 14;`, `margin: 0 $pad;`
  is `margin: 0 6 14;`.
- `@import "base.style";` heads a sheet. The imported sheet is read first, in the same scope of constants, and its
  rules come before those of the importing sheet. The path is relative to the importing sheet unless it is qualified
  or absolute. A sheet imported twice is read once; a sheet importing itself is an error naming the chain.

### Fonts

```
@font-face {
    font-family: "Title";
    src: "res:/fonts/noto/NotoSans-Bold.ttf";
    font-weight: 700;     // optional, read from the file when omitted
    font-style: normal;   // optional, read from the file when omitted
}
```

### Conditions

A `@when (condition) { … }` block applies while its condition holds. Inside a rule it holds declarations, which keep the
specificity of the rule and come after its own declarations. At the top level it holds rules, which apply while the
condition holds. Any property can be set, sizes included.

```
$narrow: 560;

LinearLayout.row {
    direction: row;
    @when (width < $narrow) { direction: column; }
}

@when (window.width < 900) {
    LinearLayout.inspector { display: none; }
}

@when (app.mode == edit and not app.read-only) {
    LinearLayout.toolbar { display: normal; }
}
```

| Variable | Value |
|---|---|
| `width`, `height` | the space available to the widget: the content box of its nearest ancestor whose size on that axis is fixed, the window for the root |
| `window.width`, `window.height` | the size of the window, in layout pixels; in the sheets of an interface layer of a scene, the size of the image it covers |
| `window.scale` | the display scale, 1.5 on an output scaled to 150% |
| `window.density` | the physical pixels in a layout pixel |
| `window.dpi` | the dots per inch of the display |
| `app.name` | a string, a number or a boolean published by the application: `manager:.setVariable ("mode", "edit")` |

- A test compares a variable to a value with `<` `<=` `>` `>=` `==` `!=`, and tests combine with `and`, `or` (`and`
  binding tighter), `not` and parentheses. A variable alone tests a boolean: true, a number other than 0, a string
  other than `""`.
- Numbers compare to numbers, without a unit or in `px`. Strings and booleans compare to keywords and strings with `==`
  and `!=` (`app.mode == edit`, `app.compact == true`). A variable that is not set, or a value of another kind than the
  variable, makes its test false.
- A variable other than these, a percentage, a value that is neither a number, a keyword nor a string, an order
  between strings, or a keyword compared to `width`, `height` or a variable of the window, is an error at load.
- An ancestor's size is fixed on an axis when it does not depend on its content: the root, a size in `px`, a percentage
  or an `auto` size stretched in an ancestor of a fixed size (across a linear layout, both sides set in a floating
  layout), the content of a tab or of a menu layout, a pane of a splitter across its axis, or along it when its
  `min-width` (`min-height`) is a length. A condition never measures what it can change.
- A resize, a change of scale or a `setVariable` styles again the widgets matched by rules reading that variable, then
  lays them out again.

`display: none` takes a widget out of the layout (it takes no space, its margins included) and out of the drawing, with
its descendants; `display: normal`, the default, puts it back. A widget hidden by code (`Widget.hide`) stays hidden
whatever its style says.

## Values

Both files read the right-hand side of `name: …;` with the same grammar. The attribute or the property decides which
kind of value it expects.

| Kind | Syntax | Examples |
|---|---|---|
| number | integer or decimal, leading digit required | `0.5` `700` |
| length | a number, in `px` when it has no unit, or a percentage of the parent's content box | `12` `12px` `40%` |
| size | a length, `auto`, `min-content` or `max-content` | `width: max-content` |
| track | a length, a share of the free space in `fr`, or a size keyword | `columns: 1fr 2fr 120` |
| duration | a number in `ms` or in `s`, the unit required | `delay: 500ms` `delay: 1.5s` |
| colour | see below | `#388bfd` `steelblue / 40%` |
| string | double quotes | `"Noto Sans"` |
| keyword | an identifier from the property's own set | `row` `bold` `center` |
| tuple | values separated by spaces | `padding: 6 14` `border: 2 $edge` `cell: 1 0` |
| list | values separated by commas | `"DejaVu Sans Mono", monospace` |
| constant | `$name` | `$accent` |
| slot | a slot name, a path of names, optionally with bound arguments, or `none` | `quit` `form::submit` `describe ("…")` |

Shorthands follow the order of CSS: one value for every side, two for vertical then horizontal, three for top,
horizontal then bottom, four clockwise from the top. A longhand after a shorthand overrides its side:
`padding: 6; padding-left: 20;`.

### Sizes

Sizes mean what they mean in CSS, so that the number written is the size seen:

- **`width` and `height` are the border box**: the content, the paddings and the borders. The margins sit outside it:
  `width: 120; margin: 4;` draws a box 120 wide that takes 128 in its parent.
- **A percentage is a part of the parent's content box** on the same axis, for the sizes, their bounds, the margins,
  the paddings and the positions alike. While a parent sized by its content measures it, a percentage size stands for
  `auto` and a percentage margin or padding for 0.
- **Unset is `auto`**, resolved by the parent:

  | Parent | Along its axis | Across it |
  |---|---|---|
  | `LinearLayout`, `Splitter` | the size of the content, its max-content, shrinking down to its min-content | stretched to the layout |
  | `GridLayout` | stretched to the cell | stretched to the cell |
  | `FloatingLayout` | the size of the content, fitted in the layout; `left` and `right` both set give the width, `top` and `bottom` the height | |
  | window, tab page, `MenuLayout` | stretched | stretched |

  A size that is not auto is placed at the start of the space its parent gives it.
- **The bounds are properties of their own**: `min-width`, `max-width`, `min-height` and `max-height` take a length,
  `min-content` or `max-content`, and each cascades on its own. An unset lower bound is `auto`: the min-content along
  the axis of a linear layout or a splitter, so that a text is never cut mid-word, and 0 elsewhere. An unset upper
  bound is `none`.
- **A size along the axis of a linear layout is a preferred size**: `width: 120` is a flex basis of 120 that shrinks
  down to its `min-width` when the line overflows. `flex: none` keeps it rigid, and `flex: 1` (grow 1, shrink 1,
  basis 0) shares the free space.
- **A floating child** is placed by `left`, `top`, `right` and `bottom` from the sides of the layout's content box, at
  its top left corner when it sets none, against the right (or the bottom) side when it sets only that one.

### Colours

Colours are written as in CSS:

- `#rgb`, `#rgba`, `#rrggbb` and `#rrggbbaa`;
- the 148 named colours of CSS (`black`, `white`, `steelblue`, `rebeccapurple`, …) and `transparent`;
- `rgb()` and `hsl()`, with their arguments separated by spaces and the opacity after a `/`, `rgb(56 139 253 / 40%)`,
  `hsl(214 98% 61%)`, or by commas with the opacity last, `rgba(56, 139, 253, 0.4)`. A channel of `rgb()` is a number
  from 0 to 255 or a percentage; the hue of `hsl()` is in degrees, its saturation and lightness percentages. `rgba()`
  and `hsla()` are the same functions.

Any colour may be followed by `/` and an opacity, a number from 0 to 1 or a percentage, which replaces its own:
`$accent / 40%`, `black / 0.6`. This is the one extension to CSS, to fade a constant.

<!-- Generated by `gyllir run reference` from the widget registry and the property table: do not edit below. -->

## Widget types

The attributes of a type are set in the block of a node, `max-length: 64;`, its default attribute by the value after the selector, `Label "Name";`. The attributes of the children are set on a child by its parent's type, `tab: "Form";`. The signals are connected to the slots the code registers, `on-click: submit;`, the slot taking the arguments bound to it then the payload of the signal. The properties are style properties the type reads beyond the common ones.

### `BlueprintView`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string
- **Default attribute:** none
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-edit`, `on-select` (u32)
- **States:** `hover`, `focus`
- **Parts:** `grid`, `node` (states `selected`, `error`, `ran`, `waiting`, `held`), `title`, `pin`, `field`, `marquee`, `hint`, `palette`, `entry` (states `selected`), `value`, `breakpoint`, `arrow` (states `selected`, `error`, `ran`, `waiting`, `held`), `path` (states `selected`)
- **Properties:** none

### `Box`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string
- **Default attribute:** none
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** none
- **Properties:** none

### `CheckBox`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `text`: a string; `checked`: true or false
- **Default attribute:** `text`
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-toggle` (bool)
- **States:** `hover`, `focus`, `pressed`, `checked`
- **Parts:** `label`, `box`, `mark`
- **Properties:** none

### `Collapsible`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `title`: a string; `expanded`: true or false
- **Default attribute:** `title`
- **Children:** any number
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-toggle` (bool)
- **States:** `hover`, `focus`, `pressed`, `expanded`
- **Parts:** `header` (states `hover`, `pressed`), `marker` (states `hover`, `pressed`)
- **Properties:** none

### `ColorPad`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `paint`: a string
- **Default attribute:** `paint`
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-change` (vec2)
- **States:** `hover`, `focus`, `pressed`
- **Parts:** `area`, `thumb`
- **Properties:** none

### `DockRail`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string
- **Default attribute:** none
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** none
- **Properties:** `direction`: row or column; `gap`: a length in px

### `Dropdown`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `items`: strings separated by commas; `selected`: an integer of 0 or more
- **Default attribute:** `items`
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-change` (usize)
- **States:** `hover`, `focus`, `pressed`
- **Parts:** `label`, `arrow`, `popup`, `item` (states `hover`, `selected`), `scrollbar` (states `hover`, `pressed`)
- **Properties:** none

### `FloatingLayout`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string
- **Default attribute:** none
- **Children:** any number
- **Attributes of the children:** `capture-events`: true or false
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** none
- **Properties:** none

### `FrameGraph`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `frames`: an integer of 0 or more
- **Default attribute:** none
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** `cpu`, `gpu`, `activity`, `memory`
- **Properties:** none

### `GridLayout`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string
- **Default attribute:** none
- **Children:** any number
- **Attributes of the children:** `cell`: two integers of 0 or more
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** none
- **Properties:** `columns`: one or more tracks: lengths in px or %, shares in fr, auto, min-content or max-content; `rows`: one or more tracks: lengths in px or %, shares in fr, auto, min-content or max-content

### `IconButton`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `name`: a string; `icon`: a string; `shortcut`: a string; `checkable`: true or false; `checked`: true or false; `group`: a string
- **Default attribute:** `name`
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-toggle` (bool)
- **States:** `hover`, `focus`, `pressed`, `checked`, `first`, `last`
- **Parts:** none
- **Properties:** none

### `Image`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `src`: a string
- **Default attribute:** `src`
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** none
- **Properties:** none

### `InputText`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `text`: a string; `max-length`: an integer of 0 or more; `only-numbers`: true or false
- **Default attribute:** `text`
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-validate` ([c8]), `on-edit` ([c8])
- **States:** `hover`, `focus`, `pressed`
- **Parts:** `label`, `selection`, `cursor`
- **Properties:** none

### `Label`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `text`: a string
- **Default attribute:** `text`
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** none
- **Properties:** none

### `LinearLayout`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string
- **Default attribute:** none
- **Children:** any number
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** `scrollbar` (states `hover`, `pressed`)
- **Properties:** `direction`: row or column; `overflow`: hidden or scroll; `scroll-speed`: a number of 0 or more; `gap`: a length in px

### `ListView`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `multiple`: true or false
- **Default attribute:** none
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-select` ([usize]), `on-activate` (usize)
- **States:** `hover`, `focus`, `pressed`
- **Parts:** `row` (states `hover`, `selected`, `current`), `scrollbar` (states `hover`, `pressed`)
- **Properties:** none

### `MenuButton`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `text`: a string; `shortcut`: a string; `open-on-hover`: true or false
- **Default attribute:** `text`
- **Children:** its popup, optional
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** `label`, `shortcut`
- **Properties:** `popup-align`: left, center or right, then top, center or bottom

### `MenuLayout`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string
- **Default attribute:** none
- **Children:** its bar then its content
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-menu-open`, `on-menu-close`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** none
- **Properties:** none

### `Overlay`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string
- **Default attribute:** none
- **Children:** its content
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-dismiss`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** none
- **Properties:** none

### `ProgressBar`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `value`: a number; `min`: a number; `max`: a number
- **Default attribute:** `value`
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** `fill`
- **Properties:** `direction`: row or column

### `PushButton`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `text`: a string; `shortcut`: a string
- **Default attribute:** `text`
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-double-click`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** `label`, `shortcut`
- **Properties:** none

### `RadialGauge`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `value`: a number; `min`: a number; `max`: a number; `start`: a number; `sweep`: a number
- **Default attribute:** `value`
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** `track`, `fill`
- **Properties:** `thickness`: a length in px

### `RadioButton`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `text`: a string; `checked`: true or false; `group`: a string
- **Default attribute:** `text`
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-toggle` (bool)
- **States:** `hover`, `focus`, `pressed`, `checked`
- **Parts:** `label`, `box`, `mark`
- **Properties:** none

### `Scene3D`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `resolution`: two integers of 0 or more; `post`: effects separated by commas, each a kind followed by its parameters, numbers and texts, `off` adding it disabled: `vignette(0.5), lut("res:/lut/neutral.png"), invert(off)`; `editable`: true or false
- **Default attribute:** none
- **Children:** its overlay, optional
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** none
- **Properties:** none

### `SceneGizmo`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `selectable`: true or false; `icons`: true or false; `size`: a number
- **Default attribute:** none
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** none
- **Properties:** none

### `ScenePicker`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `selectable`: true or false; `icons`: true or false
- **Default attribute:** none
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** none
- **Properties:** none

### `Separator`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string
- **Default attribute:** none
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** none
- **Properties:** `direction`: row or column

### `Slider`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `value`: a number; `min`: a number; `max`: a number; `step`: a number
- **Default attribute:** `value`
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-change` (f32)
- **States:** `hover`, `focus`, `pressed`
- **Parts:** `track`, `fill`, `thumb`
- **Properties:** `direction`: row or column

### `SpinBox`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `value`: a number; `min`: a number; `max`: a number; `step`: a number; `snaps`: true or false; `decimals`: an integer of 0 or more; `prefix`: a string
- **Default attribute:** `value`
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-change` (f32)
- **States:** `hover`, `focus`, `pressed`
- **Parts:** `label`, `selection`, `cursor`, `up` (states `hover`, `pressed`), `down` (states `hover`, `pressed`), `prefix`
- **Properties:** none

### `Splitter`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string
- **Default attribute:** none
- **Children:** any number
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** `grip` (states `hover`), `bbox`
- **Properties:** `direction`: row or column

### `TabBar`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `closable`: true or false; `addable`: true or false; `tabs`: strings separated by commas
- **Default attribute:** none
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-select` (usize), `on-close` (usize), `on-move` (balder::interface::widget::tab_bar::tab_move::TabMove), `on-add`
- **States:** `hover`, `focus`
- **Parts:** `tab` (states `hover`, `pressed`, `selected`, `unsaved`, `dragged`), `icon` (states `hover`, `pressed`, `selected`, `unsaved`, `dragged`), `dot` (states `hover`, `pressed`, `selected`, `unsaved`, `dragged`), `close` (states `hover`, `pressed`, `selected`), `add` (states `hover`, `pressed`)
- **Properties:** none

### `TabLayout`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string
- **Default attribute:** none
- **Children:** at least 1
- **Attributes of the children:** `tab`: a string, required
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** `tab` (states `hover`, `selected`)
- **Properties:** none

### `TableView`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `multiple`: true or false
- **Default attribute:** none
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-select` ([usize]), `on-activate` (usize)
- **States:** `hover`, `focus`, `pressed`
- **Parts:** `header` (states `hover`, `ascending`, `descending`), `row` (states `hover`, `selected`, `current`), `cell` (states `hover`, `selected`, `current`), `scrollbar` (states `hover`, `pressed`)
- **Properties:** none

### `Timeline`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `duration`: a number; `time`: a number
- **Default attribute:** none
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-seek` (f32), `on-select` (usize), `on-move` (balder::interface::widget::timeline::item_move::TimelineMove), `on-add` (f32), `on-remove` (usize)
- **States:** `hover`, `focus`
- **Parts:** `tick`, `line`, `name`, `item` (states `hover`, `selected`, `dragged`, `instant`), `cursor`
- **Properties:** none

### `ToolBar`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string
- **Default attribute:** none
- **Children:** any number
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** none
- **Properties:** `direction`: row or column; `gap`: a length in px

### `ToolGroup`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string
- **Default attribute:** none
- **Children:** any number
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** none
- **Properties:** `direction`: row or column; `gap`: a length in px

### `Tooltip`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `text`: a string; `shortcut`: a string
- **Default attribute:** `text`
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`
- **States:** `hover`, `focus`, `pressed`
- **Parts:** `label`, `shortcut`
- **Properties:** `delay`: a duration of 0 or more, in ms or s

### `TreeView`

- **Attributes:** `tab-index`: an integer; `tooltip`: a string; `tooltip-shortcut`: a string; `multiple`: true or false; `draggable`: true or false; `drag-out`: true or false
- **Default attribute:** none
- **Children:** none
- **Attributes of the children:** none
- **Signals:** `on-click` (u8), `on-focus`, `on-blur`, `on-select` ([[usize]]), `on-activate` ([usize]), `on-drop` (balder::interface::widget::tree::drop::TreeDrop), `on-drag-out` (balder::interface::widget::tree::drag::TreeDrag), `on-context` ([usize]), `on-edit` (balder::interface::widget::tree::edit::TreeEdit)
- **States:** `hover`, `focus`, `pressed`
- **Parts:** `row` (states `hover`, `selected`, `current`, `drop`, `marked`), `marker` (states `hover`, `selected`, `current`, `expanded`, `marked`), `icon` (states `hover`, `selected`, `current`, `marked`), `drop`, `ghost`, `scrollbar` (states `hover`, `pressed`)
- **Properties:** `indent`: a length in px

## Style properties

Every widget reads these properties. An inherited property passes from a widget to its children and its parts. A property affecting the layout lays the interface out again when it changes, and a rule testing a state cannot set it. A shorthand sets its longhands, which cascade separately.

| Property | Value | Inherited | Layout |
|---|---|---|---|
| `color` | a colour |  |  |
| `background-color` | a colour |  |  |
| `selection-color` | a colour |  |  |
| `text-color` | a colour | yes |  |
| `font-family` | font families separated by commas | yes | yes |
| `font-size` | a length in px | yes | yes |
| `font-weight` | normal, bold, or a weight from 1 to 1000 | yes | yes |
| `font-style` | normal, italic or oblique | yes | yes |
| `text-xalign` | left, center or right | yes |  |
| `text-yalign` | top, center or bottom | yes |  |
| `text-wrap` | wrap or nowrap | yes | yes |
| `text-overflow` | clip or ellipsis | yes | yes |
| `image` | a string |  |  |
| `image-color` | a colour |  |  |
| `image-fill` | true or false |  |  |
| `image-keep-ratio` | true or false |  |  |
| `border-top-width` | a length in px |  | yes |
| `border-right-width` | a length in px |  | yes |
| `border-bottom-width` | a length in px |  | yes |
| `border-left-width` | a length in px |  | yes |
| `border-width` | 1 to 4 lengths in px, in the order of CSS, setting `border-top-width`, `border-right-width`, `border-bottom-width`, `border-left-width` |  | yes |
| `border-color` | a colour |  |  |
| `radius-top-left` | a length in px |  |  |
| `radius-top-right` | a length in px |  |  |
| `radius-bottom-right` | a length in px |  |  |
| `radius-bottom-left` | a length in px |  |  |
| `radius` | 1 to 4 lengths in px, clockwise from the top left corner, in the order of CSS, setting `radius-top-left`, `radius-top-right`, `radius-bottom-right`, `radius-bottom-left` |  |  |
| `border` | a width in px and a colour, in any order, either one optional, setting `border-width`, `border-color` |  | yes |
| `shadow` | none, or an offset to the right and to the bottom, an optional blur and spread in px, and a colour |  |  |
| `margin-top` | a length, in px or % |  | yes |
| `margin-right` | a length, in px or % |  | yes |
| `margin-bottom` | a length, in px or % |  | yes |
| `margin-left` | a length, in px or % |  | yes |
| `margin` | 1 to 4 lengths, in px or %, in the order of CSS, setting `margin-top`, `margin-right`, `margin-bottom`, `margin-left` |  | yes |
| `padding-top` | a length, in px or % |  | yes |
| `padding-right` | a length, in px or % |  | yes |
| `padding-bottom` | a length, in px or % |  | yes |
| `padding-left` | a length, in px or % |  | yes |
| `padding` | 1 to 4 lengths, in px or %, in the order of CSS, setting `padding-top`, `padding-right`, `padding-bottom`, `padding-left` |  | yes |
| `width` | a length, in px or %, auto, min-content or max-content |  | yes |
| `height` | a length, in px or %, auto, min-content or max-content |  | yes |
| `min-width` | a length, in px or %, auto, min-content or max-content |  | yes |
| `max-width` | a length, in px or %, none, min-content or max-content |  | yes |
| `min-height` | a length, in px or %, auto, min-content or max-content |  | yes |
| `max-height` | a length, in px or %, none, min-content or max-content |  | yes |
| `left` | a length, in px or % |  | yes |
| `top` | a length, in px or % |  | yes |
| `right` | a length, in px or % |  | yes |
| `bottom` | a length, in px or % |  | yes |
| `flex-grow` | a number of 0 or more |  | yes |
| `flex-shrink` | a number of 0 or more |  | yes |
| `flex-basis` | a length, in px or %, auto, min-content or max-content |  | yes |
| `flex` | a number, none, auto, or a grow, a shrink and a basis, setting `flex-grow`, `flex-shrink`, `flex-basis` |  | yes |
| `display` | none or normal |  | yes |
