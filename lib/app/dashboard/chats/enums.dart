enum Filter {
  all('All'),
  unread('Unread'),
  requests('Requests'),
  groups('Groups'),
  direct('Direct'),
  pinned('Pinned'),
  ephemeral('Ephemeral'),
  archived('Archived'),
  blocked('Blocked');

  const Filter(this.label);
  final String label;
}
