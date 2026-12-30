/// Anything a list of YouTube's can hold.
sealed class Item {
  const Item();
}

class Video extends Item {
  const Video({
    required this.id,
    required this.title,
    this.channel = '',
    this.channelId,
    this.avatar,
    this.verified = false,
    this.artist = false,
    this.views = '',
    this.when = '',
    this.length,
    this.live = false,
    this.upcoming = false,
    this.short = false,
    this.thumb,
  });

  final String id, title, channel;
  final String? channelId, avatar;
  final bool verified, artist;

  /// As YouTube writes them: "1.2M views", "3 days ago".
  final String views, when;
  final Duration? length;
  final bool live, upcoming, short;
  final String? thumb;

  /// Always there, in 16:9, though small.
  String get smallThumb => 'https://i.ytimg.com/vi/$id/mqdefault.jpg';
  String get bigThumb =>
      short ? 'https://i.ytimg.com/vi/$id/oardefault.jpg' : thumb ?? 'https://i.ytimg.com/vi/$id/hq720.jpg';
  String get link => short ? 'https://youtube.com/shorts/$id' : 'https://youtu.be/$id';

  /// "Channel · 1.2M views · 3 days ago"
  String line({bool withChannel = true}) =>
      [if (withChannel) channel, views, when].where((s) => s.isNotEmpty).join(' · ');

  Video copyWith({
    String? title,
    String? channel,
    String? channelId,
    String? avatar,
    bool? verified,
    bool? artist,
    String? views,
    String? when,
    Duration? length,
    bool? live,
    bool? short,
  }) => Video(
    id: id,
    title: title ?? this.title,
    channel: channel ?? this.channel,
    channelId: channelId ?? this.channelId,
    avatar: avatar ?? this.avatar,
    verified: verified ?? this.verified,
    artist: artist ?? this.artist,
    views: views ?? this.views,
    when: when ?? this.when,
    length: length ?? this.length,
    live: live ?? this.live,
    upcoming: upcoming,
    short: short ?? this.short,
    thumb: thumb,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'channel': channel,
    'channelId': ?channelId,
    'avatar': ?avatar,
    if (verified) 'verified': true,
    if (artist) 'artist': true,
    'views': views,
    'when': when,
    'length': ?length?.inSeconds,
    if (live) 'live': true,
    if (short) 'short': true,
    'thumb': ?thumb,
  };

  factory Video.fromJson(Map<String, dynamic> j) => Video(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    channel: j['channel'] as String? ?? '',
    channelId: j['channelId'] as String?,
    avatar: j['avatar'] as String?,
    verified: j['verified'] == true,
    artist: j['artist'] == true,
    views: j['views'] as String? ?? '',
    when: j['when'] as String? ?? '',
    length: j['length'] is int ? Duration(seconds: j['length'] as int) : null,
    live: j['live'] == true,
    short: j['short'] == true,
    thumb: j['thumb'] as String?,
  );
}

class Channel extends Item {
  const Channel({
    required this.id,
    required this.name,
    this.avatar,
    this.handle = '',
    this.subscribers = '',
    this.about = '',
    this.verified = false,
  });
  final String id, name;
  final String? avatar;
  final String handle, subscribers, about;
  final bool verified;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'avatar': ?avatar,
    'handle': handle,
    'subscribers': subscribers,
    if (verified) 'verified': true,
  };
  factory Channel.fromJson(Map<String, dynamic> j) => Channel(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    avatar: j['avatar'] as String?,
    handle: j['handle'] as String? ?? '',
    subscribers: j['subscribers'] as String? ?? '',
    verified: j['verified'] == true,
  );
}

/// A playlist of YouTube's.
class Playlist extends Item {
  const Playlist({required this.id, required this.title, this.by = '', this.count = '', this.thumb, this.first});
  final String id, title, by, count;
  final String? thumb;

  /// The video it starts with; a mix can only be opened from it.
  final String? first;
  bool get mix => id.startsWith('RD');

  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'by': by, 'count': count, 'thumb': ?thumb};
  factory Playlist.fromJson(Map<String, dynamic> j) => Playlist(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    by: j['by'] as String? ?? '',
    count: j['count'] as String? ?? '',
    thumb: j['thumb'] as String?,
  );
}

/// What a channel wrote on its Posts tab.
class Post extends Item {
  const Post({
    required this.id,
    required this.author,
    this.avatar,
    this.when = '',
    this.text = '',
    this.likes = '',
    this.images = const [],
    this.video,
  });
  final String id, author, when, text, likes;
  final String? avatar;
  final List<String> images;
  final Video? video;
}

/// A titled row within a list, such as Shorts.
class Shelf extends Item {
  const Shelf(this.title, this.items, {this.playlist});
  final String title;
  final List<Item> items;
  final String? playlist;
  bool get shorts => items.isNotEmpty && items.every((i) => i is Video && i.short);
}

