# JNR Stair and Railing for SketchUp

Stairs, ramps, railings and slab edges with types, like in Revit. Draw a line, get a finished
stair with railings, and change any size later. Everything is real SketchUp geometry in clean
groups and components.

![A concrete stair with a landing and timber railings, and a ramp with steel posts and cables](docs/images/overview.png)

## What it does

- **Stairs and ramps** are drawn by clicking where each run ends, or made from lines or faces
  you already have. Steps, landings and heights are worked out for you.
- **Railings** follow a stair, a ramp or any drawn line, on its left, its right or its centre.
- **Slab edges** put a profile along the edges of a stair, ramp or slab.
- **Types and profiles.** Change a type and everything that uses it changes. Draw your own
  profiles as faces.
- **Parts follow each other.** Change the stair and its railings follow.
- **Check and finish.** Check the headroom, cut the opening in the floor above, close the space
  under the stair, and get a report and a drawing with sizes.
- **One Undo** reverses each step.

Building codes are never enforced. The small **?** in the panel compares your sizes with one,
if you want that.

![A stair with its parts named: top rail, balusters, bottom rail, step, first and last post, corner post, landing and run](docs/images/parts.png)

## Start

```mermaid
flowchart LR
  A([Draw stair]) --> B[Click the start,<br/>then the end of each run]
  B --> C[Click Draw railing,<br/>then the stair]
  C --> D[Change sizes<br/>in the panel]
  D --> E[Double-click any part<br/>to edit it]
```

Pick **Draw stair** and click. The pink preview shows what you will get, and the box says what to do next:

![The preview of a stair while drawing, with a box that says how many risers are left](docs/images/draw-stair.png)

While you draw, a bar at the top of the view has the settings you need, like the Options Bar in Revit. Click a
number and type a new one, or pick from a list. It goes away when you leave the command:

![The settings bar: finish, stop, type with its list open, line, offset, width, height and automatic landing](docs/images/settings-bar.jpg)

Everything is on one toolbar and in one panel, which shows the page of what you select:

![The toolbar, and three pages of the panel: this stair, this railing and the railing type](docs/images/panel.png)

**Choose from pictures** shows every type as a small picture:

![Stair and railing types as pictures in the panel](docs/images/type-pictures.jpg)

## Edit

| Double-click | What you can do |
|---|---|
| A stair or ramp | Drag its runs, landings and turns |
| A stair made from faces | Change the faces with SketchUp's own tools, then click outside |
| A railing | Draw, move or erase its line, then click outside |
| A slab edge | Add or remove edges |

![A stair with handles: triangles make a run longer, shorter or turn it, squares move a run](docs/images/edit-stair.png)

While you edit, the rest of the model goes pale. **Hide everything else** and **View from above** help
in a full model, and both go back when you are done.

Parts that belong together follow each other:

```mermaid
flowchart LR
  T[Type] -- sizes, profiles, materials --> S[Stair or ramp]
  R[Railing type] -- rails, posts, balusters --> G[Railing]
  S -- shape and height --> G
  L[Drawn line] -- path --> G
  W[Wall or face] -- where it ends or stands --> G
  P[Profile] --> T
  P --> R
```

## Stairs

![Side view of a stair with the total height, riser and run depth marked. 3000 mm with risers of at most 175 gives 18 risers of 166.7 mm](docs/images/stair-heights.png)

Concrete, steel or wood, with stringers, treads and nosings from the same profiles as the
railings.

![Four stairs: steel plate stringers, closed wooden stringers, a central steel beam and steel channels](docs/images/steel-and-wood.png)

**Last step at floor level** lets a stair make its last step itself, with its own thickness and length.
A railing can end on the last step or go on to the floor:

![Three side views: the railing ends on the last step, on the floor, or on a last step that the stair makes itself](docs/images/top-of-stair.png)

Curved, winding and odd-shaped stairs are made from faces, one for each step:

![A ring of 18 faces in plan, and the curved stair with railings made from it](docs/images/stair-from-faces.png)

