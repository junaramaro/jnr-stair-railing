# Rules for JNR Stair and Railing

Every change is checked against this file before it is delivered.

Version checked: 2.22.2, on 30 December 2026.
Checked by the script, the test suites and the live check (section 6), in separate test windows:

- 2.20.0: the panel begins with what most people need, and one button shows all of it. Rare commands are in three groups of the menu. The last run of any stair or ramp can be taken back, also when it is finished. The help explains how two stairs combine. Checked by the script, the test suites and live in SketchUp 2020 and 2027
- 2.19.0: 8000 random mixes of settings on stairs, winders and lines are whole solids. Square corner cuts stay a mitre where a rail is too short for them. A railing type from parts the user modelled, posts that are the user's own component, and another kind of post in between. Checked by the script, the test suites and live in SketchUp 2020 and 2027
- 2.18.2: a handrail that returns to its post fits at the lower bend, whatever its shape. Checked by the script, the test suites and live in SketchUp 2020 and 2027
- 2.18.1: the help names every command, and the script checks that. Nothing else changed since 2.18.0
- 2.18.0: a handrail can go straight on, turn down or return to the post, with handles to drag. The type also holds the top end and the height of a railing. Every change on one railing says so, goes back with one click, and can become a new type. Checked by the script, the test suites and live in SketchUp 2020 and 2027
- 2.17.1: a railing line of the user's own on a winding stair goes along when the stair changes, and a corner of two steps can come first. Checked by the script, the test suites and live in SketchUp 2020 and 2027
- 2.17.0: one smooth underside for winding stairs, a railing that goes straight from corner to corner on them, handles to drag their size and turn, and sizes in the units of the model. Checked by the script, the test suites and live in SketchUp 2020 and 2027
- 2.16.0: carriages and middle beams under winding stairs, nosings along the sides of every kind of stair, a parts list for winding stairs and loose treads, and a cut line for plans. Checked by the script, the test suites and live in SketchUp 2020 and 2027
- 2.15.0: a railing line that passes over itself lies flat too, in two heights. A storey can have a height of its own. Winding stairs of steel or wood have stringers and closed risers. IFC files are read back by another program. Checked by the script, the test suites and live in SketchUp 2020 and 2027
- 2.14.0: spiral stairs and winders, the same stair on several storeys, a width for each run, an outline for a landing, a first step at floor level, floor finishes, steps underneath, upright risers, nosings along the sides, more for supports, notes, one component, IFC and a list for Excel. The panel no longer says that a railing was opened by hand while its line is open. Checked by the script, the test suites and live in SketchUp 2020 and 2027
- 2.13.0: the line of a railing on a stair or ramp lies flat while it is changed, and what is not moved stays as it was. Hide everything else and View from above. Last step at floor level for one stair, with its thickness and length. A railing can end on the upper floor. Checked by the script, the test suites and live in SketchUp 2020 and 2027
- 2.12.0: Balusters up to a face, on one railing or saved as a new type. The railings on both sides of a stair line up, a button gives one the settings of the other, and balusters are no longer crowded beside a landing or post.
- 2.11.1: rails in one piece draw every bar, not only the first, and a railing without any posts can be made. Found and fixed by the session that makes JNR Trim & Extend.
- 2.11.0: a railing that ends at a face has its post in front of that face, and its balusters go on to it.
- 2.10.1: rails that slope away from a corner meet there with the same outline.
- 2.10.0: works together with JNR Trim & Extend 1.1.0 on railings, open railing lines, drawn lines and profile outlines.
- 2.9.0: posts fit under the top rail and stand on the surface below a drawn line, a shorter and calmer panel, a post at the start and at the end can each be left out, and types are duplicated, named and deleted safely, for several at once too.
- 2.8.1: every joint and corner is a true mitre. Without corner posts a rail stays level for a moment at a corner, so both sides have the same outline.
- 2.8.0: rails end in the post that covers them, joints have the profile of the rail, posts are as high as the rail beside them, two numbers for the top rail past the posts.
- 2.7.0: posts and floor balusters stand on one surface, the inner railing of a U stair without a gap crosses its landing, and the panel warns when a railing is too close to the edge.
- 2.6.0: steel and wood stairs. Tested by the suites and in SketchUp 2020.2.
- 2.5.1: the last riser below a landing is one whole face. Tested by the suites and in SketchUp 2020.2.
- 2.5.0: Combine, balusters cut to fit, and no lines between flush parts. Tested by the suites and in SketchUp 2020.2.
- 2.4.0: only Update from file is new, tested by the suites and in SketchUp 2020.2 up to the installing itself.
- 2.3.0: SketchUp 2020.2 (Ruby 2.5.5, Chrome 64) with JNR Align 1.9.1, and SketchUp 2027 (Ruby 3.4.9, Chrome 149).
- 2.0.0: stairs and railings made by 0.8.1, 0.3.0 and 1.1.0, rebuilt with every point the same.

