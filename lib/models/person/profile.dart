import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:zephyron/models/person/enums.dart';

class Profile {
  static const int names = 32;
  static const int biographies = 160;
  static const int moods = 80;

  String name;
  String biography;
  String mood;
  Availability availability;
  Uint8List? avatar;

  Uint8List? banner;

  String mailbox;
  int revision;

  Profile({
    this.name = '',
    this.biography = '',
    this.mood = '',
    this.availability = Availability.available,
    this.avatar,
    this.banner,
    this.mailbox = '',
    this.revision = 0,
  });

  factory Profile.fromJson(Map<String, dynamic> fields) {
    final image = fields['avatar'] as String?;
    final cover = fields['banner'] as String?;
    final state = fields['availability'] as String?;
    return Profile(
      name: clip(fields['name'], names),
      biography: clip(fields['bio'], biographies),
      mood: clip(fields['mood'], moods),
      availability: Availability.values.firstWhere(
        (item) => item.name == state,
        orElse: () => Availability.available,
      ),
      avatar: image != null && image.isNotEmpty ? base64.decode(image) : null,
      banner: cover != null && cover.isNotEmpty ? base64.decode(cover) : null,
      mailbox: clip(fields['mailbox'], 62).toLowerCase(),
      revision: fields['revision'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toJson({bool banner = true}) {
    return {
      'name': name,
      'bio': biography,
      'mood': mood,
      'availability': availability.name,
      'avatar': avatar == null ? '' : base64.encode(avatar!),
      if (banner)
        'banner': this.banner == null ? '' : base64.encode(this.banner!),
      'mailbox': mailbox,
      'revision': revision,
    };
  }

  Profile copy() => Profile.fromJson(toJson());

  static String clip(Object? value, int limit) {
    final text = (value is String ? value : '').trim();
    return text.length > limit ? text.substring(0, limit) : text;
  }
}

class Preferences {
  bool receipts;
  bool typing;
  bool strangers;
  bool banners;
  bool haptics;

  bool shield;

  bool carry;

  String serve;

  bool listed;

  bool spread;
  ThemeMode theme;
  Rating rating;

  Preferences({
    this.receipts = true,
    this.typing = true,
    this.strangers = true,
    this.banners = true,
    this.haptics = true,
    this.shield = true,
    this.carry = true,
    this.serve = '',
    this.listed = false,
    this.spread = true,
    this.theme = ThemeMode.system,
    this.rating = Rating.pg,
  });

  factory Preferences.fromJson(Map<String, dynamic> fields) {
    return Preferences(
      receipts: fields['receipts'] as bool? ?? true,
      typing: fields['typing'] as bool? ?? true,
      strangers: fields['strangers'] as bool? ?? true,
      banners: fields['banners'] as bool? ?? true,
      haptics: fields['haptics'] as bool? ?? true,
      shield: fields['shield'] as bool? ?? true,
      carry: fields['carry'] as bool? ?? true,
      serve: fields['serve'] as String? ?? '',
      listed: fields['listed'] as bool? ?? false,
      spread: fields['spread'] as bool? ?? true,
      theme: ThemeMode.values.firstWhere(
        (item) => item.name == fields['theme'],
        orElse: () => ThemeMode.system,
      ),
      rating: Rating.values.firstWhere(
        (item) => item.name == fields['rating'],
        orElse: () => Rating.pg,
      ),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'receipts': receipts,
      'typing': typing,
      'strangers': strangers,
      'banners': banners,
      'haptics': haptics,
      'shield': shield,
      'carry': carry,
      'serve': serve,
      'listed': listed,
      'spread': spread,
      'theme': theme.name,
      'rating': rating.name,
    };
  }
}
