# The render graph

The passes of a frame are not chained by hand. Each one is declared with the resources it reads and writes, and the
render graph of the window (`VulkanPipeline`) derives:

- the order the passes are recorded in, and the order their subpasses are submitted in;
- the barriers between the passes recorded in the same command buffer: stages, accesses and layout transitions;
- the semaphores between the subpasses, each awaited at the stages that read what the other one wrote;
- the memory of the images the graph owns, shared by the images no pass uses at the same time.

The graph is a scheduling layer: `VulkanSubpass`, `DrawSubpass` and `ComputeSubpass` stay the execution layer, each
recording its passes in its command buffer and submitting it.

## Subpasses and passes

A **subpass** is a command buffer submitted once per frame (a render target of its own for a `DrawSubpass`). A
**pass** is something recorded in a subpass, a raster pass drawing in its render pass or a compute pass dispatching
outside of it. A subpass holds several passes: the deferred subpass of a scene records its cull pass, its g-buffer, its
depth pyramid, its late cull pass and its late g-buffer, and its compose subpass its composition and the passes of its
post-process chain.

```
let dmut pipeline = window:.getVulkanPipeline ();
pipeline:.registerSubPass ("deferred", alias subpass);

pipeline:.declarePass (GraphPass (name-> "cull",
                                  submission-> "deferred",
                                  kind-> PassKind::COMPUTE,
                                  uses-> copy [ResourceUse (resource-> "draws", usage-> Usage::STORAGE_WRITE)],
                                  recording-> (&self:.recordCull)?));

pipeline:.declarePass (GraphPass (name-> "gbuffer",
                                  submission-> "deferred",
                                  uses-> copy [ResourceUse (resource-> "draws", usage-> Usage::INDIRECT),
                                               ResourceUse (resource-> "albedo", usage-> Usage::COLOR_ATTACHMENT),
                                               ResourceUse (resource-> "depth", usage-> Usage::DEPTH_ATTACHMENT)],
                                  recording-> (&self:.recordGbuffer)?));
```

- `recording` is called while the subpass is recorded, after the barrier of the pass; `getCurrentFrame` and
  `getDrawingCommandBuffer` of the subpass give the frame and the command buffer. A pass without a recording emits the
  `onDraw` signal of its subpass (the pass of the screen, drawing the widgets).
- A `DrawSubpass` begins its render pass for its first raster pass, clearing the attachments, ends it before a compute
  pass or a barrier, and begins it again for the next raster pass, loading them. Its `onPrepare` signal is emitted
  before any pass, to lay out what the passes draw.
- The pass of the screen, `SCREEN`, is declared by the pipeline and recorded last; `readOnScreen (name)` makes it read
  an image a widget shows (the output of a scene).

## Resources

| Declaration | Owner | Barriers |
|---|---|---|
| `importImage (name, texture)` | the declarer, one image per frame in flight | memory barriers and layout transitions |
| `importBuffer (name)` | the declarer | memory barriers, the buffer itself is not needed: a name can stand for the buffers of several batches |
| `createImage (name, ImageDesc (...))` | the graph, for one frame | memory barriers and layout transitions, starting from `undefined` each frame |
| `createImage (name, ImageDesc (persistent-> true, ...))` | the graph, one image for every frame (a history) | memory barriers and layout transitions, starting each frame in the layout the frame before left it |

The graph allocates a transient image while an enabled pass uses it. `getTexture (name)` returns its texture for the
frames recorded from now on; a pass binds it when it is recorded, its texture changing when the memory is shared
differently. Two transient images share memory when no pass uses both at the same time: their lifetimes, from the first
to the last pass using them in the order the passes are recorded, do not overlap. The GPU may run two subpasses no
dependency orders at the same time (the deferred and the shadow maps), so the memory of an image is in use over the
passes of those subpasses too (`ResourceLifetime::aliasFirst` and `aliasLast`). The framebuffers of a `DrawSubpass::toImages` are created by the graph once its attachments are
allocated, in the order of the attachments of its first raster pass.

A persistent image keeps its content from a frame to the next: one image (`OutputTexture::shared`) every frame slot
reads and writes, never sharing its memory, allocated again when its description changes, its content undefined until
a pass writes it. Its first use in a frame waits for its last use in the frame before, which the frames submit in the
same queue: the passes using it are in one subpass, `compile` refusing a graph where two subpasses use it unless it is
declared `acrossSubpasses`, for a device submitting them all to one queue. `--graph` draws it bold.

### Usages

| Usage | Pass | Stages | Layout of a color / depth image |
|---|---|---|---|
| `COLOR_ATTACHMENT` | raster | color attachment output | shader read only, left by the render pass |
| `DEPTH_ATTACHMENT` | raster | early and late fragment tests | depth read only, left by the render pass |
| `SAMPLED_FRAGMENT` | raster | fragment shader | shader read only / depth read only |
| `SAMPLED_COMPUTE` | compute | compute shader | shader read only / depth read only |
| `STORAGE_READ`, `STORAGE_WRITE`, `STORAGE_READ_WRITE` | compute | compute shader | general |
| `FRAGMENT_WRITE` | raster | fragment shader | buffers only (the voxels the triangles cross) |
| `INDIRECT` | raster | draw indirect | buffers only |
| `VERTEX_READ` | raster | vertex shader | buffers only |
| `VERTEX_INPUT` | raster | vertex input | buffers only (vertices a compute pass wrote) |

A pass may use a resource several ways (`INDIRECT` and `VERTEX_READ` of the same commands), in the same layout. A
`STORAGE_WRITE` overwrites the image, which is transitioned from `undefined`.

## Order

A resource written by several passes is written in the order the passes are declared, and a pass reads what the last
of them declared before it wrote; the pass of the screen comes last. So a read depends on the last write before it,
and a write on the last write and the reads since. `declarePass (pass, before-> name)` declares a pass before another
one: the shadow map of a scene, declared when a light starts casting shadows, is declared before the composition that
reads it.

The passes of a subpass are recorded in the order of their declaration, and the subpasses submitted in the order of
their dependencies: a subpass comes before the subpasses reading what it writes, and the subpasses nothing orders keep
the order of their first pass. Two subpasses depending on each other are refused.

Between two subpasses, the graph creates a semaphore per frame in flight, awaited at the stages of the reads. The
subpasses depending on no other one wait for the transfers of the frame at every stage, and the screen waits for the
subpasses nothing reads, so awaiting the screen awaits the whole frame.

## Conditional passes

- `enablePass (name, false)` disables a pass: it is not recorded, its uses do not exist, and a subpass left without
  passes is not submitted. A scene enables its cull pass with the culling on the GPU, and its depth pyramid and late
  passes with the occlusion culling.
- `ResourceUse (..., optional-> true)` is dropped when no pass wrote the resource before it in the frame, or when the
  resource is not declared: the composition reads the shadow map only while a light casts shadows.
- `removeSubPass (name)` removes a subpass and its passes; the subpass is still used by the frames in flight and is
  retired.

A change is compiled at the next frame, every subpass being recorded again. A declaration made of several changes is
made between `Window::lockFrame` and `unlockFrame`, so no frame compiles it half done (see `Scene::configure`).

## Exporting the graph

`VulkanPipeline::exportGraph ()` returns the graph compiled last as a configuration, to dump in json: the subpasses in
the order of their submission, the passes (the disabled ones too) with their uses and the barriers recorded before them,
the semaphores between the subpasses, and the resources with their lifetime and their memory. The demo writes it with
`./demo --graph graph.json`, `X` writing it again (after `H`, `G` or `O` changed the passes), and `tools/passgraph`
draws it with graphviz, the resources as nodes with `-r`:

```
cd tools && gyllir build
./passgraph ../graph.json | dot -Tpng -o graph.png
```

## The graph of a scene

With shadows, the culling on the GPU (the default when the device allows it), the occlusion culling and the ambient
occlusion (`./demo --shadows --occlusion --ambient-occlusion`), a material blended for the forward pass (`./glass`), surfaces tessellated (`./chalk`), shapes (`./face`), particles
(`./particles`), and instances without a node (`./meadow`):

