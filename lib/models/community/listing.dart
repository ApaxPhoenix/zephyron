import 'dart:typed_data';
import 'package:zephyron/models/community/enums.dart';

class Listing {
  final Shelf shelf;

  final String subject;

  final String author;
  final String name;
  final String about;
  final Uint8List? image;

  final int members;

  final Map<String, dynamic> invitation;
  final DateTime time;

  final bool gone;

  final Map<String, dynamic> frame;

  const Listing({
    required this.shelf,
    required this.subject,
    required this.author,
    required this.time,
    required this.frame,
    this.name = '',
    this.about = '',
    this.image,
    this.members = 0,
    this.invitation = const {},
    this.gone = false,
  });

  String get id => key(shelf, subject, author);

  static String key(Shelf shelf, String subject, String author) =>
      '${shelf.name}:$subject:$author';
}
