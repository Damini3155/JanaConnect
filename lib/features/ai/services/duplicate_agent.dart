import 'package:geolocator/geolocator.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/features/ai/services/image_preprocessor.dart';
import 'package:geo_tag_camera/features/complaints/models/complaint_model.dart';
import 'package:geo_tag_camera/features/complaints/models/master_complaint.dart';

/// Agent 3: duplicate detection.
///
/// Decides whether a new submission describes the same physical issue as an
/// existing open master complaint, using four signals together:
///   * GPS distance           — hard limit [DuplicateRules.maxDistanceMeters]
///   * category compatibility — unrelated categories are never matched
///   * time since last report
///   * photo similarity       — perceptual-hash (dHash) Hamming distance
/// The result is only a suggestion: an administrator verifies it before the
/// submission is merged into the master.
class DuplicateAgent {
  /// Category pairs that can describe the same issue.
  static const Set<String> _compatiblePairs = {
    '${ComplaintCategory.garbageWaste}|${ComplaintCategory.illegalDumping}',
    '${ComplaintCategory.drainageProblem}|${ComplaintCategory.waterLeakage}',
    '${ComplaintCategory.roadDamage}|${ComplaintCategory.publicProperty}',
  };

  static double categoryScore(String a, String b) {
    if (a == b) return 1.0;
    if (_compatiblePairs.contains('$a|$b') || _compatiblePairs.contains('$b|$a')) return 0.6;
    return 0.0;
  }

  /// Best matching master, or null if this is a new issue.
  DuplicateCandidate? findCandidate({
    required double latitude,
    required double longitude,
    required String category,
    required String? imageHash,
    required DateTime submittedAt,
    required List<MasterComplaint> masters,
    required Map<String, ComplaintModel> complaintsById,
  }) {
    if (latitude == 0 && longitude == 0) return null; // no usable location

    DuplicateCandidate? best;

    for (final master in masters) {
      if (!master.isOpen) continue;

      final catScore = categoryScore(category, master.category);
      if (catScore == 0) continue;

      final linked = master.complaintIds
          .map((id) => complaintsById[id])
          .whereType<ComplaintModel>()
          .toList();

      // Distance to the closest report of this issue.
      var distance = Geolocator.distanceBetween(
          latitude, longitude, master.location.latitude, master.location.longitude);
      for (final c in linked) {
        final d = Geolocator.distanceBetween(
            latitude, longitude, c.location.latitude, c.location.longitude);
        if (d < distance) distance = d;
      }
      if (distance > DuplicateRules.maxDistanceMeters) continue;
      final geoScore = 1 - distance / DuplicateRules.maxDistanceMeters;

      // Time since the most recent report of this issue.
      final latest = linked.isEmpty
          ? master.createdAt
          : linked.map((c) => c.createdAt).reduce((a, b) => a.isAfter(b) ? a : b);
      final hours = submittedAt.difference(latest).inHours.abs();
      final timeScore = hours <= 72
          ? 1.0
          : hours <= 24 * 7
              ? 0.8
              : hours <= 24 * 30
                  ? 0.5
                  : 0.3;

      // Most similar photo among the linked reports.
      int? hashDist;
      if (imageHash != null) {
        for (final c in linked) {
          if (c.imageHash == null) continue;
          final d = ImagePreprocessor.hammingDistance(imageHash, c.imageHash!);
          if (hashDist == null || d < hashDist) hashDist = d;
        }
      }

      double score;
      if (hashDist != null) {
        final imgScore = hashDist <= DuplicateRules.similarImageBits
            ? 1.0
            : hashDist <= 20
                ? 0.6
                : hashDist <= 28
                    ? 0.3
                    : 0.0;
        score = 0.40 * geoScore + 0.20 * catScore + 0.15 * timeScore + 0.25 * imgScore;
      } else {
        score = 0.50 * geoScore + 0.30 * catScore + 0.20 * timeScore;
      }

      if (score >= DuplicateRules.suspectScore && (best == null || score > best.score)) {
        final parts = <String>[
          '${distance.toStringAsFixed(0)} m away',
          catScore == 1 ? 'same category' : 'related category',
          hours < 24 ? 'reported within a day' : '${(hours / 24).round()} days apart',
          if (hashDist != null)
            hashDist <= DuplicateRules.similarImageBits ? 'photos look alike' : 'photos differ ($hashDist/64 bits)',
        ];
        best = DuplicateCandidate(
          masterId: master.masterId,
          score: double.parse(score.toStringAsFixed(2)),
          distanceMeters: double.parse(distance.toStringAsFixed(1)),
          imageHashDistance: hashDist,
          sameCategory: catScore == 1,
          reason: parts.join(' • '),
        );
      }
    }
    return best;
  }
}