```mermaid
flowchart LR
    transfers((transfers))
    subgraph skin
        skin_pass[skin]
    end
    subgraph deferred
        cull --> gbuffer --> pyramid --> late_cull --> late_gbuffer --> find_fields --> field_gbuffer --> move_particles --> particle_gbuffer
    end
    subgraph shadow
        shadow_fields --> shadow_map[shadow]
    end
    subgraph local_shadow
        local_shadow_map[local_shadow]
    end
    subgraph occlusion
        depths[occlusion_depths] --> horizons[occlusion_horizons] --> blur_x[occlusion_blur_x] --> blur_y[occlusion_blur_y]
    end
    subgraph forward
        blended[forward]
    end
    subgraph compose
        composition[compose] --> taa[post_taa: resolve, history, sharpen] --> bloom[post_bloom: 6 down, 5 up, 1 added] --> vignette[post_vignette] --> tonemap[post_tonemap] --> lut[post_lut]
    end
    subgraph screen
        widgets[screen]
    end
    transfers -. all commands .-> skin
    skin -. vertex input .-> deferred
    skin -. vertex input .-> shadow
    skin -. vertex input .-> local_shadow
    skin -. vertex input .-> forward
    deferred -. fragment shader .-> forward
    shadow -. fragment shader .-> forward
    local_shadow -. fragment shader .-> forward
    forward -. compute shader .-> compose
    deferred -. compute shader .-> occlusion
    deferred -. compute shader .-> compose
    occlusion -. compute shader .-> compose
    shadow -. compute shader .-> compose
    local_shadow -. compute shader .-> compose
    compose -. fragment shader .-> screen
```

| Resource | Owner | Written by | Read by |
|---|---|---|---|
| `skinned` | imported buffers (the vertices of each frame, see `SkinnedVertices`) | the skin pass, while an instance is skinned | the g-buffers and the shadow maps (vertex input, optional) |
| `draws`, `late_draws` | imported buffers | the cull passes | the g-buffers (indirect, vertices) |
| `cull_state` | imported buffers | both cull passes | both cull passes |
| `hzb` | imported buffer (the depth pyramid) | the pyramid | the late cull pass |
| `gbuffer_*` (7 images: normals, base colour and occlusion, materials, metalness and roughness, emissive colour, velocity, depth) | transient | both g-buffers | the pyramid (depth), the ambient occlusion (depth and normals), the composition (positions rebuilt from the depth, the texels of the maps multiplying the factors of the materials, all but the velocity), the post effects reading them (the anti-aliasing: depth and velocity) |
| `shadow_atlas` | persistent (depth), transient on a device that cannot keep its views (see The views kept) | the shadow map | the composition (optional) |
| `local_shadow_atlas` | as `shadow_atlas` (`atlas` texels on a side, depth) | the views of the point and spot lights, each in its tile | the composition (optional) |
| `shadow_atlas_still`, `local_shadow_atlas_still` | persistent, as the atlas they are named after, when its views are kept | the casters staying still, in the same tiles (see The casters staying still) | the shadow map they are named after (its tiles copied) |
| `occlusion_coarse` | transient (`R32_SFLOAT`, storage, 4 times smaller than the g-buffer) | the coarse depth of the ambient occlusion | the horizons |
| `occlusion_noisy`, `occlusion_rows`, `occlusion_out` | transient (`R16G16_SFLOAT`, storage, `occlusionScale` times the size of the g-buffer) | the horizons of the ambient occlusion, its blur along the rows, its blur along the columns | the blur along the rows, the blur along the columns, the composition (optional) |
| `blended` | transient (`R16G16B16A16_SFLOAT`, a colour attachment) | the forward pass, while a material of the scene is blended | the composition (optional) |
| `particles` | imported buffer (the particles of the systems, on the device only) | the pass moving them, while the scene has a system | the g-buffer of the particles that are meshes, the forward pass (vertices, optional) |
| `fields`, `shadow_fields` | imported buffers (the instances found and the commands drawing them) | the pass finding the instances the camera sees, the one finding those the cascades do, while the scene has a field | the g-buffer of the fields, the shadow map (indirect, vertices, optional) |
| `radiance` | transient (`R16G16B16A16_SFLOAT`, storage) | the composition (the light the camera sees, linear and unbounded) | the first pass of the post-process chain |
| `post_<effect>_out` | transient (`R16G16B16A16_SFLOAT` before the tone mapping, `R8G8B8A8_UNORM` after it, storage) | the last pass of an effect of the post-process chain, but the last effect | the first pass of the next effect |
| `post_taa_resolved` | transient (`R16G16B16A16_SFLOAT`, storage) | the resolve of the anti-aliasing (the frame blended with the history) | the copy into the history, the sharpening |
| `post_taa_history` | persistent (`R16G16B16A16_SFLOAT`, storage) | the copy of the blend | the resolve of the next frame |
| `post_bloom_mip<k>`, `post_bloom_up<k>` | transient (`R16G16B16A16_SFLOAT`, storage, 2^k times smaller) | the downsampling and the upsampling passes of the bloom | the next pass of the bloom |
| `output` | imported image (`R8G8B8A8_UNORM` written, sampled through an `R8G8B8A8_SRGB` view) | the last pass of the post-process chain, the tone mapping without effects in display space | the screen |

The `debugView` of a camera (`DebugView`) shows what its g-buffer holds instead of the materials lit: a colour per
triangle, per cluster or per level of detail, written in the g-buffer by the shaders of the materials and lit from the
eye by the composition; the edges of the triangles (`WIREFRAME`, 4), the shaders writing the colour of each triangle as
for `TRIANGLES` and the composition drawing an edge, light, on a texel whose right or lower neighbour holds another
colour or whose neighbours see the background (the silhouettes), the faces a flat grey lit from the eye, so that only
the edges seen are drawn, the hidden ones left out (the g-buffer holds the nearest triangle only); or one channel of
the materials alone, unlit, written by the composition (the base colour, the roughness or the metalness in grey, the
normals bent by their maps, the occlusion of the maps, the emitted light), as the preview of the material editor shows
them. The views of the channels start from 5 (`FIRST_CHANNEL_VIEW` of the shaders of the materials and of the
composition), those before it showing the geometry.

The debug views, the mark of the cluster drawn the cull pass writes for them (`CLUSTER_DRAW`) and the outline of the
objects selected (the search of `onOutline` in the composition) are compiled under `BALDER_DEBUG` only, both ends of the
varying `inDebug`/`outDebug` guarded together. `res/shaders/compile.sh` compiles the dev build with it (`-DBALDER_DEBUG`,
every `.spv` compiled again when the flags change, kept in `res/shaders/.flags`), so that the editor and the examples
keep their views; the export of a game compiles the shaders it ships without it (`ShaderBuild`, see *Export* in
`doc/editor.md`). The CPU side does not change: `Camera.debugView` stays a field the release shaders do not read, the
`Outline` binding a binding the SPIR-V does not use, valid for its descriptor set layout.

The two high bits of the material word of an object are flags, not part of the index of its material: `OBJECT_OUTLINED`, and
`OBJECT_DIMMED` for an instance the composition greys (`VisualInstance3D::setDimmed`, the scenes the editor shows around the one
edited), under `BALDER_DEBUG` too.

## The blended materials

The g-buffer holds one surface per pixel, so a material something is seen through (`MaterialConfig.blend`, see `doc/assets.md`)
is drawn by a pass of its own, `forward`, a subpass between the g-buffer and the composition (`ForwardRenderScene`):

- **What it draws in.** `blended`, cleared to nothing: the light of the surfaces multiplied by what they hide, and what they hide in
  its alpha, each surface laid over those behind it. The composition lays it over the light of the opaque surfaces, before the
  post-process chain: the bloom, the tone mapping and the rest see one image. The pass is disabled while no material of the
  scene is blended, and costs nothing then.
