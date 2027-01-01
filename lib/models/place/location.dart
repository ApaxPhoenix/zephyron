class Location {
  final int id;
  final String ascii;
  final String iso;
  final String code;
  final double latitude;
  final double longitude;

  const Location({
    required this.id,
    required this.ascii,
    required this.iso,
    required this.code,
    this.latitude = 0.0,
    this.longitude = 0.0,
  });

  factory Location.fromJson(Map<String, dynamic> data) {
    return Location(
      id: data['id'] as int? ?? 0,
      ascii: data['ascii'] as String? ?? '',
      iso: data['iso'] as String? ?? '',
      code: data['code'] as String? ?? '',
      latitude: (data['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (data['longitude'] as num?)?.toDouble() ?? 0.0,
    );
  }
}
