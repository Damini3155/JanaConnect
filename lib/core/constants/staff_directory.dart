import 'package:geo_tag_camera/core/constants/app_constants.dart';

/// A municipal field in-charge who can be assigned complaints.
class StaffMember {
  final String id;
  final String name;
  final String designation;
  final String department;
  final String phone;

  const StaffMember({
    required this.id,
    required this.name,
    required this.designation,
    required this.department,
    required this.phone,
  });

  String get displayName => '$name ($id)';
}

/// Demo directory of department in-charges.
/// Replace with a Firestore `staff` collection when going to production.
class StaffDirectory {
  StaffDirectory._();

  static const List<String> departments = [
    Department.sanitation,
    Department.road,
    Department.water,
    Department.electricity,
    Department.drainage,
    Department.publicWorks,
    Department.environment,
    Department.animalControl,
    Department.general,
  ];

  static const List<StaffMember> all = [
    // Sanitation
    StaffMember(id: 'SAN-101', name: 'Suresh Patil', designation: 'Sanitary Inspector', department: Department.sanitation, phone: '98220 11001'),
    StaffMember(id: 'SAN-102', name: 'Meena Kale', designation: 'Ward Sanitation Supervisor', department: Department.sanitation, phone: '98220 11002'),
    // Road
    StaffMember(id: 'RD-201', name: 'Rajesh Kumar', designation: 'Junior Engineer (Roads)', department: Department.road, phone: '98220 12001'),
    StaffMember(id: 'RD-202', name: 'Anil Jadhav', designation: 'Road Maintenance Supervisor', department: Department.road, phone: '98220 12002'),
    // Water
    StaffMember(id: 'WTR-301', name: 'Priya Deshmukh', designation: 'Junior Engineer (Water Supply)', department: Department.water, phone: '98220 13001'),
    StaffMember(id: 'WTR-302', name: 'Sanjay More', designation: 'Pipeline Supervisor', department: Department.water, phone: '98220 13002'),
    // Electricity
    StaffMember(id: 'ELC-401', name: 'Vikas Shinde', designation: 'Electrical Engineer', department: Department.electricity, phone: '98220 14001'),
    StaffMember(id: 'ELC-402', name: 'Ramesh Pawar', designation: 'Streetlight Lineman In-charge', department: Department.electricity, phone: '98220 14002'),
    // Drainage
    StaffMember(id: 'DRN-501', name: 'Kiran Gaikwad', designation: 'Drainage Engineer', department: Department.drainage, phone: '98220 15001'),
    StaffMember(id: 'DRN-502', name: 'Mahesh Bhosale', designation: 'Sewer Line Supervisor', department: Department.drainage, phone: '98220 15002'),
    // Public Works
    StaffMember(id: 'PWD-601', name: 'Amit Kulkarni', designation: 'Public Works Engineer', department: Department.publicWorks, phone: '98220 16001'),
    // Environment
    StaffMember(id: 'ENV-701', name: 'Sneha Joshi', designation: 'Garden & Tree Officer', department: Department.environment, phone: '98220 17001'),
    // Animal Control
    StaffMember(id: 'ANM-801', name: 'Dr. Nitin Wagh', designation: 'Veterinary Officer', department: Department.animalControl, phone: '98220 18001'),
    // General
    StaffMember(id: 'GEN-901', name: 'Pooja Chavan', designation: 'Ward Officer', department: Department.general, phone: '98220 19001'),
  ];

  static List<StaffMember> forDepartment(String department) =>
      all.where((s) => s.department == department).toList();

  static StaffMember? byId(String? id) {
    for (final s in all) {
      if (s.id == id) return s;
    }
    return null;
  }
}