- **The shaders.** The `[forward]` table of the config of a shader gives the passes, the sets and the blending of its forward
  variant (`…#forward`, `…#skin#forward` for the skinned meshes). The material decides which is used, once: a material given
  another blend mode is drawn again by a new mesh (see `doc/assets.md`). The groups of these variants stay out of the
  g-buffer, the cull passes and the shadow maps.
- **The light.** `lighting/lighting.glsl` holds the lights, the shadows and the environment, for the composition and the forward
  pass both: a blended surface is lit as an opaque one, and receives the shadows. It has the bindings of the lights in a set of its own
  (`DescriptorContext::LIGHT`, `LIGHTING_SET`), after those of the shader.
- **The order.** At each tick the instances in the view are sorted on the CPU by the distance of the centre of their sphere
  (`ShaderNodeScene::sortBlended`), each drawn by a command of its own; the forward subpass alone is recorded again, and only
  when the order or what is drawn changed.
- **The depth.** The pass has no depth attachment: the fragment shader reads the depth of the g-buffer, drops what is behind it and
  fades what is close in front of it, over `softness` metres. Water ends on its shore without a line.
- **The motion.** A blended surface writes neither its depth nor its motion: the anti-aliasing follows what is behind it, and its clip to
  the neighbourhood of the pixel removes the trail the surface would leave. Checked on `./glass --turn 90`, the camera
  turning at 90 degrees a second around panes, water and ghosts: no trail is seen, so nothing more is done (a mask lowering the
  weight of the history where `blended` hides something is the remedy if one shows up).

What it does not do: a blended surface casts no shadow; the ambient occlusion does not darken it; the triangles of one mesh are
not sorted, nor two meshes going through each other; its back faces are not drawn unless light goes through it; what is behind it is not bent
(no refraction); the outline of the editor does not surround it.

## The light through thin surfaces

A material with a `translucency` (`MaterialConfig`) lets the light behind it through: a leaf between the eye and the sun glows. It is
for sheets, which light crosses without spreading; the scattering inside thick things (skin, wax) is not done.

- **The light** (`goneThrough` in `lighting.glsl`). The share `translucency` of what the surface scatters goes through it rather than
  back, so it makes no light: the lit side is darker by as much. It lights the other side by a diffuse wrapped around its edge,
  stronger as the eye faces the light. An eye facing the light sees the side it does not reach whatever the normal tells, the grass
  having the one of its ground, and no glare on it. The environment gives its light from behind too.
- **The shadows.** The point looked up is moved off the side the light reaches, toward the light (`offReached`), so a sheet does not
  shade what goes through it; what is between it and the light does.
- **Its place.** The factor and its colour are read from the material by the composition, as the others are; the alpha of the emissive
  image of the g-buffer, free until then, holds what its map gives at each pixel (`translucency-map`), or its graph, 1 without one.
  No image was added. The thickness is not measured: the map tells it, dark on the veins of a leaf. The base colour multiplies this
  light too.
- **Both sides.** Such a material is drawn by a variant of its shader without the culling of the back faces
  (`RasterShaderConfig.bothSides`, `…#sides`), a `ShaderGroup` of its own, whose clusters are not culled by the cone of their normals.
  The normal is turned on the side seen, but for those which are not the one of the face (grass lit as its ground). The
  height map is read on the front side only.
- **Its cost.** The lights going through are summed by loops of their own (`throughDirections`…), after those of the lights reflected
  and for the thin surfaces only. The loops over the lights hold the colours of the surface packed (`hold`): the GPUs of Intel run
  the composition 32 pixels at a time only while it fits in their registers, 16 otherwise, which cost 1.3 million cycles a frame to
  a scene without a leaf. After a change to `lighting.glsl` or `compose.comp`, look at its width:
  `INTEL_DEBUG=cs MESA_SHADER_CACHE_DISABLE=true ./demo 2>&1 | grep -a "SIMD.. shader"`, the composition being the longest one.

The meshes of the particles are lit this way too, but only the front of their triangles is drawn.

## The instances without a node

An `InstancedMesh3D` holds thousands of instances of one mesh (grass, trees, stones), a place of 48 bytes for each
(`InstancePlace`) rather than a node: nothing on the CPU goes through them one by one once they are given. The scene holds
these fields in a `FieldScene`, each a `FieldDraws`.

- **The chunks.** `PlaceChunks` orders the places along a Morton curve and cuts them in chunks of 64, each with its box. At
  each tick the CPU finds the chunks the camera and each cascade may see (their box, the distance), and that is all it does.
- **Finding the instances.** `find_fields` (`instances/scatter.comp`, a group for each chunk) goes through the instances of these chunks:
  those in the view, within their distance and not hidden in the depth pyramid of the frame, thinned out by a value of their own, are added to the commands of their level of
  detail, chosen by its error on screen as the other meshes do. `shadow_fields` does the same for the cascades, in the subpass of the shadow map, one
  level for each, the coarsest whose error is under a texel.
- **Drawing them.** `field_gbuffer` draws each level of each part of the mesh by one indirect command, with the fragment shader
  of the materials: they need the array of textures, and are not drawn on a device without it, which is told. The instances found
  are not culled by the depth pyramid.
- **Distances** (`InstanceLook`). They fade out before `distance` by the pattern of the cross-fades of the levels. A field whose `from` is the `distance` of
  another takes its place there, a stand-in of a few triangles for instance, its pixels being those the other gives up.
- **Holes.** With `cutout`, the texels whose alpha is under it are left out in the g-buffer and in the shadows, and both faces are
  drawn (`instances_cut.toml`): leaves on cards. The other materials of the scene have no hole. A mesh without holes that light goes
  through is drawn on both sides by the variant of `instances.toml`, its shadows reading the positions only.
- **The fall** (`InstanceLook.fall`, `InstancedMesh3D.clock`). An instance may come at a time and leave at another (`InstancePlace.comes`, `leaves`): thrown or pushed out of
  the ground, it lands on an edge, tips over, knocks and stops dead. `placeAt` of `instances.glsl` works its pose out from the clock of the field alone, the same for the camera, the
  shadows, the culling and the motion vectors: the CPU writes the clock, never the places.
- **The wind** (`Scene.wind`, `InstanceLook.sway`, `InstanceLook.flutter`) bends them in the vertex shader: gusts crossing the field, a spring at the
  pace of their height, and waves through the mesh shaking what is far from its stem. Their normals lean too. It finds the place of the frame before too, for the motion
  vectors. A frame is requested while the camera sees one swaying. The shadows sway in the two first cascades, drawn again at each tick for it;
  the others keep those they were drawn with.
- **Shadows** are those of a direction light, up to `shadowDistance`. The point and spot lights draw none.
- **What changes at each frame** is what the shaders are told (`FieldParams`), the lists of chunks and the commands, written as the frame is
  submitted: the recordings are kept. Changing the places or the look makes the field again.

`PlaceText` writes places as a text of 16 characters each, for the property of a node to hold them.

## The particles

A `ParticleSystem3D` plays a `ParticleEffect` (see `doc/assets.md`). The CPU decides how many particles are born and when
(`EmissionClock`, `ParticleRun`), the GPU does the rest; the systems of a scene are held by a `ParticleScene`.

- **The particles.** Each system has one ring of particles of 64 bytes in the memory of the device (`ParticleDraws`), as many as
  its effect can have at once (`ParticleEffect::capacity`): a particle born takes the place of the oldest one, so nothing is
  allocated nor sorted. The ring is moved in place, a barrier at the start of the pass keeping it from the frame before.
- **Moving them.** `move_particles` (`particles/simulate.comp`) runs in the deferred subpass once the g-buffer is drawn. The births of a
  step are spread over it and over the way the node went, so a torch carried fast leaves a whole trail. A particle that
  collides is tested against the depth of the g-buffer, and bounces along its normals, its spin slowed as its way along the
  surface is: it hits what the camera sees, and goes through what it does not.
