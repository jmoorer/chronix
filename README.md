# Chronix

Third-person telekinetic sandbox. Pick a kinesis, tear through a dusk city, and throw cops into each other.

**Play:** [jmoorer.github.io/chronix](https://jmoorer.github.io/chronix/)

## Controls

| Input | Action |
|-------|--------|
| WASD | Move |
| Mouse | Aim / look |
| LMB | Push (hold to charge) |
| RMB | Grab / throw |
| Space | Jump |
| Shift | Dodge (dash on ground, blink in air); hold to boost while flying |
| F | Toggle flight |
| R | Mass lift |
| Q | Meteor slam |
| E | Bullet shield |
| Mouse side button / double-tap direction | Dodge |
| Middle mouse / Tab | Toggle lock-on |
| Esc | Pause |

## Dev

Godot **4.7.2**. Open `project.godot` in the editor, or:

```bash
godot --path .
godot --headless --path . res://tests/smoke_test.tscn
```

Web export (threads off — works on GitHub Pages):

```bash
mkdir -p build/web
godot --headless --path . --export-release "Web" build/web/index.html
```

Push to `main` runs the smoke test and deploys the web build to GitHub Pages.
