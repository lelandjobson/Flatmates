import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart';

import '../geometry/geometry.dart';
import '../geometry/transformable.dart';
import 'ground_occlusion.dart';
import 'blob_shadow.dart';
import 'world_crop_box.dart';
import 'scene/planar_texture.dart';
import 'scene/surface_texture.dart';
import 'surface_edge_shading.dart';
import 'mesh_edges.dart';

class Mesh extends Transformable {
  Mesh({
    required this.id,
    required this.name,
    required Geometry geometry,
    required MaterialModel material,
    Vector3? position,
    Vector3? rotation,
    Vector3? scale,
    bool yawThenPitch = false,
    double travelYaw = 0,
    this.highlightOnClick = false,
    this.visible = true,
    this.groundPlane = false,
    this.groundOcclusion,
    this.planarTexture,
    this.surfaceTexture,
    this.textureUp,
    this.shadeEdges = false,
    this.gpuUnlit = false,
    this.gpuGuide = false,
    this.castsShadow = true,
    this.gpuLineWidth,
    this.creaseEdges = false,
    this.edgeCategory = MeshEdgeCategory.walls,
    this.edgeTopology,
  }) : _geometry = geometry,
       _material = material,
       _highlightColor = null,
       super(
         position: position,
         rotation: rotation,
         scale: scale,
         yawThenPitch: yawThenPitch,
         travelYaw: travelYaw,
       );

  ColorFilter? appearanceFilter;

  /// GPU color saturation, applied after texture/vertex color without uploads.
  /// Canvas uses the matching appearanceFilter for the same presentation.
  double colorSaturation = 1;
  final String id;
  final String name;
  final bool highlightOnClick;
  bool visible;

  /// Surface ink and editing marks keep their authored color in the GPU path.
  final bool gpuUnlit;

  /// Transient precision guides can be composited above a low-resolution world.
  final bool gpuGuide;

  /// Preview geometry can receive lighting without casting into the world.
  bool castsShadow;

  /// Presentation-only selection highlight, independent of material/opacity.
  double selectionGlow = 0;
  Color selectionColor = const Color(0xffffffff);

  BlobShadow? blobShadow;

  /// GPU-only annotation segments: two-index faces, with camera-facing width.
  /// Updating width changes shader state without uploading endpoints again.
  double? gpuLineWidth;

  /// Render meaningful boundaries/creases using the renderer's edge settings.
  final bool creaseEdges;
  final MeshEdgeCategory edgeCategory;
  final MeshEdges? edgeTopology;

  /// Ground-plane paper: paint under volumes / structures / friends.
  bool groundPlane;

  /// When set, faces are clipped so solid ground hides underground parts.
  GroundOcclusion? groundOcclusion;

  /// Optional presentation-only crop; never changes gameplay geometry.
  WorldCropBox? cropBox;

  /// Optional atlas sprite for flat ground surfaces.
  final PlanarTexture? planarTexture;
  final SurfaceTexture? surfaceTexture;
  final Vector3? textureUp;

  /// Opt-in shading prepared outside the renderer's paint loop.
  final bool shadeEdges;
  Map<int, SurfaceEdgeShade> edgeShades = const {};
  Map<int, List<SurfaceEdgeShade>> pencilShades = const {};
  double pencilOpacity = .35;

  Geometry _geometry;
  Geometry get geometry => _geometry;
  set geometry(Geometry value) => _geometry = value;

  MaterialModel _material;
  MaterialModel get material => _material;
  set material(MaterialModel value) => _material = value;

  Color? _highlightColor;
  bool get isHighlighted => _highlightColor != null;
  Color? get highlightColor => _highlightColor;

  void setHighlight(Color? color) {
    _highlightColor = color;
  }
}
