"""Generate all the game's closed, flat-shaded meshes in background Blender."""

import sys
from pathlib import Path


def build():
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import animals
    import objects
    import study

    for group in (study, animals, objects):
        for model in group.models:
            model()


if __name__ == "__main__":
    build()
