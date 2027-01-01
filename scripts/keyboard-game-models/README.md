# Keyboard game models

From the repository root, run `blender --background --factory-startup --python-exit-code 1 --python scripts/keyboard-game-models/build.py` with Blender 5.3.1. This regenerates the models listed in each module’s `models` tuple, including the passenger airplane, in `Products/IdleScreenApp/KeyboardGame/Resources/Meshes/`. Ant, Apple and Whale now ship as separate JSON meshes alongside the newer first-letter pictures. The build skips their original Blender studies so it preserves the revised art. The app also ships `hand.png` in that folder. It holds 51 frames of the pointing glove in six columns of 208-pixel tiles. The Blender script leaves it alone.

The models face negative Y with Z up. Each part is a closed shell. Parts can overlap at joints. Blender checks winding and volume, triangulates the faces and checks for intersections within each shell. Keep each model between 80 and 400 triangles.

Coordinates are in thousandths of a Blender unit. Face indices start at zero. Each triangle has a material index into the renderer’s palette. Yaw and pitch give the resting pose in degrees. Call `mark_eye()` immediately before each pupil face so the tests can check which pixels remain visible during the swing.