Seen once in SketchUp 2027, with 2.1.0: `add_group` gave something that was not a group. The step was cancelled and
nothing was changed. It did not happen again in 4800 tries. F10 covers it.

Not checked: a person drawing with the mouse, installing the .rbz through the Extension Manager, a Mac, a slow computer.

How each rule is checked:

- **Script**: `check_rules.rb` finds it by reading the code.
- **Tests**: the test suites cover it.
- **Live**: seen in a real SketchUp window, section 6.
- **Eye**: someone has to look and judge, section 7.

Where this file and `jnr_align/rule.md` disagree, ask the user. That file is shared by all JNR extensions. What matters here is copied into section 3.

---

## 1. The user's own rules

These come first. A technical reason does not overrule them.

### Who it is for

Think each command through for all of these people, every time.

| # | User | What they must be able to do | Check |
|---|---|---|---|
| U1 | A student using it for the first time | Make a stair with a railing in five minutes, without the panel and without help | Eye |
| U2 | Someone who comes from Revit | Find run, landing, type, edit path and slab edge under names and habits they know | Eye |
| U3 | Someone who comes from Profile Builder or S4U | Build along a line, edit the path, use own profiles and components | Eye |
| U4 | An avid SketchUp user | Feel it is part of SketchUp: groups, double-click, right-click, Move, Scale, typed sizes, Ctrl+Z | Live, Eye |
| U5 | Someone on an old, slow computer | Work without waiting | Tests, Live |

### How it must feel

| # | Rule | Check |
|---|---|---|
| E1 | Simple and intuitive. Drawing and editing happen in the model. The panel is only for sizes, types and materials | Eye |
| E2 | Double-click changes a thing, a right-click shows what else it can do, a click outside finishes | Tests, Live |
| E3 | One plugin, one toolbar, one menu, one panel, one Edit button for everything | Tests |
| E4 | The screen always says what to do next, and which keys work | Eye |
| E5 | Tools follow the way Revit and Profile Builder do it, unless SketchUp has its own way | Eye |
| E6 | A help file with pictures comes with it and is kept up to date | Script, Eye |

### Foolproof

| # | Rule | Check |
|---|---|---|
| F1 | A mistake never damages the model. What can not be built is refused before anything is touched | Tests |
| F2 | Everything can be undone with Ctrl+Z, one step for one action | Tests, Live |
| F3 | Nothing is lost silently. Work done by hand is never redrawn without asking. Deleting a stair asks about its railings | Tests |
| F4 | Every solid is really solid, with no stray pieces, folds or rails that run too far | Tests, Live |
| F5 | Every refusal says in plain words what is wrong and what to do about it | Script, Eye |
| F6 | An undo while a tool is open does not close the tool | Script |
| F7 | No button without its picture, no command that does nothing, and none that the help leaves out | Script, Tests |
| F8 | An older separate JNR Stair or JNR Railing can not run at the same time | Script, Tests |
| F9 | It copes with nonsense: wrong numbers, wrong clicks, double presses, copies, locked, scaled and mirrored groups, files saved half way | Tests |
| F10 | What SketchUp hands back is checked. A new group is made with `JNRStairRailing.new_group` | Script, Tests |

### Future-proof

| # | Rule | Check |
|---|---|---|
| P1 | Runs in SketchUp 2020 (Ruby 2.5) and in newer versions. No newer Ruby is used | Script, Tests |
| P2 | The panel and help work in the browser of SketchUp 2020 (Chrome 64) | Script, Live |
| P3 | Needs no internet | Script |
| P4 | Runs no other programs and no code from files | Script |
| P5 | Every file can be read by Ruby | Script |
| P6 | Stairs and railings from every earlier version open, look the same and can be edited. New settings start at the old behaviour | Tests |
| P7 | Saved names are never changed (section 2) | Script |
| P8 | The user's library lives outside the plugin folder, so an update never deletes it | Tests |