/// One page of a list, and what asks for the next one.
class Page {
  const Page(this.items, [this.next]);
  final List<Item> items;
  final String? next;
}

class ChipLink {
  const ChipLink(this.title, this.token, {this.selected = false});
  final String title, token;
  final bool selected;
}

class ChannelPage {
  const ChannelPage({
    required this.channel,
    this.banner,
    this.videoCount = '',
    this.links = '',
    this.tabs = const [],
    this.home = const Page([]),
  });
  final Channel channel;
  final String? banner;
  final String videoCount, links;

  /// Name and the params that open it.
  final List<(String, String)> tabs;
  final Page home;
}

class PlaylistPage {
  const PlaylistPage({
    required this.title,
    this.by = '',
    this.byId,
    this.about = '',
    this.facts = '',
    this.thumb,
    this.page = const Page([]),
  });
  final String title, by, about, facts;
  final String? byId, thumb;
  final Page page;
}

class Chapter {
  const Chapter(this.title, this.start, this.thumb);
  final String title;
  final Duration start;
  final String? thumb;
}

/// What the page under a playing video says.
class WatchInfo {
  const WatchInfo({
    required this.video,
    this.fullViews = '',
    this.date = '',
    this.likes = '',
    this.description = '',
    this.subscribers = '',
    this.commentCount = '',
    this.commentsToken,
    this.related = const Page([]),
    this.chapters = const [],
    this.queue = const [],
  });
  final Video video;
  final String fullViews, date, likes, description, subscribers, commentCount;
  final String? commentsToken;
  final Page related;
  final List<Chapter> chapters;

  /// The playlist or mix it was opened from.
  final List<Video> queue;

  WatchInfo withRelated(List<Item> items) => WatchInfo(
    video: video,
    fullViews: fullViews,
    date: date,
    likes: likes,
    description: description,
    subscribers: subscribers,
    commentCount: commentCount,
    commentsToken: commentsToken,
    related: Page(items, related.next),
    chapters: chapters,
    queue: queue,
  );

  Channel get channel => Channel(
    id: video.channelId ?? '',
    name: video.channel,
    avatar: video.avatar,
    subscribers: subscribers,
    verified: video.verified,
  );
}

class Comment {
  const Comment({
    required this.id,
    required this.author,
    this.authorId,
    this.avatar,
    required this.text,
    this.when = '',
    this.likes = '',
    this.replies = 0,
    this.repliesToken,
    this.hearted = false,
    this.pinned = false,
    this.creator = false,
    this.verified = false,
  });
  final String id, author, text, when, likes;
  final String? authorId, avatar, repliesToken;
  final int replies;
  final bool hearted, pinned, creator, verified;
}

class CommentPage {
  const CommentPage(this.comments, {this.next, this.count = '', this.sorts = const []});
  final List<Comment> comments;
  final String? next;
  final String count;

  /// "Top" and "Newest".
  final List<ChipLink> sorts;
}

class CaptionTrack {
  const CaptionTrack(this.name, this.language, this.url, {this.auto = false});
  final String name, language;
  final Uri url;
  final bool auto;
}

class Cue {
  const Cue(this.start, this.end, this.text);
  final Duration start, end;
  final String text;
}

/// Small pictures of the whole video, many to a sheet, for finding a place in it.
class Storyboard {
  const Storyboard(this.width, this.height, this.count, this.columns, this.rows, this.every, this.sheet);
  final int width, height, count, columns, rows;
  final Duration every;

  /// The address of a sheet, with $M where its number goes.
  final String sheet;

  ({String url, int column, int row}) at(Duration t, Duration length) {
    final step = every > Duration.zero ? every : length ~/ (count < 1 ? 1 : count);
    final n = step.inMilliseconds == 0 ? 0 : (t.inMilliseconds ~/ step.inMilliseconds).clamp(0, count - 1);
    final per = columns * rows;
    final place = n % per;
    return (url: sheet.replaceFirst(r'$M', '${n ~/ per}'), column: place % columns, row: place ~/ columns);
  }
}

/// How a video is played.
class Playable {
  const Playable({
    required this.video,
    required this.userAgent,
    this.dash,
    this.hls,
    this.captions = const [],
    this.storyboard,
    required this.expires,
    this.aspect,
  });
  final Video video;
  final String userAgent;

  /// A DASH manifest made here of the separate files: every quality, up to 4K.
  final String? dash;

  /// YouTube's own HLS list: live videos, and where the files can't be had.
  final Uri? hls;
  final List<CaptionTrack> captions;
  final Storyboard? storyboard;
  final DateTime expires;

  /// Known before the first picture is there.
  final double? aspect;
  bool get live => video.live;
}
