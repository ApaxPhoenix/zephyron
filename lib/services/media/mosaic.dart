import 'dart:convert';
import 'dart:math';
import 'package:zephyron/services/media/enums.dart';

class Mosaic {
  static const List<List<int>> parity = [
    [
      -1,
      7,
      10,
      15,
      20,
      26,
      18,
      20,
      24,
      30,
      18,
      20,
      24,
      26,
      30,
      22,
      24,
      28,
      30,
      28,
      28,
      28,
      28,
      30,
      30,
      26,
      28,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
    ],
    [
      -1,
      10,
      16,
      26,
      18,
      24,
      16,
      18,
      22,
      22,
      26,
      30,
      22,
      22,
      24,
      24,
      28,
      28,
      26,
      26,
      26,
      26,
      28,
      28,
      28,
      28,
      28,
      28,
      28,
      28,
      28,
      28,
      28,
      28,
      28,
      28,
      28,
      28,
      28,
      28,
      28,
    ],
    [
      -1,
      13,
      22,
      18,
      26,
      18,
      24,
      18,
      22,
      20,
      24,
      28,
      26,
      24,
      20,
      30,
      24,
      28,
      28,
      26,
      30,
      28,
      30,
      30,
      30,
      30,
      28,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
    ],
    [
      -1,
      17,
      28,
      22,
      16,
      22,
      28,
      26,
      26,
      24,
      28,
      24,
      28,
      22,
      24,
      24,
      30,
      28,
      28,
      26,
      28,
      30,
      24,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
      30,
    ],
  ];

  static const List<List<int>> blocks = [
    [
      -1,
      1,
      1,
      1,
      1,
      1,
      2,
      2,
      2,
      2,
      4,
      4,
      4,
      4,
      4,
      6,
      6,
      6,
      6,
      7,
      8,
      8,
      9,
      9,
      10,
      12,
      12,
      12,
      13,
      14,
      15,
      16,
      17,
      18,
      19,
      19,
      20,
      21,
      22,
      24,
      25,
    ],
    [
      -1,
      1,
      1,
      1,
      2,
      2,
      4,
      4,
      4,
      5,
      5,
      5,
      8,
      9,
      9,
      10,
      10,
      11,
      13,
      14,
      16,
      17,
      17,
      18,
      20,
      21,
      23,
      25,
      26,
      28,
      29,
      31,
      33,
      35,
      37,
      38,
      40,
      43,
      45,
      47,
      49,
    ],
    [
      -1,
      1,
      1,
      2,
      2,
      4,
      4,
      6,
      6,
      8,
      8,
      8,
      10,
      12,
      16,
      12,
      17,
      16,
      18,
      21,
      20,
      23,
      23,
      25,
      27,
      29,
      34,
      34,
      35,
      38,
      40,
      43,
      45,
      48,
      51,
      53,
      56,
      59,
      62,
      65,
      68,
    ],
    [
      -1,
      1,
      1,
      2,
      4,
      4,
      4,
      5,
      6,
      8,
      8,
      11,
      11,
      16,
      16,
      18,
      16,
      19,
      21,
      25,
      25,
      25,
      34,
      30,
      32,
      35,
      37,
      40,
      42,
      45,
      48,
      51,
      54,
      57,
      60,
      63,
      66,
      70,
      74,
      77,
      81,
    ],
  ];

  final int version;
  final Correction correction;
  final int mask;

  final List<List<bool>> modules;

  Mosaic._(this.version, this.correction, this.mask, this.modules);

  int get size => modules.length;

  bool dark(int column, int row) => modules[row][column];

  static Mosaic encode(
    String text, {
    Correction correction = Correction.medium,
  }) {
    final data = utf8.encode(text);
    for (var version = 1; version <= 40; version++) {
      final count = version < 10 ? 8 : 16;
      final capacity = limit(version, correction) * 8;
      if (4 + count + data.length * 8 <= capacity) {
        return Weave(version, correction).build(data, count, capacity);
      }
    }
    throw ArgumentError('Too long for a QR code');
  }

  static int raw(int version) {
    var result = (16 * version + 128) * version + 64;
    if (version >= 2) {
      final align = version ~/ 7 + 2;
      result -= (25 * align - 10) * align - 55;
      if (version >= 7) result -= 36;
    }
    return result;
  }

  static int limit(int version, Correction correction) =>
      raw(version) ~/ 8 -
      parity[correction.row][version] * blocks[correction.row][version];

  static List<int> alignments(int version) {
    if (version == 1) return const [];
    final count = version ~/ 7 + 2;
    final size = version * 4 + 17;
    final step = (version * 8 + count * 3 + 5) ~/ (count * 4 - 4) * 2;
    final result = [6];
    for (var at = size - 7; result.length < count; at -= step) {
      result.insert(1, at);
    }
    return result;
  }