**Winding stair** places a spiral, or a stair with winders in one or two corners. Its numbers can be
changed at any time, in the panel or by dragging:

![A spiral stair with timber steps round a steel post, and a concrete stair with winders and glass railings](docs/images/winding-stairs.jpg)

![A winding stair with a named handle for its width, the room inside, and the steps before, between and after the corners](docs/images/winding-handles.jpg)

The underside is one smooth surface, and the rails go straight from post to post:

![A spiral stair and winding stairs from below and from the side, with timber railings](docs/images/winding-railings.jpg)

In steel or wood it has stringers, carriages or beams that follow the curve:

![A curved stair, a stair with winders in one corner and one with winders in two, all with timber steps between steel stringers](docs/images/winding-stringers.jpg)

The same stair can go on for several storeys, with its railings. What changes on one changes on all,
and a storey can have a height of its own:

![One stair with timber railings repeated on four storeys](docs/images/storeys.jpg)

Each run can have its own width, and a landing its own outline:

![A landing with a round corner, and the railing that follows it](docs/images/landing-outline.jpg)

![Runs of different widths, an underside with steps, upright risers and nosings along the sides](docs/images/shape-of-steps.jpg)

Two stairs can be combined into one, and an edge of a run or landing can be lined up with a
wall or line.

Sizes are shown and typed in the units of the model, also in feet and inches.

## Check and finish

Right-click a stair and choose **Check and finish**:

- **Stair check** is one page with the steps, width, headroom and railings, each OK or not, and what to do about it.
  It also gives the concrete, formwork, metres of rail and number of posts.
- **Check headroom** shows in red where a beam, floor or ceiling is too low above a step.
- **Cut the floor opening** makes the hole in the floor above, as long as the headroom needs.
- **Close the space under the stair** puts walls below it, with an opening for a door. They follow the stair.
- **Plan and section drawing** puts a flat drawing with sizes beside the stair, for LayOut.

![A stair check page with things to look at and what to do](docs/images/stair-check.jpg)

![Walls under a stair with an opening for a door](docs/images/walls-under-stair.jpg)

![Left: plan and section with sizes. Right: a floor cut at its edge and in the middle](docs/images/opening-and-drawing.png)

## For others

- **Make one component** puts a stair and its railings in one component. Inside, both can still be changed.
- **Save IFC file** writes stairs, ramps and railings as what they are, for Revit and other programs.
- **Save a list** gives Excel every stair and railing with its sizes, concrete, formwork, metres of rail, posts, status, code,
  cost and comments.

## Railings

![The same stair with four railing types: timber balusters, steel posts and cables, glass panels and flat bar](docs/images/railing-types.png)

The handrail can stop at the post, go on straight, turn down or return to the post, at the bottom and at the
top. Pick it in the panel, or drag the ends in the model:

![Four handrail ends: stops at the post, goes on straight, turns down, returns to the post](docs/images/handrail-ends.jpg)

What you change on one railing stays with that railing, and one click takes it back to its type. **Save as new
type** makes a type of it for other railings.

These four are there to start with. Duplicate one and change what you like:

![A railing from the front and the side with rail height, baluster spacing, space between posts, rise above the top rail and distance in from the edge marked](docs/images/railing-type.png)

To change where a railing goes, double-click it and draw:

![Four steps: double-click the railing, its line lies flat over the stair, draw on at the top, click outside and it is built](docs/images/edit-railing-line.png)

On a stair or ramp the line lies flat, as in Revit, over a dashed drawing of the stair. The heights
come from the stair by themselves, and what you do not move stays where it was.

- Posts and balusters are cut to the surface they meet, and posts stand on one step or landing.
- Rails are mitred at corners, also where they turn into a slope.
- The posts and balusters on both sides of a stair line up, and **Match** gives one the settings of the other.
- The first, last and corner posts can be switched on and off for one railing.
- Rails can be trimmed, extended, split and joined. **Stand on a face** takes the posts to any
  face you pick.