- **Drawing them.** The images are quads the vertex shader makes out of the ring, no vertex buffer being bound, drawn in the
  forward pass, a system being sorted among the blended materials as one of them; its own particles are not sorted among themselves.
  The meshes are opaque instances drawn in the g-buffer by `particle_gbuffer`, with the fragment shader of the materials. They need the
  array of textures of the scene, and cast no shadow.
- **What changes at each frame** is the step of each system (`ParticleParams`) and its indirect commands, written when the frame is
  submitted: the recordings are kept. A system out of the view has no particle moved nor drawn: the time waits, and is
  caught up by a few steps when it is seen again, the longest life of its particles at most. An effect ends on time out of
  sight too. A frame is requested while a system in the view has particles.

## The maps of the materials

The materials of a scene are drawn by one shader (`pbr.toml`), whatever their maps: one multi-draw for the rigid meshes,
one for the skinned ones, and those of the graphs (see `doc/assets.md`), each shader having its `ShaderGroup`.

- **The images.** `ImageTable` gives each image read by the materials of the scene an index in one array of textures
  (`images`, 4096 of them in the set `maps`), kept while a material reads it. The index 0 is no image: the shader takes the
  factor as it is and samples nothing. Past 4095 images the materials are drawn without the maps that have no index, an
  error being logged once.
- **The levels.** An image read from a file has all its levels of detail, each made from the one before it by a blit of the
  transfer pass (`Image2D.copyFrom`), the colours filtered in a linear space; an SVG file rasterised for the interface has
  one. A texture of a shader reads the first level only unless its config sets `max-lod`: those of the materials read them
  all, with `anisotropy`, up to 16 samples along the slope of a surface (`anisotropy = false` in the `[vulkan]` table of the
  configuration for none).
- **The materials.** A slot of `MaterialArray` holds the factors of a material and the indices of its maps, two materials
  sharing a slot when both are the same. Its layout, `Material`, is declared in `pbr/material.glsl` and `compose.comp` and written
  by `MaterialArray.write`: the three change together.
- **The frames.** The array of a frame is written when the frame is recorded (`ShaderGroup::layout`), only where the table
  changed since. An image leaves the table before it is retired, and the window disposes it once every frame was
  recorded without it. The indices free hold a white image, so no descriptor is ever missing.
- **Without the array.** The array needs `shaderSampledImageArrayNonUniformIndexing` (Vulkan 1.2) and room for its images in
  the limits of the device (`VulkanDevice.getMaxTextureArray`). Where they are missing, or with `texture-array = false` in
  the `[vulkan]` table of the configuration, the scene draws with the shader named by the `bound` key of the config,
  `pbr_bound.toml`: the same body with its six maps bound one by one, one multi-draw for each set of maps. The materials
  made as graphs are always drawn this way, their shader being compiled from it once for every device.

### The heights of the materials

The materials with a height map are drawn with parallax occlusion mapping (`seenThrough` in `pbr.glsl`): the g-buffer reads
the heights along the way of the eye under the surface until it meets them, and the other maps are read there.

- **In world units.** The way is turned in texture coordinates by their derivatives in world space, so the depth holds
  whatever the tiling, the scale of the object or its skin, and needs no tangent.
- **Its cost.** From 4 to 24 heights are read, no more than the texels crossed. The effect fades out where the depth is under
  4 pixels, and is gone under 1. A material without a height map reads nothing more. On an Intel Lunar Lake iGPU, a scene
  of 1920 x 1080 filled by such walls takes about 1 ms more.
- **Its levels.** The maps are read with the derivatives of the coordinates before they are moved (`textureGrad`), which break
  where a height hides another. The images of a graph are read at the coordinates moved too, but with their own derivatives.
- **What it is not.** The geometry stays flat: the edges of a mesh, its depth, its shadows and the ambient occlusion do not
  know of the heights, and the surface does not shadow itself.

## The surfaces tessellated

A material whose `tessellation` is over 1 (`MaterialConfig`) has its triangles cut in smaller ones as the eye comes closer, their points
moved down to its heights: its height map (`height-depth`) and a noise of cracks (`noise-depth`, `noise-size`), smaller cracks coming
with the eye, which makes it a fractal. A box becomes a block of chalk, and stays a box far away. `./chalk` shows it on every path: nodes, a
height map, a skinned mesh, a blended one and a field of instances (`--view triangles` for the triangles, `--flat` without).

- **The shaders.** The `[tessel]` table of a raster shader gives the passes of its variant (`#tessel`), the skinned and the blended variants
  having their own (`[tessel-skin]`, `[tessel-forward]`). Its vertex shader gives the points in world space, `tessel/control.glsl` chooses in
  how many pieces the sides are cut, `tessel/evaluation.glsl` moves the points. The two stages go together, a shader with one alone
  being refused. A device without the feature, or `tessellation = false` in the `[vulkan]` table of the application, draws the mesh as
  it is, with the parallax of its height map.
- **The levels.** A side is cut in pieces of about 7 pixels on a screen 1080 pixels high, no more than `tessellation`, and is left whole when it is
  shorter. They are told by the two ends of the side alone, so that the two triangles sharing it agree. The triangles out of the view or turned
  away are dropped there.
- **No hole.** The vertices of one place have to go to one place, and the normals of a box are split at its edges. The geometry is made ready
  once (`buildRelief`, kept by its `MeshGeometry`): the vertices sharing a place share the direction they sink against, folded in the `w` of
  their tangent over its sign (`direction.glsl`). The heights of a map differ on the two sides of a seam of the texture coordinates: the sides
  which are seams are told too, the heights coming back to the mesh along them. The noise is read at the place in the mesh, the
  same on both sides of an edge; for a skinned mesh, whose places move, at its texture coordinates, and it comes back along the seams too.
- **Nothing goes over the mesh**: white is the mesh, so its box, grown by the depth of the relief for the sides pushed in, still encloses it, and the
  clusters are not culled by their cones.
- **Every pass moves it the same.** There is no depth prepass for these shaders, which would cut and move the surface twice. The motion vectors
  sink the point of the frame before by the same depth. The shadow maps cut it in larger pieces, and what they are too coarse to hold
  sinks all it can, the surface casting the shadows staying under the one they fall on.
- **The normals** follow the slopes of the noise, computed at each pixel, finer than the triangles; those of a height map come from its normal map.

What it does not do: a surface whose vertices were released before its material became tessellated is drawn with its own normals, and opens along its
edges; two parts of different materials open where they meet, their depths differing; the fields with holes (`cutout`) are never
tessellated; without an array of textures, the shadow maps read no height map and sink its whole depth. The collisions stay those of the
mesh.

## Skinning

A mesh whose vertices are moved by the joints of a skeleton (a `Skin`, read by `MeshAsset::read` from a glTF or an
FBX file) is skinned on the GPU, once per frame, before anything draws it:

- **Shaders.** The raster shaders of the materials describe their skinned variant in a `[skin]` table of their file:
  the vertex entries the skinned vertices add (`[skin.vertex]`, the `previous` position) and the passes replacing those
  of the same stage (`[skin.pass.vertex]`, a vertex shader reading `inPrevious` for the motion vectors). The variant
  (`RasterShaderConfig.skin`, named `<shader>#skin`) keeps the fragment pass, the depth prepass (which draws the shadows
  too) and the sets of the shader, and has a `ShaderGroup` of its own. `pbr.toml` and `pbr_bound.toml`
  have one; a skinned mesh whose material has none is refused.
- **Buffers.** The group of a skinned variant holds a `GroupSkinning`: the weights of the four joints of each bind
  vertex (`SkinWeightSlot`, per geometry), the joints of each instance (`JOINT_STRIDE`: the matrix and the one the frame
  before drew, advanced by a `MotionTracker` as the worlds are), and the vertices the frames draw (`SkinnedVertices`, one
  buffer per frame in flight, a range per instance). The bind vertices stay in the geometry pool, read as a storage
  buffer.