### What the user decided

| # | Rule | Check |
|---|---|---|
| D1 | No building code limits. Everything is freely editable. Codes are only compared behind the small **?** | Tests, Eye |
| D2 | Stairs, ramps, railings and slab edges are real groups and components, on their own tags | Live |
| D3 | Types, profiles, splits, joins and trims are saved, can be reused and changed later | Tests |
| D4 | The user controls which edge gets a slab edge or a railing, and each side separately | Tests |
| D5 | Rails, posts and balusters can be trimmed, extended, offset, split and joined, with mitres at every joint | Tests |
| D6 | Stairs, ramps and railings can be made from drawn lines and faces | Tests, Live |
| D7 | It must work together with JNR Align | Live |
| D8 | JNR Align's files are not changed without asking | Eye |
| D9 | Ramps work the Revit way: the slope in the type sets the length. Another length means another type | Tests |
| D10 | One edge of a run or landing can be lined up with a wall, line or guide, as in Revit. Only that part moves when it can | Tests, Live |
| D11 | Curves show no lines between their parts. Corners, and a stair that meets its landing, keep theirs | Tests, Live |
| D12 | Arrow keys and Shift hold a direction in every tool that draws or drags, as in SketchUp | Tests, Live |
| D13 | The bar at the bottom of the panel always says whether what was typed is in the model. Apply, Enter and going back to the model all apply it, Esc puts the old value back | Tests, Eye |
| D14 | Sizes are shown and typed in the units of the model, and worked out in mm. Texts in the code say mm, and `Units` (Ruby) and `inUnits` (panel) change them on the way out. A number that only makes sense in another unit is asked about, never used as it is | Tests |
| D15 | Every number shown is measured on what is built. `audit_test.rb` compares the finished parts with sums of its own, not with our formulas | Tests |
| D16 | Update from file reads the whole file first. A wrong, damaged or incomplete one is refused, and an older one is asked about | Tests |
| D17 | Two stairs can be combined whatever their heights are. The difference is solved, shown and told before the click, not refused. All steps are equally high | Tests, Live |
| D18 | Balusters and posts end on the surface they meet and are cut to its slope. Nothing sticks out and nothing runs through. Only the user's own components go in a little, as they can not be cut | Tests, Live |
| D23 | A post stands on one surface: a landing or one step. It moves just enough for that, and a rail it cuts off ends in it. The user can choose the step below, or the edge itself, where it passes the landing. When there is no room the panel says so and offers how far to move in. `clear_test.rb` probes every post and baluster inside the finished stair | Tests, Live |
| D24 | Where rails step up or down beside a post that covers them, they end in that post, each at its own height. Without such a post an upright joint with the profile of the rail takes it up. Never a plain block. Both ends of a cut are the same outline, point by point. A post is as high as the rail at that post. At a corner post the point of a mitre never comes out of the post: there the rails end inside it. `joints_test.rb` checks every rail end | Tests, Live |
| D25 | How far the top rail goes past the first and the last post are two numbers, and the first, last and corner posts are switches: in the type, and for one railing under Posts and ends | Tests |
| D27 | Types are made (with Duplicate only), named and deleted in one place for stairs and railings, `shared/types.rb`. A copy redraws nothing. A name is never taken twice and never changed silently. What is still being typed goes to the copy, not to the old type. A value goes to the type it was typed for. Several selected at once are treated together, and different types are never changed by accident. After an undo the next one uses the type from before. `types_test.rb` | Tests, Live |
| D28 | Under the top rail a post ends on the underside of the rail, cut to its slope, and the rail covers an end post to its far side. `test_post_tops` | Tests, Live |
| D29 | A railing on a drawn line stands on the surface that is really below it, up to 500 mm lower, cut to its slope (`rail/ground.rb`). It can be switched off for one railing. Further down is another floor. With Stand on a face the user picks any face at any distance, can pick again or let go at any time, and the posts follow that face when it moves. Posts on the steps of a stair stay there. A new railing on a line goes to the side that has a floor | Tests, Live |
| D30 | Directions and offsets are the same on both sides of a stair: the front of a profile faces out, a plus rail offset goes out. `direction_test.rb` | Tests |
| D31 | It works together with JNR Trim & Extend. Trimming a railing changes its setting. The end of an open line that is moved afterwards wins over an older trim there, and the panel says so. Two lines trimmed to a corner are one line, also as a profile, with or without a face. A railing stays on its drawn line when trimming replaces that line by another one. `partner_test.rb` | Tests, Live |
| D32 | Where a rail turns a corner into a slope, it is level just as long as the cuts need, and bends into the slope after that. So both cuts are the same outline, with and without a corner post. Posts, floors and heights stay. Only a sharp turn on a part too short for the cuts can be some mm off. `slope_corner_test.rb` | Tests, Live |
| D33 | At a face the post stands in front of it and touches it. A railing on a drawn line that is taken on to a face goes there as a whole, with posts and balusters. On a stair, or by a typed length, only the rails go on, as there may be no floor. `wall_test.rb` | Tests, Live |
| D34 | Balusters up to a face (`rail/reach.rb`) is Stand on a face for the tops of the balusters. Rails and posts stay. Only what is under the face changes, and it follows that face. Where all tops then lie at one height above the rail, the user is asked whether to save it as a new type with that Top offset. The old type is never changed. `reach_test.rb` | Tests, Live |
| D35 | The railings on both sides of a stair line up. A landing post stands as far back from the step as the railing is from the edge, which is where a corner post stands. Where one side has no room to slope up to a run, both sides change height in the post (`uneven` in `rail/kernel.rb`). This follows from the stair, not from the other railing. Match the other side copies type, offsets and posts, never trims. `pair_test.rb` | Tests, Live |
| D36 | A baluster beside a run or a post never nearly touches its neighbour. No opening gets wider than asked for. `pair_test.rb` | Tests |
| D26 | A path drawn on past the stair is built, and the panel says that there may be no floor under it | Tests |
| D37 | The line of a railing on a stair or ramp lies flat while it is changed, at the height of the upper floor, over dashed guides of the stair. Only its place in plan counts. What was not moved keeps its place on the stair, so the rest of the railing stays the same. What is drawn on from the top stays on the upper floor, also back along the opening (`f` in a point of the path). A path that passes over itself, and a line the user drew, keep their heights. `sketch_test.rb` | Tests |
| D38 | Hide everything else and View from above (`shared/focus.rb`) work while something is being changed. Both go back whichever way the user leaves, also in a file that was saved meanwhile | Tests |
| D39 | Last step at floor level is a setting of one stair (`stair/last_step.rb`, `Kernel.tail`). The type only says how a new stair starts. The step is made as one more landing, so it joins, hides its seams and gets ground edges like any landing. A stair of an older version keeps what its type said. `last_step_test.rb` | Tests |
| D40 | A railing ends on the last step or one step further on the upper floor (`rail/top_end.rb`). A level part at the top that is shorter than 450 mm has one post | Tests |
| D19 | Where parts of a stair touch and make one flat surface, the line between them is hidden (`seams.rb`). The parts stay separate, whole solids. Lines where the material or the direction changes stay | Tests, Live |
| D20 | Every riser is one whole face, the last one below a landing too, whatever the slab thickness. Parts leave no slot between them and never overlap | Tests, Live |
| D21 | A steel or wood stair stays inside the width of the stair. Its parts are whole solids that touch and never overlap, on straight, L and U stairs. At odd angles a small overlap of supports is allowed | Tests, Live |
| D22 | Supports use the same profile library as rails and nosings. Concrete stairs are not changed by any of it | Tests |
| D23 | A winding stair is outlines worked out from a few numbers (`stair/wind.rb`), so it is built, checked and followed like a stair from faces. The numbers are kept in `wind`. Changing its faces by hand drops them. |
| D41 | A surface that twists is made of narrow strips, level from side to side, that turn with the steps (`Shape.ruled`). Its lines are soft, and it is never cut into triangles at random. | Tests, Live |
| D42 | Where steps turn, a railing goes straight from corner to corner and is never lower than the steps ask for. On a tight inside it rises at the corner post (`Shape.even`). | Tests, Live |
| D43 | A railing type can be made from selected parts (`rail/parts.rb` works out what they are, `rail/from_parts.rb` reads and saves). The parts are never changed. It says what was found, what was left out and what was assumed, and refuses in plain words what is no straight, level piece. A plain bar becomes a profile, and one that exists already is used again. Anything else becomes a component. A type that was built and read back is the same type. `parts_test.rb` | Tests, Live |
| D44 | A post can be a component of the user's own (`post.comp`). It is stretched in height only, counts as a box for all sums, and goes into the rail without coming out of the other side. The posts in between can be another kind (`mid_shape`, `mid_comp`, `mid_up`), with a size and height of their own. Empty means all alike, as in a type from before. `parts_test.rb` | Tests, Live |
| D47 | A component in a type is found by its name, or by the name it had before the user renamed it (`known_as`). One that was deleted is fetched from the user's library, or the panel says that it is gone and plain posts take its place. A component that holds a stair or railing is refused. `parts_test.rb` | Tests, Live |
| D49 | The panel has a simple view and a full one (`JNRrare`, `panel_all`). A setting is only left out of the simple view when it is at its usual value. The full view has everything. `panel_check.py` compares them | Script, Tests |
| D50 | The commands under Check and finish are in one list, `JNRStair::FINISH`: the menu, the right-click menu and the help check use the same names. New ones go there, not on the toolbar | Script, Tests |
| D51 | Geometry for headroom, openings, walls underneath, amounts and drawings is in `flat`, `treads`, `under` and the first half of `drawing`, in mm and without SketchUp calls. `flat_test.rb` compares it with points in a grid | Tests |
| D52 | Something of the user's own model is changed in one place only: `Opening.cut`. It is never done to a locked floor or one with copies, it is one undo step, and it stops before anything is erased when the floor was not divided | Read |
| D53 | Walls under a stair remember their stair (`'walls'` on the group) and are made again when its stamp changes. When there is no open space any more they stay, and nothing is reported from an observer | Tests |
| D54 | A gate is a railing of its own on a line. Whether it fits is checked before anything is changed | Tests |
| D55 | The stair check only reads. Building codes are behind a "?" there as well and count for nothing in its result | Tests, Read |
| D56 | Pictures of types are drawn from the type itself, and only sent to the panel while they are shown (`gallery`) | Tests |
| D57 | The settings bar (`shared/bar.rb`) is drawn in the view while a command runs. It is never a window, so the keyboard stays with the drawing. A tool gets one by having `settings_bar`; no other setting may be only there. `bar_test.rb` | Tests, Live |
| D58 | A click, Enter or Esc that belongs to the bar never reaches the tool. Enter and Esc first close the setting being typed | Tests |
| D59 | The bar has only what is needed while drawing, as Revit's Options Bar: finish, stop, type, line, offset, width, height and automatic landing. It is one row in a view of 1200. Offset and free landing are only in the bar, so they do not work while it is off | Tests, Read |
| D60 | Your own number of risers is kept as `'steps' => { 'n', 'h' }`, the same record combined stairs use, so older versions read it. It holds until the height or riser rule changes. Too few or too many is refused with the range that fits | Tests |
| D61 | A railing in the centre of its line has `'center' => true` in its `source`. `Builder.on_line` is the only place that turns that into an offset of 0, and its own side offset is added to it. JNR Align and Trim & Extend go through `Builder.lay`, so they need no change | Tests |
| D62 | `flight` in the record of a stair or ramp is its own rise between landings, 0 for never. `Kernel.rested` puts it in the type, and everything that divides runs goes through it. A landing the plugin adds is always said, and shown before (the box at the pointer) | Tests |
| D63 | Posts in between and balusters are spaced between where the posts really stand, not between the ends of the parts of the line. So they are at the same places on both sides of every run. `same_test.rb` | Tests, Live |
| D64 | A run that is placed by hand snaps in line with the run before it, and the landing between them has square corners (`Kernel.squared`). While drawing, edges of other stairs and railings only count at the height that is drawn | Tests, Live |
| D65 | Trimming or extending a railing never moves its posts, balusters or brackets. The rail follows the end, balusters go on in a part that is added, and a post comes each time the post distance is reached, counted from the last one. `posts_move` in `spec` is the user's choice to have them move with the end. `stay_test.rb` | Tests, Live |
| D48 | Taking back a run is one undo step, and drawing goes on at once. The height, type, railings and lock stay. With one run left the stair stays until the new one is placed. A stair that changes or goes away while it is drawn, as with an undo, is read again. `back_test.rb` | Tests, Live |
| D45 | The type holds how a railing looks, one railing holds where it stands. What one railing has of its own is only kept when it differs from the type, says "Only this railing", and has a link back (`Panel::OWN`). `as_built` turns it into a type | Tests, Live |
| D46 | The two bends at the end of a handrail are whole pieces of their own, cut on the mitre. Without a post there it only turns down (`Kernel.tips`) | Tests, Live |
| D44 | A line of the user's own on a winding stair is kept by how far it is along the edge, from corner to corner, and follows any change (`rail/carry.rb`). One that is only the edge is dropped, and the railing is an ordinary one again | Tests, Live |
| D43 | Everything with numbers can be dragged too, with the name of each number beside its handle (`EditTool`, `WindEdit`). | Tests, Live |
| D24 | Storeys (`stair/storeys.rb`) are stairs of their own with a shared `storey` record. The one that was changed leads, in the same undo step. A copy the user makes of one storey stands on its own, a copy of all is a set of its own. |
| D25 | A live stair stays a group. IFC works with groups, and in SketchUp 2020 a component would lose its IFC type. One component is made only when asked, around the stair and its railings, which stay groups inside. |
| D26 | An outline of a landing that no longer fits is kept but not used, and the panel says so. A stair is never refused because of it. |
| D27 | Notes are in a dictionary of their own, `JNR_Notes`, with readable names, so that SketchUp's report can list them. They never cause a rebuild. |
| D28 | Step numbers, the walking line and the UP arrow are left to JNR Text Editor, which has them and follows our stairs. |

