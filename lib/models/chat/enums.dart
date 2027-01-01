enum Status { sending, sent, delivered, read }

enum Kind { text, image, gif, file, card, invite, voice, video, call }

enum Fuse {
  off(0, 'Off'),
  minutes(300, '5 minutes'),
  hour(3600, '1 hour'),
  day(86400, '1 day'),
  week(604800, '1 week');

  const Fuse(this.seconds, this.label);
  final int seconds;
  final String label;

  static const int limit = 4 * 604800;

  static Fuse of(int seconds) => values.lastWhere(
    (item) => item.seconds <= seconds,
    orElse: () => Fuse.off,
  );
}