- **The skin pass** (`skin_<scene>`, a compute subpass of its own, enabled while an instance is skinned) dispatches
  `skinning.comp` once per instance, one thread per vertex: the position, the normal (by the cofactor) and the tangent
  blended by the joint matrices and the weights, the position of the frame before by the matrices of the frame before,
  the other floats copied. The g-buffers and the shadow maps read `skinned` at their vertex input (`VERTEX_INPUT`,
  optional), so they wait for it by a semaphore; each draw of a skinned instance binds the vertices of its frame and
  places itself at its own vertex offset, the indices those of its geometry. The dispatches are indirect: as a frame is submitted,
  `GroupSkinning.writeFrame` leaves no group to an instance whose pose is the one its vertices of this frame slot were written at
  (`MotionTracker.changesOf`), so that a character standing still costs nothing, and the recording is kept.
- **Bounds.** Each joint of a skin keeps the box of the vertices it moves, in its own space; the box of a pose is the
  union of those boxes moved with their joints (`Skin.poseBounds`), which encloses every vertex since a skinned vertex is
  a convex blend of its positions moved by each joint. A skinned instance has its own clusters, culled with the box of
  its poses and never by their cone. `IndexedMesh3D.pose` grows the box of the mesh when a pose leaves it, so the
  culling stays right at every frame; `AnimationClip.bounds` gives the box of the poses of a clip (sampled at its keys
  and at least 30 times a second), which `MeshInstance3D.fitClip` sets up front so the box does not change while the
  clip plays.

- **Shapes.** The shapes of a mesh (the morph targets of a glTF, `MeshShape`) move its vertices before its joints do, in the same
  pass; a mesh of shapes without joints is deformed too (`MeshGeometry.isDeformed`), by the identity, and a mesh with neither
  goes through none of it. The moves are kept by vertex, those of the shapes moving it alone (`ShapeRangeSlot`, the range of
  a vertex in the `ShapeMoveSlot`s of its geometry), so a face of fifty shapes reads a few of them at each vertex. The weights
  of an instance are packed sixteen by slot (`packShapes`) next to those of the frame before, the motion vectors and the
  shadows following the shapes as they follow the joints. The box of a pose grows by the reach of each shape at its weight
  (`ShapeReach`). The levels of detail count the moves as errors, each shape held whole (`Simplifier`): the lips touching at
  rest are not sewn together, and a level is not taken while a shape would show it.

```
let dmut fox = copy MeshInstance3D::fromFile ("fox", scene:.getRootNode (), "res:/models/fox/Fox.gltf");
let walk = library:.find ("res:/models/fox/Fox.gltf", "Walk");
fox:.fitClip (walk);
...
// at each tick
if let Ok (skeleton) = fox.skeleton () {
    fox:.pose (walk.sample (skeleton, time));
}
```

The demo plays a clip of its model with `./demo --model res:/models/fox/Fox.gltf --clip Walk` (a Mixamo export plays
`--clip mixamo.com`).

## The shadows of the point and spot lights

A point or a spot light casting shadows (`Light::castShadow`) is shadowed through the tiles of a shared depth atlas
(`LocalShadowScene`), drawn by a subpass of its own, `local_shadow`, declared before the composition while one of them
casts shadows; the direction light keeps its cascades. Each light has views, perspective projections from the light
writing the depth from a hundredth of its range to its range:

- a point light, six: the faces of a cube around it, each seeing a quarter turn along an axis of the world (+x, -x, +y,
  -y, +z, -z), in six tiles of the same side;
- a spot light, one: the square enclosing its cone, up to 80° from its axis, the light of a wider cone unshadowed past
  it.

A view sees a little more than its face or its cone, so two texels on each side of the tile hold what the filtering
around a point reads.

The tiles are allocated again at each tick of the scene. A light whose sphere (a point light) or cone (a spot light) is
outside the view of the camera has none. The others are taken in the order of their size on screen, the largest first,
up to `lights` of the `[shadow]` table (8, at most 16); the side of the tile of each is a power of two following its size
on screen (half of it for a spot light, a quarter for each face of a point light), from a 64th to a quarter of the
atlas, and changes only once the size leaves its range by a fifth, so the tiles stay the same while the camera moves.
The tiles are then fitted to the atlas (`atlas` of the `[shadow]` table, 4096 by default): while they do not fit, the
largest tile is halved, the least important light first, and the least important light is left out once every tile is
the smallest. They are packed along a Morton curve from the top left corner, the largest first, which leaves no hole.

The views are written at each tick in two uniform buffers, at once: the cameras the shadow pipelines draw them with, and
the views and the shadows the composition reads. A light finds its views through the index of its shadow
(`Light::getShadowIndex`, written in the content of the light the composition reads, 64 lights at most): the first one
and their number, none when the frame does not shadow it. Each view culls its casters through the hierarchy of the boxes
of the scene, as the cascades do, when the views or the instances changed. A cascade lays every caster out, those it does
not see drawing nothing; a view of the atlas lays out those it sees alone, 96 views times the casters of the scene being
too many, so the subpass is recorded again when the tiles change and when a caster enters a view.

A recording reads none of these draws again: the batch of a view (`InstanceBatch`) holds them, given once when the caster
enters and updated as they change, so laying a cascade out only counts them (`layAll`, as for the instances the camera
draws), and a view of the atlas keeps the layout of its last recording while it sees the same casters (`keep`).

The composition looks a point up in the view seeing it, the face along the largest coordinate of the direction from a
point light, moved along its normal (`Light::shadowNormalOffset`, 1.5 texels) and toward the light (`Light::shadowBias`,
1 texel) by texels of the view at the depth of the point, the casters being drawn with a depth bias growing with their
slope; the 4x4 texels around it soften the edges of the shadows as for the cascades, clamped to the tile. They are
weighed as 3x3 lookups a texel apart, each filtering four texels, would weigh them, by 4 lookups placed between the texels
(`softTaps` in `compose.comp`).

Each group of 16 x 16 pixels of the composition first finds the lights that may reach what it sees (`cullLights`): those whose
sphere meets the box, in the world, around the part of the view between the closest and the farthest depths of the group. Its
pixels then go through these lights alone. The first 256 lights of each type are culled, every pixel testing the others.

`Scene::localShadowStats` counts the lights casting shadows, those shadowed, their views and the texels of their tiles,
with the time the GPU took to draw the atlas at the last submission measured (the time of each subpass, measured by its
clock, kept by `VulkanSubpass::getGpuTime`); the demo shows them under the frame rate (`./demo --shadows --room`, the
room holding a lamp under its ceiling). At 1280 × 720 on an Intel Lunar Lake iGPU, with the lamp, the spot and the lamp
of the room shadowed (13 views, 13.6 million texels), the subpass took from 0.4 to 1 ms depending on the casters the
views saw, a point light drawing its casters in six views, a spot light in one.

## The passes of the shadow maps

A raster shader draws the shadow maps with the passes of its `[shadow]` table (`RasterShaderConfig.shadow`), or with those of its
depth prepass without one. The shaders of the materials have a vertex pass alone (`shadow.vert`), reading the positions: a
caster is drawn at one level of detail, so there is no cross-fade discarding pixels, and no fragment shader to run. A shader
cutting holes in its geometry needs a fragment pass there.

The commands of a view are built by the CPU, those drawing something first. Their number is written next to them for each
frame (`InstanceBatch::getDrawnCountBuffer`), and the multi-draw reads it (`vkCmdDrawIndexedIndirectCount`): a cascade lays every
caster out, and the GPU goes through none of the commands left empty.

## The views kept

The cascades and the views of the lamps are kept from a frame to the next, and drawn again only when they change. The
recordings still hold the draws of every view, each view under a condition (`VK_EXT_conditional_rendering`): a word of a
buffer (`KeptViews`), written for each frame at its submission, telling the GPU whether it clears the tile and draws it.

- **What changes a view.** Its projection or its tile (a lamp moving, a tile resized), a node moving, entering or leaving in
  it (`VisibilityScene::touchedSince`), or the vertices of a node moving in it (`VisibilityScene::posedSince`). A node set
  where it already is does not move. When too many nodes moved to be known, every view is drawn.
