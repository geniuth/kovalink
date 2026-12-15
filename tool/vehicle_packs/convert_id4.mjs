// Converts the Volkswagen ID.4 GLB used by MyID4/carrot-ha into the
// KovaLink pack in assets/vehicles/volkswagen_id4/ (see LICENSE.md there).
//
//   npm i @gltf-transform/core@4 @gltf-transform/extensions@4 \
//         @gltf-transform/functions@4 meshoptimizer sharp gl-matrix
//   # source.glb = base64-decoded window.CarrotVehicleModelB64 from
//   # MyID4 app/src/main/assets/vehicle3d/vehicle-model.js
//   node convert_id4.mjs source.glb vehicle.glb [ratio=0.03] [error=0.02]
import {NodeIO} from '@gltf-transform/core';
import {ALL_EXTENSIONS} from '@gltf-transform/extensions';
import {dequantize, prune, dedup, weld, join, simplify, textureCompress, transformPrimitive, unpartition, getBounds} from '@gltf-transform/functions';
import {MeshoptDecoder, MeshoptSimplifier} from 'meshoptimizer';
import sharp from 'sharp';
import {mat4} from 'gl-matrix';
await MeshoptDecoder.ready; await MeshoptSimplifier.ready;
const [,, input, output, ratioArg, errArg] = process.argv;
const io = new NodeIO().registerExtensions(ALL_EXTENSIONS).registerDependencies({'meshopt.decoder': MeshoptDecoder});
const doc = await io.read(input);
const root = doc.getRoot();
const scene = root.getDefaultScene();

// 1. Drop interior, brakes, door limiters, trunk hydraulics, animations.
const drop = /^(Scene\.003_177|BRAKES_12)$|Limiter|Hyd_/;
const killTree = n => { for (const c of n.listChildren()) killTree(c); n.dispose(); };
for (const n of root.listNodes()) if (drop.test(n.getName())) killTree(n);
for (const a of root.listAnimations()) a.dispose();
// 2. Materials: drop headlight/mirror clear covers and the OEM logo.
for (const m of root.listMaterials()) {
  const name = m.getName();
  if (/^Glass_Clear_HDR|^Logo_Silver/.test(name)) {
    for (const p of root.listMeshes().flatMap(x => x.listPrimitives())) if (p.getMaterial() === m) p.dispose();
  }
}
for (const mesh of root.listMeshes()) if (mesh.listPrimitives().length === 0) mesh.dispose();
await doc.transform(dequantize());

// 3. Bake every mesh node into the KovaLink frame: +Y up, +Z forward, +X left,
//    origin rear axle on the ground. Source forward is -Z -> rotate 180 deg about Y.
const rot = mat4.fromYRotation(mat4.create(), Math.PI);
const inScene = new Set(); scene.traverse(n => inScene.add(n));
const meshNodes = root.listNodes().filter(n => n.getMesh() && inScene.has(n));
const items = [];
for (const n of meshNodes) {
  const world = mat4.multiply(mat4.create(), rot, n.getWorldMatrix());
  items.push({n, world});
}
// Clone and bake geometry (meshes may be shared between wheel instances).
const baked = [];
for (const {n, world} of items) {
  const prims = [];
  for (const p of n.getMesh().listPrimitives()) {
    const c = p.clone();
    for (const sem of c.listSemantics()) c.setAttribute(sem, c.getAttribute(sem).clone());
    if (c.getIndices()) c.setIndices(c.getIndices().clone());
    transformPrimitive(c, world);
    prims.push(c);
  }
  let a = n, path = [];
  while (a) { path.push(a.getName()); a = a.getParentNode(); }
  baked.push({name: path.join('/'), prims});
}
for (const n of meshNodes) n.dispose();
for (const n of root.listNodes()) n.dispose();
for (const mesh of root.listMeshes()) mesh.dispose();