### How the work is done

| # | Rule | Check |
|---|---|---|
| W1 | Audit and stress-test before every delivery, in the model too and not only in pictures | Live |
| W2 | Never test in the user's own model. Use a copy with "test" in its name, in a separate SketchUp window | Eye |
| W3 | Say honestly what was tested and what was not | Eye |
| W4 | For a big change, show the plan first. Give suggestions and opinions, not only what was asked | Eye |
| W5 | Files in the user's folders are not deleted without a yes | Eye |

---

## 2. Names that are saved in models

Do not rename or remove these. Adding is fine. (Script: C1)

| What | Where | Used by |
|---|---|---|
| `spec`, `host` | `JNR_Stair`, on the stair or ramp | Railings, Align, Trim & Extend, Text Editor (`type`, `height`) |
| `spec` with `source.kind` (`stair` or `path`) and `source.stair` (persistent id) | `JNR_Railing`, on the railing | Align, Trim & Extend, Text Editor (`type`, `source`) |
| `edge` | `JNR_Stair`, on a slab edge (no `spec` there) | Align |
| `part` | `JNR_Railing`, on post and baluster definitions | Align |
| `absorbed` (list of `stair` and `map`) | `JNR_Stair`, on a stair that another was combined into | Railings |
| `id` of each run in `host` | `JNR_Stair` | Railings |
| `beside` in `host` (mm a stringer takes on the left and right) | `JNR_Stair`, steel and wood stairs only | Railings |
| `editing` | `JNR_Stair` or `JNR_Railing`, while the line or faces are open. Its parts are hidden until it is closed | Both sides, Trim & Extend |
| `last` in `spec` (`on`, `t`, `len`) | `JNR_Stair` | Stairs. In `host` the last run simply is that much longer |
| `posts_move` in `spec` | `JNR_Railing`: posts move with a trimmed end. Without it they stay | Railings |
| `onto` in `spec` | `JNR_Railing`: ends on the upper floor | Railings |
| `flat` | `JNR_Railing`, beside `editing`: the height of a line that lies flat | Railings |
| `away` | `JNR_StairRailing`, on the model while other things are hidden | Both sides |
| `source.line` (ids of drawn edges) | `JNR_Railing` | Railings |
| Names in `Slab.lines` | In `edge` | Slab edges |
| Tags `JNR-Stairs`, `JNR-Railings`, `JNR-Slab edges` | Model | The user |
| Modules `JNRStair`, `JNRRailing`, and `JNRRailing::Store.host(model, railing, spec)` | Ruby | Align |
| `stair_types.json`, `railing_types.json`, `profiles.json` | `%APPDATA%/JNR/Library` | The user's library |

