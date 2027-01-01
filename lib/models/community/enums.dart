enum Note { text, join, channel, about, episode, vote }

enum Space {
  text('Text', '#'),
  podcast('Podcast', ''),
  voice('Voice', '');

  const Space(this.label, this.mark);
  final String label;
  final String mark;
}

enum Shelf { person, community }