- **The cascades.** The first one follows the camera at each tick. The others see a tenth more than their slice of the view
  and are fitted again in turn, one at each tick (1, 2, 1, 3), or at once when their slice leaves what they see
  (`drawnCascades`). What moves is drawn again in all of them at each tick: a shadow some ticks late would fall on what cast it,
  darkening something fast going away from the light.
- **The atlases** are persistent images used by two subpasses (`ImageDesc.acrossSubpasses`): the frames are ordered by
  barriers, no semaphore being between two frames, so the draws and the dispatches must go to one queue
  (`VulkanDevice::isOneQueue`). A new atlas is drawn whole (`drawIn`).
- **Idle subpasses.** When a frame draws none of the views of a subpass, its commands are not submitted at all
  (`KeptViews::skip`, `VulkanSubpass::setIdle`), the semaphores alone being handed over: reading the condition of each draw
  takes time too. The voxels of the global illumination are drawn so as well.
- **Without them.** On a device without the extension (`VulkanDevice::isConditional`), or with two queues, the atlases are
  transient and every view is drawn at each frame.

### The casters staying still

A guard walking under a lamp changes the views of the lamp at each frame, but not the walls they see. The casters staying still
are drawn in an atlas of their own (`StillShadow`), a subpass of the same views before the one of the shadow map. A view of the
shadow map drawn again copies its tile from there (`shadow/copy.frag`, over all the tile held, so it needs no clear), then draws
the casters moving over it.

- **Which casters.** `VisibilityScene` holds those moving: an instance that moved, or whose vertices moved, leaves the casters
  staying still at once and joins them again after `STILL_TICKS` ticks without a move (`settle`). A map and the one of its still
  casters are two `ShadowMap`s of the same views, each caster being in one of them (`ShaderGroup::cullShadows`).
- **What changes a still view.** Its projection or its tile, and what happens to a still caster it sees: one leaving, joining,
  entering the scene or changing its level of detail (`VisibilityScene::stillsSince`). The view of the shadow map is drawn
  again with it.
- **The cascades** past the first one keep their projection at their turn while it still sees their slice and the casters in
  front of it (`Cascade::standsFor`): only what moves in them is drawn again.
- **Its cost** is one more depth image per shadow map, as large as its atlas (64 MiB for 4096 texels on a side in 32 bits), and
  the copy of the tiles drawn again. It exists when the views are kept only.

## The poses of the skinned meshes

The player of a mesh advances at each tick, its events and its root motion with it. Its parts take the pose at each tick
while the mesh is 64 pixels or more on screen, then every 2 and 4 ticks as its size is halved, 8 when the camera does not see
it (`poseEvery`). The size is the one the mesh would have if the camera looked at it (`Camera::sizeOf`), so a mesh close
behind the camera, and the weapon it holds, keep moving at each tick.

## The ambient occlusion

The ambient light of a scene stands in for the light reaching each point from all around, which the creases, the
corners and the feet of the objects receive less of. The screen-space ambient occlusion (`AmbientOcclusion`, enabled by
`Scene::ambientOcclusion`, off by default) computes the share of it reaching each pixel from what the g-buffer holds, in
a compute subpass of its own between the g-buffer and the composition, the GPU time of its subpass measured with the
others (`VulkanPipeline` debug logs):

- `occlusion_depths` keeps the depth in the view of a texel of the g-buffer out of 4 on each side;
- `occlusion_horizons` (the ground truth ambient occlusion of Jimenez, 2016): around each pixel, along
  `occlusionSamples` directions of the screen (4), the highest horizon on each side is searched among the points the
  depth holds within `occlusionRadius` (0.5 world units, at most a fifth of the height of the image), 4 steps on each
  side (those more than 16 texels away read in the coarse depth, where they are next to each other), and the visible arc between the two horizons integrated against the cosine of the normal, raised to the power
  `occlusionIntensity` (1.5); the directions and the steps are rotated by an interleaved gradient noise of the pixel;
- `occlusion_blur_x` and `occlusion_blur_y`: a separable bilateral blur of 9 texels removes the noise, the texels
  away from the tangent plane of each pixel left out, so the occlusion of a surface does not bleed over its edges. The images
  hold the depth of each pixel next to its occlusion, one read giving both.

The images are `occlusionScale` times the size of the g-buffer (from 0.25 to 1, 1 by default, `--occlusion-scale` in
the demo): smaller, each texel of the occlusion is computed and blurred at the texel of the g-buffer at its center, and
the composition upsamples it from the four texels around each pixel, weighed by their bilinear weights and by how close
their depth is to the depth of the pixel, so the occlusion does not bleed over the edges; its cost falls with the
square of the scale.

The composition multiplies the ambient light alone by it, and by the occlusion baked in the maps of the materials: the
lights are direct, not occluded. The images are `R16G16_SFLOAT` storage images, which needs the
`shaderStorageImageExtendedFormats` feature of the device (`VulkanDevice::isExtendedStorage`), the occlusion staying
disabled without it. Disabled, its passes are left out of the graph, its subpass is not submitted and the composition
does not read it (an optional use). At 1920 × 1080 on an Intel Lunar Lake iGPU, the subpass takes about 3.3 ms, the clock of the
GPU depending on the power given to it.

## The global illumination

`Scene.globalIllumination` lights the surfaces by the light they reflect on each other, by those which emit it and by the sky they see, in
place of the ambient light: a red wall tints the floor, a cellar is dark, a fire behind a corner glows on the wall. Nothing is
precomputed. There are three ways (`IlluminationMode`, `./bounce` shows them, `1` to `4` going from one to the next):

| Mode | How the light is gathered | What it gives |
|---|---|---|
| `PROBES` | the 4 probes of the world around each pixel, 8 where walls hide them | the fast one: no noise, a cost which hardly depends on the scene; the reflections are those of the sky, as far as it is seen, and a blurry light |
| `SCREEN` | probes on the surfaces the camera sees, as Lumen does | the fine one: the light of small things, the contacts, the reflections of smooth surfaces |
| `FIELDS` | as `SCREEN`, the rays going through the distances to the surfaces of the meshes in place of the voxels | the same picture, to be compared with it |

`illuminationIntensity` scales the light bounced, `illuminationVoxel` is the side of the smallest voxels (0.25 by default), which reach 512 times it
around the camera. A wall thinner
than a voxel may let some light through.

All share the same world (`GlobalIllumination`, `scene/utils/illumination`, the shaders in `base/3D/illumination`):

- **The voxels.** Five cascades of 64 voxels on a side around the camera, each twice as large as the one before (`VoxelClipmap`), hold what
  the casters *staying still* look like: a bit by voxel, its colour, the light it emits, and the sides it is seen from. They are drawn by
  the triangles themselves (`VoxelScene`, the `[voxel.*]` passes of a raster shader, `PipelineKind::VOXELS`), from three sides, the
  fragments storing in buffers, one cascade a frame at most: when the camera went 8 voxels away, or when a caster of it came, left
  or stopped. What moves is lit, but neither hides nor reflects light, except on the screen in `SCREEN`. A shader without a voxel pass draws nothing there. A material made as
  a graph gives the colour of its graph (`pbr_bound_voxel.frag`, compiled with it). After the bits come those of the blocks, a bit by brick
  of 4 voxels on a side, 4 bricks on a side by block: a ray (`trace`) goes through an empty block, then an empty brick, at once. A ray starting in a
  solid it leaves, in a corner, starts again further, and one hitting a voxel by a side nothing lights reads the side facing it (`traceFrom`):
  the corners would be dark otherwise. `DebugView::VOXELS` shows them while `PROBES` runs.
- **Their light** (`light.glsl`). One brick out of sixteen is lit again at each frame, the one waiting the most, those the camera sees the light of
  counting eight times more (`brick_marks`), and the whole cascade just drawn: the lights of the scene,
  their shadows traced among the voxels, and the light of the probes, which makes the light bounce again and again.