---

## 3. Rules shared by all JNR extensions

The numbers are those of `jnr_align/rule.md`.

| # | Rule | Check |
|---|---|---|
| S1 to S3 | The group's transformation is the only record of its place. A move by SketchUp or another extension survives the next rebuild | Tests, Live |
| S4, S5 | What follows something else stores its persistent id, and catches up by itself | Tests |
| S7 | One action is one undo step | Tests, Live |
| S8 | Updates join the step before with `start_operation(name, true, false, true)`. The third argument is never true | Script |
| S9 | Observers change nothing. They start a short one-time timer, with a flag against triggering themselves | Script |
| S10 | After an undo or redo nothing is changed. Exception: rule 16 in section 4 | Tests |
| S11 | `Sketchup.undo` is not called. Exception: rule 16 in section 4 | Script |
| S12 | No operation inside another one | Script, Tests |
| S13 | Only write to our own dictionaries | Script |
| S14 | Store numbers as Float, never as Length | Tests |
| S16 | `onCancel` with reason 2 is an undo: keep the tool and its work | Script |
| S17 | Check `valid?` before using something kept from an earlier event | Tests |
| S18 | No `select_tool` from an observer or timer. Exception: rule 15 in section 4 | Eye |
| S19 | Compare lengths as numbers, with `to_f` | Eye |
| S20 | Everything in our own modules. Nothing in `JNR`, no globals, no changes to Ruby or SketchUp classes | Script |
| S22, S23 | Call Align only through `api.rb`, after checking `API_VERSION`. Keep things in place with `guard`. Work without Align too | Script, Tests |
| S25, S26 | Tests only in a test copy. Aborting an operation does not always undo everything | Eye |
| S27 to S32 | Nothing heavy while the mouse moves. Redraw only when something changed. Draw many lines in one call. Go through all edges at most once | Tests, Eye |