  static int multiply(int left, int right) {
    var product = 0;
    for (var bit = 7; bit >= 0; bit--) {
      product = (product << 1) ^ ((product >> 7) * 0x11D);
      product ^= ((right >> bit) & 1) * left;
    }
    return product;
  }
}

class Weave {
  final int version;
  final Correction correction;
  final int size;
  final List<List<bool>> modules;
  final List<List<bool>> fixed;

  Weave(this.version, this.correction)
    : size = version * 4 + 17,
      modules = List.generate(
        version * 4 + 17,
        (_) => List.filled(version * 4 + 17, false),
      ),
      fixed = List.generate(
        version * 4 + 17,
        (_) => List.filled(version * 4 + 17, false),
      );

  Mosaic build(List<int> data, int count, int limit) {
    final bits = <bool>[];
    void write(int value, int length) {
      for (var bit = length - 1; bit >= 0; bit--) {
        bits.add((value >> bit) & 1 == 1);
      }
    }

    write(0x4, 4);
    write(data.length, count);
    for (final byte in data) {
      write(byte, 8);
    }
    write(0, min(4, limit - bits.length));
    write(0, (8 - bits.length % 8) % 8);
    final codewords = <int>[
      for (var at = 0; at < bits.length; at += 8)
        bits
            .sublist(at, at + 8)
            .fold<int>(0, (byte, bit) => byte << 1 | (bit ? 1 : 0)),
    ];
    for (var pad = 0xEC; codewords.length < limit ~/ 8; pad ^= 0xEC ^ 0x11) {
      codewords.add(pad);
    }

    for (var index = 0; index < size; index++) {
      set(6, index, index % 2 == 0);
      set(index, 6, index % 2 == 0);
    }
    find(3, 3);
    find(size - 4, 3);
    find(3, size - 4);
    final positions = Mosaic.alignments(version);
    final last = positions.length - 1;
    for (var row = 0; row < positions.length; row++) {
      for (var column = 0; column < positions.length; column++) {
        if ((row == 0 && column == 0) ||
            (row == 0 && column == last) ||
            (row == last && column == 0)) {
          continue;
        }
        for (var drop = -2; drop <= 2; drop++) {
          for (var shift = -2; shift <= 2; shift++) {
            set(
              positions[column] + shift,
              positions[row] + drop,
              max(shift.abs(), drop.abs()) != 1,
            );
          }
        }
      }
    }
    label(0);
    if (version >= 7) {
      var remaining = version;
      for (var step = 0; step < 12; step++) {
        remaining = (remaining << 1) ^ ((remaining >> 11) * 0x1F25);
      }
      final marks = version << 12 | remaining;
      for (var index = 0; index < 18; index++) {
        final dark = bit(marks, index);
        final limit = size - 11 + index % 3;
        final offset = index ~/ 3;
        set(limit, offset, dark);
        set(offset, limit, dark);
      }
    }
    final groups = Mosaic.blocks[correction.row][version];
    final parity = Mosaic.parity[correction.row][version];
    final total = Mosaic.raw(version) ~/ 8;
    final short = groups - total % groups;
    final length = total ~/ groups;
    final generator = List.filled(parity, 0)..[parity - 1] = 1;
    var root = 1;
    for (var step = 0; step < parity; step++) {
      for (var spot = 0; spot < parity; spot++) {
        generator[spot] = Mosaic.multiply(generator[spot], root);
        if (spot + 1 < parity) generator[spot] ^= generator[spot + 1];
      }
      root = Mosaic.multiply(root, 0x02);
    }
    final created = <List<int>>[];
    var cursor = 0;
    for (var group = 0; group < groups; group++) {
      final take = length - parity + (group < short ? 0 : 1);
      final block = codewords.sublist(cursor, cursor + take);
      cursor += take;
      final check = List.filled(generator.length, 0, growable: true);
      for (final byte in block) {
        final ratio = byte ^ check.removeAt(0);
        check.add(0);
        for (var spot = 0; spot < check.length; spot++) {
          check[spot] ^= Mosaic.multiply(generator[spot], ratio);
        }
      }
      if (group < short) block.add(0);
      created.add([...block, ...check]);
    }
    final turns = [
      for (var column = 0; column < created[0].length; column++)
        for (var row = 0; row < created.length; row++)
          if (column != length - parity || row >= short) created[row][column],
    ];
    var index = 0;
    for (var right = size - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5;
      for (var step = 0; step < size; step++) {
        for (var side = 0; side < 2; side++) {
          final column = right - side;
          final row = ((right + 1) & 2 == 0) ? size - 1 - step : step;
          if (!fixed[row][column] && index < turns.length * 8) {
            modules[row][column] = bit(turns[index >> 3], 7 - (index & 7));
            index += 1;
          }
        }
      }
    }

    var chosen = 0;
    var low = -1;
    for (var mask = 0; mask < 8; mask++) {
      apply(mask);
      label(mask);
      var score = 0;
      for (final across in [true, false]) {
        for (var line = 0; line < size; line++) {
          var color = false;
          var run = 0;
          final history = List.filled(7, 0, growable: true);
          for (var along = 0; along < size; along++) {
            final dark = across ? modules[line][along] : modules[along][line];
            if (dark == color) {
              run += 1;
              if (run == 5) {
                score += 3;
              } else if (run > 5) {
                score += 1;
              }
            } else {
              record(run, history);
              if (!color) {
                final unit = history[1];
                final core =
                    unit > 0 &&
                    history[2] == unit &&
                    history[3] == unit * 3 &&
                    history[4] == unit &&
                    history[5] == unit;
                score +=
                    ((core && history[0] >= unit * 4 && history[6] >= unit
                            ? 1
                            : 0) +
                        (core && history[6] >= unit * 4 && history[0] >= unit
                            ? 1
                            : 0)) *
                    40;
              }
              color = dark;
              run = 1;
            }
          }
          if (color) {
            record(run, history);
            run = 0;
          }
          record(run + size, history);
          final unit = history[1];
          final core =
              unit > 0 &&
              history[2] == unit &&
              history[3] == unit * 3 &&
              history[4] == unit &&
              history[5] == unit;
          score +=
              ((core && history[0] >= unit * 4 && history[6] >= unit ? 1 : 0) +
                  (core && history[6] >= unit * 4 && history[0] >= unit
                      ? 1
                      : 0)) *
              40;
        }
      }
      for (var row = 0; row < size - 1; row++) {
        for (var column = 0; column < size - 1; column++) {
          final color = modules[row][column];
          if (color == modules[row][column + 1] &&
              color == modules[row + 1][column] &&
              color == modules[row + 1][column + 1]) {
            score += 3;
          }
        }
      }
      final dark = modules.fold<int>(
        0,
        (total, row) => total + row.where((item) => item).length,
      );
      final box = size * size;
      score += (((dark * 20 - box * 10).abs() + box - 1) ~/ box - 1) * 10;
      if (low < 0 || score < low) {
        chosen = mask;
        low = score;
      }
      apply(mask);
    }
    apply(chosen);
    label(chosen);
    return Mosaic._(version, correction, chosen, modules);
  }

