import 'package:flutter_test/flutter_test.dart';
import 'package:geo_tag_camera/core/constants/app_constants.dart';
import 'package:geo_tag_camera/features/ai/services/duplicate_agent.dart';
import 'package:geo_tag_camera/features/ai/services/image_preprocessor.dart';
import 'package:geo_tag_camera/features/complaints/models/complaint_model.dart';
import 'package:geo_tag_camera/features/complaints/models/master_complaint.dart';

const _lat = 18.6298, _lng = 73.7997;
// ~0.00027 deg latitude ≈ 30 m; 0.0045 ≈ 500 m
const _30m = 0.00027, _500m = 0.0045;

ComplaintModel _report(String id, String cat, {double dLat = 0, String? hash, DateTime? at}) => ComplaintModel(
      complaintId: id,
      userId: 'u',
      citizenName: 'c',
      title: 't',
      description: '',
      category: cat,
      status: ComplaintStatus.submitted,
      priority: ComplaintPriority.medium,
      location: ComplaintLocation(latitude: _lat + dLat, longitude: _lng, address: ''),
      images: const ComplaintImages(originalUrl: '', geoTaggedUrl: ''),
      createdAt: at ?? DateTime.now(),
      updatedAt: at ?? DateTime.now(),
      masterId: 'WR-1',
      imageHash: hash,
    );

MasterComplaint _master(ComplaintModel c, {String status = ComplaintStatus.submitted}) => MasterComplaint(
      masterId: 'WR-1',
      title: 't',
      category: c.category,
      department: Department.forCategory(c.category),
      priority: ComplaintPriority.medium,
      status: status,
      location: c.location,
      primaryComplaintId: c.complaintId,
      complaintIds: [c.complaintId],
      createdAt: c.createdAt,
      updatedAt: c.createdAt,
    );

DuplicateCandidate? _check(ComplaintModel existing, String cat,
    {double dLat = 0, String? hash, String status = ComplaintStatus.submitted}) {
  return DuplicateAgent().findCandidate(
    latitude: _lat + dLat,
    longitude: _lng,
    category: cat,
    imageHash: hash,
    submittedAt: DateTime.now(),
    masters: [_master(existing, status: status)],
    complaintsById: {existing.complaintId: existing},
  );
}

void main() {
  final pothole = _report('C1', ComplaintCategory.roadDamage);

  test('same category 30 m away is a suspected duplicate', () {
    final c = _check(pothole, ComplaintCategory.roadDamage, dLat: _30m);
    expect(c, isNotNull);
    expect(c!.masterId, 'WR-1');
    expect(c.distanceMeters, lessThan(40));
  });

  test('different, unrelated category at the same spot is never matched', () {
    expect(_check(pothole, ComplaintCategory.streetlight), isNull);
    expect(_check(pothole, ComplaintCategory.garbageWaste), isNull);
  });

  test('same category 500 m away is a different issue', () {
    expect(_check(pothole, ComplaintCategory.roadDamage, dLat: _500m), isNull);
  });

  test('resolved issues are not reopened by new reports', () {
    expect(_check(pothole, ComplaintCategory.roadDamage, status: ComplaintStatus.resolved), isNull);
  });

  test('very different photos lower the score below the threshold at the edge of the radius', () {
    final withPhoto = _report('C2', ComplaintCategory.roadDamage, hash: '0000000000000000');
    // ~90 m away, related but different photo
    final far = _check(withPhoto, ComplaintCategory.roadDamage, dLat: 0.00081, hash: 'ffffffffffffffff');
    expect(far, isNull);
    final alike = _check(withPhoto, ComplaintCategory.roadDamage, dLat: _30m, hash: '0000000000000001');
    expect(alike, isNotNull);
    expect(alike!.imageHashDistance, 1);
  });

  test('hamming distance', () {
    expect(ImagePreprocessor.hammingDistance('0000000000000000', '0000000000000000'), 0);
    expect(ImagePreprocessor.hammingDistance('0000000000000000', 'ffffffffffffffff'), 64);
    expect(ImagePreprocessor.hammingDistance('00000000000000f0', '0000000000000000'), 4);
  });
}
