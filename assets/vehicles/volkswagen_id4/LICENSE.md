# Volkswagen ID.4 vehicle model

- Original model: "Volkswagen ID.4 Pro (2025)" by geyges
  (https://sketchfab.com/geyges),
  https://sketchfab.com/3d-models/volkswagen-id4-pro-2025-20d27c97c31043e8a3d1baa279597253
- Original license: Sketchfab Standard License (https://sketchfab.com/licenses).
  This is not an open-source license. Check that this redistribution is allowed
  before publishing builds or repositories that contain this file.
- Source of this copy: carrot-ha `vehicle.glb`
  (https://github.com/helico717/carrot-ha), as embedded in the MyID4 app
  (`app/src/main/assets/vehicle3d/vehicle-model.js`).
- KovaLink conversion (`tool/vehicle_packs/convert_id4.mjs`): interior,
  brakes, door/tailgate mechanisms, animations, transparent lamp covers and the
  separate front logo mesh removed; meshopt/quantization decoded; WebP base
  color textures converted to PNG (max 512 px), other texture maps dropped;
  geometry simplified to about 18.9k triangles; re-oriented to
  RH_Y_UP_Z_FORWARD with the origin at the rear axle on the ground; materials
  renamed to KovaLink roles (KL_BodyPaint, KL_Glass, KL_Tail, KL_Brake, ...).
- Manufacturer marks that remain in the textures (wheel caps, badges) belong to
  their owner.