// Bounds before re-origin.
function primBounds(prims) {
  const min=[Infinity,Infinity,Infinity], max=[-Infinity,-Infinity,-Infinity];
  for (const p of prims) { const a=p.getAttribute('POSITION'); const v=[0,0,0];
    for (let i=0;i<a.getCount();i++){a.getElement(i,v);for(let k=0;k<3;k++){min[k]=Math.min(min[k],v[k]);max[k]=Math.max(max[k],v[k]);}}}
  return {min,max};
}
const all = primBounds(baked.flatMap(b => b.prims));
// Wheel groups: everything below the YSTAD_20_FL/FR/RL/RR wheel nodes.
const groups = {FL:[],FR:[],RL:[],RR:[]};
const bodyPrims = [];
for (const b of baked) {
  const w = /YSTAD_20_(FL|FR|RL|RR)_/.exec(b.name)?.[1];
  if (w) groups[w].push(...b.prims); else bodyPrims.push(...b.prims);
}
console.log('wheel prim counts', Object.fromEntries(Object.entries(groups).map(([k,v])=>[k,v.length])), 'body', bodyPrims.length);
const centers = {};
for (const [k, prims] of Object.entries(groups)) {
  const b = primBounds(prims); centers[k] = b.min.map((m,i)=>(m+b.max[i])/2);
}
const rearZ = (centers.RL[2] + centers.RR[2]) / 2;
const groundY = all.min[1];
const shift = [0, -groundY, -rearZ];
const T = (v) => mat4.fromTranslation(mat4.create(), v);
for (const p of bodyPrims) transformPrimitive(p, T(shift));
const bodyNode = doc.createNode('Body');
scene.addChild(bodyNode);
const byMat = new Map();
for (const p of bodyPrims) { const k = p.getMaterial(); if (!byMat.has(k)) byMat.set(k, []); byMat.get(k).push(p); }
for (const [mat, prims] of byMat) {
  const mesh = doc.createMesh(mat?.getName() || 'mesh'); prims.forEach(p => mesh.addPrimitive(p));
  bodyNode.addChild(doc.createNode('Body_' + (mat?.getName() || 'mesh')).setMesh(mesh));
}
const wheelNodes = {};
for (const [k, prims] of Object.entries(groups)) {
  const c = centers[k].map((v,i)=>v+shift[i]);
  for (const p of prims) transformPrimitive(p, T(centers[k].map(v=>-v)));
  const mesh = doc.createMesh('Wheel_' + k); prims.forEach(p => mesh.addPrimitive(p));
  const node = doc.createNode('Wheel_' + k).setTranslation(c).setMesh(mesh);
  scene.addChild(node); wheelNodes[k] = c;
}
console.log('wheel centers', JSON.stringify(wheelNodes));

// 4. Material roles (KovaLink standard names).
const roleMap = [
  [/^Artic_Blue_Metallic/, 'KL_BodyPaint'],
  [/^Windows_Ext_/, 'KL_Glass'],
  [/^Tail_Lens$/, 'KL_Tail'],
  [/^Glow_Red_Bar$/, 'KL_Brake'],
  [/^Glow_DRL/, 'KL_Head'],
  [/^Tires_|^Tyre_Inner$/, 'KL_Tire'],
  [/^Wheel_Face$/, 'KL_Rim'],
  [/^Black_Glossy/, 'KL_PillarBlack'],
  [/^Chrome_Lines|^Tail_Chrome$/, 'KL_Chrome'],
];
const canonical = new Map();
for (const m of root.listMaterials()) {
  const hit = roleMap.find(([re]) => re.test(m.getName()));
  if (!hit) continue;
  const target = hit[1];
  if (!canonical.has(target)) { canonical.set(target, m); m.setName(target); continue; }
  const keep = canonical.get(target);
  for (const p of root.listMeshes().flatMap(x => x.listPrimitives())) if (p.getMaterial() === m) p.setMaterial(keep);
  m.dispose();
}
const kl = n => canonical.get(n);
kl('KL_BodyPaint')?.setBaseColorFactor([0.2, 0.2, 0.2, 1]);
kl('KL_Glass')?.setAlphaMode('OPAQUE').setBaseColorFactor([0.05, 0.07, 0.09, 1]);
kl('KL_Tail')?.setAlphaMode('OPAQUE').setBaseColorFactor([0.45, 0.04, 0.06, 1]);
for (const m of root.listMaterials()) {
  // Only the base color texture is used by the KovaLink renderer.
  m.setNormalTexture(null).setOcclusionTexture(null).setMetallicRoughnessTexture(null).setEmissiveTexture(null);
  for (const e of m.listExtensions()) m.setExtension(e.extensionName, null);
}
for (const e of root.listExtensionsUsed()) {
  if (!['KHR_materials_emissive_strength'].includes(e.extensionName)) e.dispose();
}
for (const m of root.listMaterials()) if (/Tail_Housing/.test(m.getName())) m.setName('KL_Trim');

// 5. Clean, merge and simplify.
await doc.transform(
  prune(), dedup(), weld(), join({keepNamed: true}),
  simplify({simplifier: MeshoptSimplifier, ratio: +(ratioArg || 0.03), error: +(errArg || 0.02)}),
  prune(),
  textureCompress({encoder: sharp, targetFormat: 'png', resize: [512, 512]}),
  unpartition(),
);
for (const n of bodyNode.listChildren()) { const m = n.getMesh()?.listPrimitives()[0]?.getMaterial(); n.setName('Body_' + (m?.getName() || 'mesh')); n.getMesh()?.setName(n.getName()); }
let tris = 0;
for (const p of root.listMeshes().flatMap(m => m.listPrimitives())) tris += (p.getIndices() ? p.getIndices().getCount() : p.getAttribute('POSITION').getCount()) / 3;
const b = getBounds(scene);
root.getAsset().generator = 'carrot id4 kovalink converter';
root.getAsset().extras = {...(root.getAsset().extras || {}), convertedFrom: 'geniuth/MyID4 app/src/main/assets/vehicle3d/vehicle-model.js (carrot-ha vehicle.glb)'};
console.log('triangles', tris, 'images', root.listTextures().length, 'bounds', JSON.stringify(b));
await new NodeIO().registerExtensions(ALL_EXTENSIONS).write(output, doc);