- **The probes** (`probes_pass.glsl`). 16 by 16 by 16 in each cascade, 512 traced by a frame, half of them in the first cascade, of 64 rays. What is read goes from a cascade to the next by the distance
  to the camera, not to their sides, which jump after it. A probe holds the light around it (two
  bands of spherical harmonics, and the share of the sky), and the distances it sees, which tell whether it sees a point (DDGI): without them
  the light would go through the walls. Those seeing the back of the surfaces are inside a solid, and dropped. A distance which changes a lot
  is taken at once, a wall just loaded letting the light through otherwise.

`PROBES` then gathers at half the size of the image (`gather.comp`). `SCREEN` and `FIELDS` have a probe each 16 pixels (`screen_trace.glsl`), half of them traced again
at each frame as a checkerboard, whose 64 rays
follow the screen first, in the light of the frame before (`seen_light`), then the voxels, then the sky; they are smoothed with their
neighbours, read by each pixel with a ray of its own for the reflection (`screen_gather.glsl`), and blended with the frames before
(`temporal.comp`). The composition upsamples the result itself (`readGathered`), as it does for the ambient occlusion, which still shades it:
writing it at the size of the image first cost more than gathering it.

Nothing flickers where nothing moves as long as a frame weighs little in the image, and nothing leaves a trail as long as the frames before are
forgotten in time. `temporal.comp` keeps the number of frames blended in each pixel, in the alpha of `gathered_specular`: each weighs as much as the others,
up to 64 on what is still in the image, 16 on what moves or where the light changed by much. The frames before are dropped where they saw another surface, by its depth. A texel stands for another one of its
four pixels at each frame, but on the borders, where it is always the nearest (`drawnTexel`), and the depth is blended as the light is,
the composition choosing the texels of a border by it.

When a light is switched, moved or turned at once (`LightState`), or a mesh emitting light comes, goes or stops (`VisibilityScene.glows`), what was
gathered before is forgotten sooner for some frames in every mode (`changed` of the parameters): the probes take most of what they trace, and 5 frames at most are
blended. A light changing little by little, a flame or the sun going down, does not count: the noise would show.

### The distance fields

`FIELDS` keeps the voxels for the light of the surfaces, and finds these by sphere tracing (`fields.glsl`):

- **The field of a mesh** (`MeshField`, `MeshGeometry.field`) is the signed distance to its surface in a grid of 32 cells on a side at most, computed
  on the CPU the first time the mesh is needed: some tens of milliseconds, 200 for 100 000 triangles. `settleFields` gives it 4 ms by tick, a mesh at least, the
  rays going through it meanwhile. A mesh releasing its triangles once uploaded (`Scene.keepsTriangles`) before the scene is in this mode has none: the
  mode is to be chosen before the nodes enter the scene.
- **The fields of a scene** (`DistanceFields`) put them in an atlas (256 on a side, 512 meshes) and the instances staying still in a buffer (4096). What moves
  leaves until it stays still, and the skinned meshes have none.
- **The field of the scene** (`fields_compose.comp`) merges those around the camera in five cascades of 64 on a side, at the places of the voxels, when a
  cascade is drawn again. The passes tracing rays are compiled twice, `light.glsl`, `probes_pass.glsl`, `screen_trace.glsl` and `screen_gather.glsl` being the
  bodies of both.

| Resource | Written by | Read by |
|---|---|---|
| `voxel_bits`, `voxel_surfaces` (buffers, 162.5 KiB and 10 MiB) | the emptying of a cascade, then the triangles (`FRAGMENT_WRITE`) | the light of the voxels, every ray |
| `voxel_lights` (30 MiB) | the light of the voxels | every ray |
| `brick_marks` (160 KiB) | the light of the voxels (when a brick was lit), the probes of the screen (when it was seen) | the light of the voxels |
| `world_probes` (5.7 MiB) | the probes of the world | the light of the voxels, the gathering |
| `screen_probes`, `smooth_probes` | the probes of the screen, their smoothing | the smoothing, the gathering of `SCREEN` |
| `gathered_diffuse`, `gathered_specular` (half the size, the depth and the share of the sky in alpha) | the gathering, or the blend of the frames | the composition |

These buffers go on from a frame to the next: the first pass waits for the frame before by a barrier of its own, both being submitted to the same queue.
The frames are drawn one after the other while the light settles (`SETTLE_FRAMES`), then on request. It needs the stores of the fragment shaders, the
conditional rendering and the extended formats of the storage images (`isIlluminationSupported`): without them the ambient light stays.
The blended materials keep the ambient light, as do the particles.

## The lighting of the environment

The light of the environment (`EnvironmentLighting`, set by `Scene::setEnvironment` from an equirectangular Radiance
`.hdr` image, `--environment` in the demo, `N` cycling through `res/environments`) is the indirect light of the
composition in place of the ambient colour of the scene. It declares nothing in the graph: it is precomputed once when
the environment changes, recorded in the transfer pass of the device, which runs before the subpasses of the frame that
first samples it, and the frames only sample what it computed. Its images are owned by the lighting, bound to the
composition like the shadow cascades, and retired with the frames using them when the environment changes:

| Image | Format | Computed by |
|---|---|---|
| environment cube | `R16G16B16A16_SFLOAT`, twice a quarter of the width of the image (64 to 1024), all its levels | `environment_cube` projects the equirectangular image, its RGBE texels copied as they are and decoded by the shader, on the first level; `environment_downsample` averages each level from the one before it |
| irradiance | `R16G16B16A16_SFLOAT`, 32² | `environment_irradiance`: the environment convolved by the cosine around each direction, divided by π (the diffuse light) |
| prefiltered | `R16G16B16A16_SFLOAT`, 128², 6 levels | `environment_prefilter`: each level the environment reflected by a surface of a roughness from 0 to 1, 512 GGX samples reading the environment at the level of their solid angle (the specular light) |
| BRDF table | `R16G16_SFLOAT`, 256² | `environment_brdf`, once when the scene is configured: the scale and the bias of the reflectance facing the eye, by the cosine to the eye and the roughness (the split sum of Karis) |

The composition lights each pixel by the irradiance around its normal times its diffuse colour, and by the prefiltered
level of its roughness along the reflection of the eye times the reflectance of the table, the diffuse light being what
the specular reflection leaves; the occlusions shade the diffuse light, and the specular light through the specular
occlusion of Lagarde. Where nothing is drawn, the environment cube is the background (`Scene::skybox`, on by default);
`Scene::environmentIntensity` scales it all. The table is an extended storage format, so the scenes of the devices
without `shaderStorageImageExtendedFormats` keep their ambient colour.

## The post-process chain

The passes between the composition and the screen are the `PostChain` of the scene (`Scene::getPostChain`), an ordered
list of `PostEffect`s: fullscreen compute passes, each effect reading the image the effect before it wrote and writing
its own. An effect declares the space of the colours it works on, `HDR` (the light, before the tone mapping) or
`DISPLAY` (the colours of the screen, encoded in sRGB, after it), the images of the g-buffer it reads besides (`DEPTH`,
`NORMALS`, `VELOCITY`), its compute shaders and the size of its parameters. The tone mapping is the effect the chain always holds: the effects
in HDR space run before it and those in display space after it, each in the order of the chain, but the effects
declaring `runsFirst` (the anti-aliasing), which run before the others of their space wherever they are in the chain,
and those declaring `runsLast` (the gizmo of the scene and the icons of its nodes, `GizmoEffect`s, drawn over the image
in display space), which run after them. An effect is told when its passes start or stop running (`setRunning`), as the chain declares them again.

```
let dmut chain = scene:.getPostChain ();
chain:.add (copy VignetteEffect (intensity-> 0.6f));    // before the tone mapping
chain:.add (copy InvertEffect (), enabled-> false);     // after it, skipped until enabled
chain:.enable ("invert", true);
chain:.reorder ("vignette", 0us);
chain:.remove ("invert");
```

