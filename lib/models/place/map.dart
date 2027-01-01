import 'dart:core' as core;
import 'package:zephyron/models/place/enums.dart';

class Map {
  final Appearance appearance;
  final core.double cache;
  final core.bool volatile;
  final core.int rate;

  const Map({
    this.appearance = Appearance.system,
    this.cache = 500.0,
    this.volatile = true,
    this.rate = 60,
  });

  factory Map.fromJson(core.Map<core.String, core.dynamic> data) {
    return Map(
      appearance: Appearance.values.firstWhere(
        (item) => item.name == data['appearance'],
        orElse: () => Appearance.system,
      ),
      cache: (data['cache'] as core.num?)?.toDouble() ?? 500.0,
      volatile: data['volatile'] as core.bool? ?? true,
      rate: data['fps'] as core.int? ?? 60,
    );
  }

  Map copyWith({
    Appearance? appearance,
    core.double? cache,
    core.bool? volatile,
    core.int? rate,
  }) {
    return Map(
      appearance: appearance ?? this.appearance,
      cache: cache ?? this.cache,
      volatile: volatile ?? this.volatile,
      rate: rate ?? this.rate,
    );
  }
}