  void set(int column, int row, bool dark) {
    modules[row][column] = dark;
    fixed[row][column] = true;
  }

  void find(int column, int row) {
    for (var drop = -4; drop <= 4; drop++) {
      for (var shift = -4; shift <= 4; shift++) {
        final distance = max(shift.abs(), drop.abs());
        final left = column + shift;
        final top = row + drop;
        if (left >= 0 && left < size && top >= 0 && top < size) {
          set(left, top, distance != 2 && distance != 4);
        }
      }
    }
  }

  static bool bit(int value, int index) => (value >> index) & 1 != 0;

  void label(int mask) {
    final data = correction.bits << 3 | mask;
    var remaining = data;
    for (var step = 0; step < 10; step++) {
      remaining = (remaining << 1) ^ ((remaining >> 9) * 0x537);
    }
    final bits = (data << 10 | remaining) ^ 0x5412;
    for (var index = 0; index <= 5; index++) {
      set(8, index, bit(bits, index));
    }
    set(8, 7, bit(bits, 6));
    set(8, 8, bit(bits, 7));
    set(7, 8, bit(bits, 8));
    for (var index = 9; index < 15; index++) {
      set(14 - index, 8, bit(bits, index));
    }
    for (var index = 0; index < 8; index++) {
      set(size - 1 - index, 8, bit(bits, index));
    }
    for (var index = 8; index < 15; index++) {
      set(8, size - 15 + index, bit(bits, index));
    }
    set(8, size - 8, true);
  }

  void apply(int mask) {
    for (var row = 0; row < size; row++) {
      for (var column = 0; column < size; column++) {
        final reverse = switch (mask) {
          0 => (column + row) % 2 == 0,
          1 => row % 2 == 0,
          2 => column % 3 == 0,
          3 => (column + row) % 3 == 0,
          4 => (column ~/ 3 + row ~/ 2) % 2 == 0,
          5 => column * row % 2 + column * row % 3 == 0,
          6 => (column * row % 2 + column * row % 3) % 2 == 0,
          _ => ((column + row) % 2 + column * row % 3) % 2 == 0,
        };
        if (reverse && !fixed[row][column]) {
          modules[row][column] = !modules[row][column];
        }
      }
    }
  }

  void record(int run, List<int> history) {
    if (history[0] == 0) run += size;
    history
      ..removeLast()
      ..insert(0, run);
  }
}
