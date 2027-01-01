enum Trust {
  stranger('Request'),
  trustee('Trustee'),
  blocked('Blocked');

  const Trust(this.label);
  final String label;
}

enum Availability {
  available('Available', 'Reachable and happy to chat'),
  away('Away', 'Around, but replies may be slow'),
  busy('Do not disturb', 'Mutes in-app banners and turns calls away'),
  invisible('Invisible', 'Appear offline to everyone');

  const Availability(this.label, this.hint);
  final String label;
  final String hint;
}

enum Rating {
  g('g', 'G'),
  pg('pg', 'PG'),
  pg13('pg-13', 'PG-13'),
  r('r', 'R');

  const Rating(this.code, this.label);
  final String code;
  final String label;
}