The chain plans its stages (`PostPlan`), one per effect, and declares the passes of each stage (`PostPass`, from
`PostEffect::passes`) in the render graph, in the subpass of the composition. An effect runs one pass by default: the
pass `post_<effect>_<scene>` samples the image before it and stores its own, a transient image
`post_<effect>_out_<scene>` (rgba16f in HDR space, rgba8 in display space), the last effect storing the output of the
scene. An effect of several passes (the bloom) writes transient images of its own between them, each pass naming the
shader it dispatches, the images it binds to the textures of that shader, the image it writes and its size, the size
of its dispatch. A pass drawing over the image a pass of its effect wrote before it (`drawsOver`) reads and writes it
in place, creating none, and a pass by item rather than by texel names the number of its invocations
(`invocations`, dispatched along x). The graph derives the barriers between them and shares the memory of their images. Adding, removing, moving,
enabling or disabling an effect declares the stages again, between `lockFrame` and `unlockFrame`, the graph being
compiled at the next frame; a disabled effect is not declared, so `--graph` shows the effects that run. No change to
`Scene::configure` is needed: an effect is a subclass of `PostEffect`.

```
@final
pub class InvertEffect over PostEffect {
    pub self (name : [c8] = "invert")
        with super (name, PostSpace::DISPLAY, DefaultShaders::INVERT_3D)
    {}
}
```

Its shaders bind, in their global set, `input` (the image before it, a texture), `output` (the image the pass writes,
a storage texture), `depth` and `normals` when it reads them, `params` (a uniform buffer written by `writeParams`, when
its parameters have a size), `camera` (when it reads the camera and the shader declares it) and the push constant
`level` (the level of the pass, the mip of a bloom) when they declare it. Each pass has its own descriptor set; the
textures of an effect that are not images of the graph (a LUT) are bound by `bindTextures` when a frame is recorded.
The parameters change without recording the frames again (`updateParams`).

### The effects of Balder

| Kind | Space | Parameters (`.gui` order) | Passes |
|---|---|---|---|
| `taa` | HDR, first | blend (0.1), clip (1), sharpness (0.25) | 3 |
| `vignette` | HDR | intensity (0.5), radius (0.4), softness (0.6) | 1 |
| `bloom` | HDR | threshold (1), knee (0.5), intensity (0.05), radius (1), levels (6) | 2 × levels |
| `invert` | display | | 1 |
| `lut` | display | `"path"` (`res:/lut/neutral.png`), contribution (1) | 1 |
| `fxaa` | display | subpix (0.75), edgeThreshold (0.166), edgeThresholdMin (0.0833) | 1 |

- **Temporal anti-aliasing** (`TaaEffect`): the projection of the camera is offset each frame by a fraction of a pixel,
  the points of a Halton (2, 3) sequence of 8 (`Camera::setJitter`, the view-projection culling and moving the
  instances staying unjittered), and each frame is blended with the frames before it, so a still image converges to the
  average of the samples covering each pixel. The g-buffer writes the motion of each pixel since the frame before
  (`gbuffer_velocity`, in texture coordinates), from the view-projection the camera drew the frame before with and the
  world each instance moving was drawn at (`MotionTracker`, the slot of an instance holding its world of the frame
  before). The resolve (`post_taa_resolve`) reprojects the history along the motion of the closest pixel around each
  pixel, sampled by a Catmull-Rom filter, clips it to `clip` standard deviations of the 3x3 neighbourhood in YCoCg so
  what moved leaves no ghost, and blends it with the frame by the weight `blend`, the colours tone mapped against the
  fireflies; the blend is copied into the history (`post_taa_history`, a persistent image) and sharpened into the
  image of the stage. It runs first among the effects in HDR space: a bloom before it would spread the samples of the
  jittered frame. The frames being drawn on request, the anti-aliasing draws them continuously after a change until
  the history converges (`settleFrames`), then stops; the jitter and the matrices of the frame before are written while
  each frame is submitted (`Window::connectFrameSubmit`, `setFrameData`), without requesting another one. The history
  is forgotten on a resize, a change of camera or `reset` (a cut). A lower `blend` flickers less on a still image and
  ghosts more in motion; a wider `clip` keeps the small highlights the clipping would cut.
- **Bloom** (`BloomEffect`): the light brighter than the threshold, exposed by the camera (1 is white on the screen),
  through a soft knee, is downsampled into `levels` levels, each half the size of the one before it, by the 13 taps
  of Jorge Jimenez, the boxes of the first level weighed by the average of Karis against fireflies
  (`post_bloom_down<k>` writing `post_bloom_mip<k+1>`); the levels are upsampled back from the smallest by a 3x3 tent
  of `radius` texels, each adding the blurred levels below it (`post_bloom_up<k>`), and the last pass adds the bloom
  to the light with its intensity. A level is at least a texel: `levelsOf` drops the levels past it.
- **Colour grading** (`LutEffect`): each colour of the screen, encoded in sRGB, is replaced by the colour a lookup
  table holds for it, interpolated by the sampler of a 3D texture of N³ entries (`Texture3D`). The table is a strip of
  its N slices side by side, N² pixels wide and N tall (1024 × 32 for 32³): the pixel `(r + b × N, g)` holds the
  colour graded from `(r, g, b) / (N - 1)`, the first row on top. `tools/lut.py neutral res/lut/neutral.png` writes the
  neutral table shipped in `res/lut`; a grade is made by grading a screenshot holding it in an image editor, then
  cutting the table out (`tools/lut.py film` writes the grade of the demo).
- **FXAA** (`FxaaEffect`): FXAA 3.11, its quality version at preset 12, on the colours of the screen after the tone
  mapping, the edges found from their luma; it smooths everything drawn, so it runs after the effects changing the
  colours (put it after a grading).

### Debug lines

`Scene::setDebugLines (layer, segments)` draws segments of the world over the image of the scene, in named layers each
set on its own (the debug view of the physics draws in `physics`, see `doc/physics.md`), an empty list clearing a
layer. A `DebugLines` builds the segments of outlines: lines, polygons, boxes (`box`, `orientedBox`), circles,
spheres, capsules, cylinders, arrows, crosses and the frustum of a view-projection; each segment (`DebugSegment`, 32
bytes, std430) holds its two ends, its colour packed in sRGB and how it is drawn where the scene hides it
(`DebugDepth`: `HIDDEN`, `SEE_THROUGH` faded by `hiddenOpacity`, or `ON_TOP`).

```
let dmut lines = copy DebugLines ();
lines:.frustum (camera.viewProj, makeVec4 (1.0f, 1.0f, 0.0f, 1.0f));
lines:.box (light.bounds, makeVec4 (1.0f, 0.5f, 0.0f, 0.8f));
scene:.setDebugLines ("lights", lines.segments);
```

The segments are drawn by a `DebugLinesEffect` the scene adds to its chain the first time a layer holds some, in
display space, running last and before the gizmo, and disabled while no layer holds any. Its two passes copy the
image before it (`post_debug_lines_<scene>_copy`), then walk each segment texel by texel over the copy
(`post_debug_lines_<scene>`, `drawsOver`), one invocation by segment: the segment is cut to the clip volume, then
each texel tests its depth against the depth of the g-buffer, a little behind the surface so that the outline of a
shape lying on it stays drawn. The segments are written in an `InFlightBuffer` the recordings read, `MAX_DEBUG_SEGMENTS`
(65536) at most, the pass being dispatched for all of them, so setting them requests a frame without recording it
again; setting the segments a layer holds already writes nothing. They are drawn a texel wide after the
anti-aliasing, by the view-projection of the camera without its jitter.

A `Scene3D` of a `.gui` file describes its chain with `post: taa, bloom, vignette(0.6, 0.35), lut("res:/lut/film.png"),
invert(off);`, the kinds of effects created by the `PostRegistry` of the widget manager (see `doc/gui.md`). The demo
describes a temporal anti-aliasing, a bloom, a vignette, a filmic grading, a disabled FXAA and a disabled inversion in
`res/config/app.gui`, `M`, `B`, `V`, `L`, `F` and `I` toggling them.
