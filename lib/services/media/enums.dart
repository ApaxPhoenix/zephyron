enum Correction {
  low(1, 0),
  medium(0, 1),
  quartile(3, 2),
  high(2, 3);

  const Correction(this.bits, this.row);

  final int bits;

  final int row;
}