![A lower rail and a handrail that turn a corner into a slope, with matching cuts](docs/images/sloping-corner.png)

**Balusters up to a face** takes them to the underside of a beam or a sloping ceiling. When they all
end at one height, you can save that as a new railing type:

![Balusters that go up past the top rail to a level beam, and to a sloping one](docs/images/balusters-to-face.png)

End a railing on a wall and it follows that wall when it moves:

![A timber railing whose last post stands against a wall](docs/images/railing-to-wall.png)

### Handrail on a wall, and gates

**Handrail on a wall** makes a rail with brackets and no posts, along a stair, a ramp or a line. **Add a gate or
opening** needs two clicks on a railing, or a typed width.

![Left: a handrail with brackets on a wall. Right: a gate in a railing](docs/images/wall-handrail-and-gate.jpg)

### Your own railing as a type

Model one straight, level piece of railing, select it and choose **Make a railing type from these parts**. It becomes
a type that follows any stair, ramp or line. Balusters can be a pattern of several shapes, the posts in between can be
another kind than those at the ends and corners, and posts and balusters can be your own components.

![Left: a piece of railing that somebody modelled. Right: the type made of it, on a stair](docs/images/own-railing-type.jpg)

## Slab edges

![Three sections through a slab: a ground edge below it, a kerb on top of it, and a profile of your own at its side](docs/images/slab-edges.png)

## Install

1. Download `dist/jnr_stair_railing_2.22.2.rbz`.
2. In SketchUp, open **Extension Manager > Install Extension** and choose the file.
3. Restart SketchUp and open **Extensions > JNR Stair and Railing**.

It replaces the older JNR Stair and JNR Railing. Models made with those open and can be edited.

The extension is not signed. If it does not load, change the loading policy with the gear
icon in Extension Manager.

To update, choose **Update from file** in the same menu, or use
[JNR Menu](https://github.com/junaramaro/jnr-menu). After an update, **Rebuild stairs and
railings** redraws what is already in your model with the new version.

Needs SketchUp 2020 or newer.

## Works together with

- [JNR Align & Distribute](https://github.com/junaramaro/jnr-align-distribute): align stairs,
  ramps and railings. Railings stay on their stair.
- JNR Trim & Extend: trim railings, slab edges, the open line of a railing
  and profile outlines. From version 1.2 it also takes balusters up to the underside of something.

Neither is needed.

## Good to know

- Trimming or extending a railing leaves its posts and balusters where they are. In a part that is
  added, balusters go on and a new post comes at each post spacing. **Move with the end** in the
  panel puts a post at the new end instead.
- A ramp gets a landing after every 760 mm of height. **Landing after** in the settings bar changes
  that, and 0 is never.
- A rail that turns a corner into a slope is level for a few centimetres at the corner, so that
  both cuts match. A very sharp turn on a very short part can be a few millimetres off.
- A ramp's slope is set in its type, and the slope sets its length.
- Tested in SketchUp Pro 2020 and SketchUp 2027 on Windows. Mac is untested so far.

**Help** in the menu opens the full guide, with pictures and every command.

## For developers

```mermaid
flowchart TD
  main[main.rb and commands.rb<br/>start, menu, toolbar] --> stair[stair/<br/>stairs, ramps, slab edges]
  main --> rail[rail/<br/>railings]
  stair --> shared[shared/<br/>window, types, library, update]
  rail --> shared
  stair -- shape of the stair --> rail
```

`rules.md` in the plugin folder says what the code must keep to, and which names are saved in
models. Check it with `ruby jnr_stair_railing/check_rules.rb`.

To build the installer, zip `jnr_stair_railing.rb`, `jnr_stair.rb`, `jnr_railing.rb` and the
`jnr_stair_railing` folder together and rename the file to `.rbz`.

## License

Apache License 2.0. See [LICENSE](LICENSE).

Not affiliated with Autodesk or Trimble. Revit is a trademark of Autodesk, and SketchUp of
Trimble.