---

## 4. How stairs and railings work

1. Runs, landings, ground edges, kerbs, rails and posts are redrawn from `spec`. Nothing may move them alone. Both sides tell Align so, in `join_align`.
2. A railing remembers its stair by id and itself (`source.self`). Position is only used to match copies, never first.
3. Railings catch up in a timer, joined to the step before. After an undo, waiting updates are dropped.
4. A slab edge follows its edges: by name on a stair or ramp, by persistent id elsewhere. Moved by itself, it stays until an edge moves. If the edges are gone, it stays. It waits while a group is open.
5. Cuts, joins, trims and settings of one piece are kept in `edge` or `spec`, never only in the shape. A piece changed by hand (`sign`) is not redrawn without asking.
6. A run keeps its `id` for life. New runs get a number nobody had. Railing paths are kept by run id.
7. When stairs are combined, the lower one stays. `steps` in `spec` (`n`, `h`) keeps the landing where they met. It only counts while the height is still `h`. Its railings are joined in the same undo step (`join_up`). A railing with its own path does not take up a side.
8. A shape or path that can not be built is refused before the model is touched.
9. Never call `abort_operation` in a step that joins the one before. SketchUp then cancels both, and the user's change is lost.
10. A stair from faces has `shape` in `spec`. Its `host` has no runs. Code that needs runs checks that first.
11. A railing on a drawn line follows it until its own path is edited, the line is erased or it is a copy.
12. Scale and Flip become real sizes in a joined step. No group keeps a scale.
13. Deleting a stair asks once about its railings. Exploding or combining it does not.
14. A double-click opens a railing on its line, and a stair from faces on its faces. They are read when the group is closed. While a group is open, places are those of the model, so use `edit_transform`. A file saved in between is put right when opened. An opening that fails is not tried twice.
15. Any other stair or slab edge is closed again and its tool starts, only while SketchUp's Select tool is active.
16. Opening and closing are undo steps of their own. When an undo ends inside such a group, `skip_step` undoes once more.
17. A stair starts at the height that is clicked, unless a Bottom was set in the panel. A click that touches nothing, in a front view,
    counts as the ground. A top that was pointed at (Ctrl) or typed in the panel stays for that one stair.
