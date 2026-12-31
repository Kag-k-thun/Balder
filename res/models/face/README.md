# Face

The bust of a woman with the 52 face shapes of ARKit (morph targets), made from the assets of
[MakeHuman](https://static.makehumancommunity.org/about/license.html), all of them under **CC0 1.0**:

| What | From |
|---|---|
| the body and its targets (`african-female-young`, `universal-female-young-averagemuscle-averageweight`) | `src/mpfb/data` of [mpfb2](https://github.com/makehumancommunity/mpfb2) (`LICENSE.ASSETS.md`) |
| the shapes of the face, by Mika Suominen | [Faceunits 01](https://static.makehumancommunity.org/assets/assetpacks/faceunits01.html) |
| the skin, the eyes, the teeth, the tongue, the brows and the lashes | [MakeHuman system assets](https://static.makehumancommunity.org/assets/assetpacks/makehuman_system_assets.html) |

`face.py` puts them together, and writes `Face.gltf`, `Face.bin` and the textures from those archives extracted. Its clips
weigh the shapes, no joint moving it: `Idle`, `Talk` and `Expressions`.
