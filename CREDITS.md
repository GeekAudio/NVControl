# 3D Asset Attributions & Licenses

NVControl's built-in Metal BVH Ray Tracing & NVIDIA DLSS 4 showcase bundles pre-baked geometry converted from the following open-licensed 3D models:

1. **Ferrari 458 Italia (`assets/models/ferrari_458.nvmesh.zlib`)**
   - **Author:** *vicent091036* (originally published on Sketchfab, adapted by Three.js `mrdoob/three.js` `examples/models/gltf/ferrari.glb`)
   - **License:** [Creative Commons Attribution 4.0 International (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/)
   - **Modifications:** Decompressed Draco geometry, aligned forward axis to `+Z`, removed concealed interior trim, and packed into `NVM1` indexed binary format for Metal BVH ray tracing.

2. **Concept Supercar (`assets/models/car_concept.nvmesh.zlib`)**
   - **Author:** *Eric Chadwick* (Darmstadt Graphics Group), based on an original Public Domain model by *Unity Fan* (via `KhronosGroup/glTF-Sample-Assets` `Models/CarConcept`)
   - **License:** [Creative Commons Attribution 4.0 International (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/)
   - **Modifications:** Scaled to 0.96× road-lane proportion, omitted concealed underbody/wiper micro-parts, and packed into `NVM1` indexed binary format.

3. **Stanford Dragon (`assets/models/stanford_dragon.nvmesh.zlib`)**
   - **Source:** Stanford Computer Graphics Laboratory (via `KhronosGroup/glTF-Sample-Assets` `Models/DragonAttenuation`)
   - **License:** Open academic / Khronos glTF Sample Assets distribution terms (free for non-commercial & research/benchmark showcase use with attribution).
   - **Modifications:** Extracted dragon mesh, centered and normalized to pedestal scale, and packed into `NVM1` indexed binary format.

4. **Damaged Helmet (`assets/models/damaged_helmet.nvmesh.zlib`, `helmet_albedo.jpg`, `helmet_mr.jpg`, `helmet_emissive.jpg`)**
   - **Author:** *ctxwing* (© 2018, via `KhronosGroup/glTF-Sample-Assets` `Models/DamagedHelmet`)
   - **License:** [Creative Commons Attribution 4.0 International (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/)
   - **Modifications:** Extracted mesh, UV map, and resized 1024×1024 PBR albedo/metallic-roughness/emissive maps for real-time Metal BVH GGX ray tracing.