18. A face that SketchUp folds when a line is moved up or down is still one step. `remember` keeps which lines were really there.
19. The two sides stay apart: `stair/` and `rail/` each have their own store, builder and tools. What both need is in `shared/`. The toolbar, menus and start are in `commands.rb`. (Script: K1, K2)
20. The panel is one window with two pages. It shows the page of what is selected, open or being drawn. Both pages may use the same names, because only one is in the document at a time.

---

## 5. Problems found, and what is still open

| # | Problem | Status |
|---|---|---|
| 1 | Align could move one run inside an open stair | Fixed, with `guard` |
| 2 | A railing took the wrong stair after stairs were spaced | Fixed, by id |
| 3 | A stair selected with its railing crept on each Align | Fixed in Align 1.5.0 |
| 4 | Undo closed tools or dropped a drag | Fixed |
| 5 | Align Top put a stair one step too high | Fixed in Align 1.9.0, which uses the floor heights |
| 6 | Align Bottom used the underside when a slab or ground edge hangs below the floor | Fixed in Align 1.9.0 |
| 7 | A railing whose stair was deleted could not be moved with Align | Fixed in Align 1.9.0 |
| 8 | Align did not move the open faces of a stair, and a click on an open railing line lost the changes | Fixed in Align 1.9.1, by us. The note is in section 6 of `jnr_align/rule.md` |
| 9 | One Ctrl+Z after a stair edit seems to do nothing, because it passes the double-click | Open, harmless |

