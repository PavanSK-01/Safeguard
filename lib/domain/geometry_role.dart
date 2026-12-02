/// What a geometry represents legally (PRD §5.5).
///
/// The role is independent of the shape: a `LineString` may be a
/// `referenceCenterline` (approximate proximity only) or an approved
/// `legalCorridor` (alert-eligible). Only [legalArea] and [legalCorridor] may
/// ever back a live safety warning.
enum GeometryRole {
  /// A surveyed or authoritative polygon of the restricted public space.
  legalArea,

  /// A verified corridor derived from an authoritative boundary, with a
  /// documented method and width.
  legalCorridor,

  /// A plain road centreline. Approximate proximity only; not a legal geofence.
  referenceCenterline,

  /// A surveyed entrance or boundary-crossing point.
  entryBoundary,

  /// Physical street/path topology for optional future map matching.
  roadNetwork;

  /// True only for roles that may become alert-eligible once provenance and
  /// review pass (PRD §5.5).
  bool get isAlertEligible => this == legalArea || this == legalCorridor;

  /// Stable wire name used in the regional data package.
  String get wireName => switch (this) {
        GeometryRole.legalArea => 'legal_area',
        GeometryRole.legalCorridor => 'legal_corridor',
        GeometryRole.referenceCenterline => 'reference_centerline',
        GeometryRole.entryBoundary => 'entry_boundary',
        GeometryRole.roadNetwork => 'road_network',
      };

  /// Parses a wire name; returns null when it is not a known role so callers
  /// can reject rather than guess.
  static GeometryRole? fromWire(String? value) {
    if (value == null) return null;
    for (final role in GeometryRole.values) {
      if (role.wireName == value) return role;
    }
    return null;
  }
}

/// The product-level class of a feature (PRD §15.2).
enum FeatureClass {
  restrictedArea,
  restrictedCorridor,
  alwaysPermittedArea,
  entryBoundary;

  String get wireName => switch (this) {
        FeatureClass.restrictedArea => 'restricted_area',
        FeatureClass.restrictedCorridor => 'restricted_corridor',
        FeatureClass.alwaysPermittedArea => 'always_permitted_area',
        FeatureClass.entryBoundary => 'entry_boundary',
      };

  static FeatureClass? fromWire(String? value) {
    if (value == null) return null;
    for (final cls in FeatureClass.values) {
      if (cls.wireName == value) return cls;
    }
    return null;
  }
}

/// Review lifecycle of a feature (PRD §5.6, §15.2).
enum ReviewStatus {
  draft,
  pendingReview,
  verified,
  superseded,
  revoked;

  String get wireName => switch (this) {
        ReviewStatus.draft => 'draft',
        ReviewStatus.pendingReview => 'pending_review',
        ReviewStatus.verified => 'verified',
        ReviewStatus.superseded => 'superseded',
        ReviewStatus.revoked => 'revoked',
      };

  static ReviewStatus? fromWire(String? value) {
    if (value == null) return null;
    for (final status in ReviewStatus.values) {
      if (status.wireName == value) return status;
    }
    return null;
  }
}
