/// Region identity and package lifecycle (PRD §6, §15.1).
///
/// A new city is added by publishing a regional data package, not by building
/// a city-specific app. The application only ever reasons about a [Region]
/// value; nothing downstream hardcodes Krefeld.
library;

/// Lifecycle status of a regional package (PRD §6.5, §15.1).
enum RegionStatus {
  /// Not distributed to normal users.
  draft,

  /// Visible only in a test/developer channel; no live alerts.
  pendingReview,

  /// Signed and eligible for alerting, subject to feature-level status.
  verified,

  /// Intact, but the review date has passed; alerts stay limited.
  stale,

  /// A newer version is available; update gracefully.
  superseded,

  /// Withdrawn; must not drive live alerts.
  revoked,

  /// Signature, hash or structure failed; reject and disable alerts.
  corrupt;

  String get wireName => switch (this) {
        RegionStatus.draft => 'draft',
        RegionStatus.pendingReview => 'pending_review',
        RegionStatus.verified => 'verified',
        RegionStatus.stale => 'stale',
        RegionStatus.superseded => 'superseded',
        RegionStatus.revoked => 'revoked',
        RegionStatus.corrupt => 'corrupt',
      };

  static RegionStatus? fromWire(Object? value) {
    if (value is! String) return null;
    for (final status in RegionStatus.values) {
      if (status.wireName == value) return status;
    }
    return null;
  }

  /// Only a fully verified package may drive live safety warnings.
  bool get enablesLiveAlerts => this == RegionStatus.verified;

  /// One-line user-facing explanation of the current limitation, or null when
  /// there is none.
  String? get limitationReason => switch (this) {
        RegionStatus.verified => null,
        RegionStatus.draft => 'Region data is a draft and is not yet released.',
        RegionStatus.pendingReview =>
          'Region data is pending review — live zone alerts are disabled.',
        RegionStatus.stale =>
          'Region data review has expired — coverage is limited.',
        RegionStatus.superseded =>
          'A newer region data version is available.',
        RegionStatus.revoked => 'Region data has been withdrawn.',
        RegionStatus.corrupt => 'Region data failed validation.',
      };
}

/// A region a package applies to (PRD §6.1, §15.1).
class Region {
  const Region({
    required this.regionId,
    required this.countryCode,
    required this.displayName,
    required this.timezone,
    this.administrativeIds = const <String, String>{},
    this.packageVersion,
    this.schemaVersion,
    this.status = RegionStatus.pendingReview,
    this.issuedAt,
    this.reviewedAt,
    this.reviewDueAt,
    this.sourceIds = const <String>[],
    this.licenceIds = const <String>[],
  });

  /// Internal product ID, e.g. `DE-NW-KR` (not an official admin code).
  final String regionId;

  /// ISO 3166-1 alpha-2, e.g. `DE`.
  final String countryCode;

  /// Official administrative identifiers, kept separate from [regionId].
  final Map<String, String> administrativeIds;

  final String displayName;

  /// IANA timezone ID, e.g. `Europe/Berlin` (PRD §4.4).
  final String timezone;

  final String? packageVersion;
  final String? schemaVersion;
  final RegionStatus status;
  final DateTime? issuedAt;
  final DateTime? reviewedAt;
  final DateTime? reviewDueAt;
  final List<String> sourceIds;
  final List<String> licenceIds;

  bool get enablesLiveAlerts => status.enablesLiveAlerts;

  @override
  String toString() => 'Region($regionId, ${status.wireName})';
}