**What Align uses of ours.** Align 1.9 changes the width, height, step depth, side, height and ends of stairs and railings
with our own code. Do not rename or change the meaning of: `Store.stair?`, `.railing?`, `.spec`, `.type_of`, `.host`,
`Kernel.layout`, `Kernel.rebalance`, `Kernel::LIMITS`, `Builder.build(group, spec, type)`, `Builder.lay`, `Ends.ask`,
`Panel.leave`, `Panel.lowest`, and in the layout `runs` (`s d e len z0 z1`), `landings` (`poly z`), `width going riser height
count ramp`, `list` (`p q za zb d skip`), `rails` (`rail pts closed`), `posts` (`p z0 z1`). (Script: C2)
After a change to any of these, run `JNR::AlignDistribute::Tests.run_stairs` in a test copy.

**What Trim & Extend uses of ours.** Version 1.1.0 changes the record and calls: `Store.spec`, `.type_of`, `Builder.lay` (`list`, `rails`),
`.build(group, spec, type)`, `Builder.pt([x, y, z])` on the railing side, `Ends.ask`, `ends` with `plane`, `face` and `fpath`, for balusters `Reach.with`, `.offer`, `.ask`, `.apply` and `reached` of a layout, and for slab edges
`SlabBuild.world`, `.spec`, `.shapes`, `.set_end`, `.build`, `.ask`, `.free` and `Slab.clean`. It lets the user trim lines inside an open group only while
`editing` is set on it. (Script: C3) After a change to any of these, run `JNR::TrimExtend::Tests.run` in a test copy. Neither needs the other.

**Changing Align or Trim & Extend.** Only when the user says so. Write what and why in section 6 of `jnr_align/rule.md`, keep the old files
in its `_to_delete` folder, and check first that no other session changed it meanwhile.

---

## 6. Live check in SketchUp

Use a copy with "test" in its name, in a separate window.

1. Install over the older versions, restart. There is one toolbar, one menu, and no message about older versions.
2. Open a model made with an older version. Every stair and railing looks the same and can be edited.
3. Draw a stair from a lower to an upper floor: click the start, or press Ctrl and click the upper floor first.
   Draw one with a turn, add railings, double-click a railing, draw its line longer, click outside. Undo and redo each step.
4. Erase part of the line, then all of it. A gap is made, then the railing stays and says why.
5. Double-click the stair and drag it. The railings follow. Undo it.
   Press Tab in the handles. Line up a side, an end and a landing with a wall, a line and a guide. Undo each.
6. Make a stair from faces, double-click it, add a face, click outside.
7. Scale it, flip it, copy it with its railings, delete it, explode it.
8. Three stairs with railings: align, space evenly and undo each with JNR Align. Every railing stays on its stair.
9. Start Align while a stair has its handles. Line up an open railing line and an open stair face.
   Run `JNR::AlignDistribute::Tests.run_stairs`.
10. With Trim & Extend: end a railing on a wall, move the wall, undo. Open a railing and trim its line to a corner. Trim a drawn line that a railing follows.
    Place an outline, trim it, and choose Replace with a face. Run `JNR::TrimExtend::Tests.run`.
11. Select a stair, then a railing, with the panel open. The page changes by itself, and the switch at the top works.
12. Do step 3 inside a group that is moved and turned.
13. Every part is solid. Twenty stairs with railings are made in a few seconds.
14. Open the help from the toolbar and from the panel. All pictures show.

## 7. Look and judge

1. Do U1 to U5 yourself, without the panel, reading only the box on the screen.
2. Is every message short, in plain words, and does it say what to do?
3. Is there a way to do it with fewer clicks, or with a tool SketchUp already has?
4. Does the help still match every command and key?
5. Has this file been updated: the version, section 2 for new saved names, section 5 for what is open?
