import 'dart:convert';

import 'models.dart';

typedef Json = Map<String, dynamic>;

/// What's at [path] in [node], null where it leads nowhere.
Object? at(Object? node, List<Object> path) {
  for (final p in path) {
    if (p is int) {
      if (node is! List || p >= node.length) return null;
      node = node[p];
    } else {
      if (node is! Map) return null;
      node = node[p];
    }
  }
  return node;
}

/// Every object under one of [keys], in page order, not looking inside those found.
Iterable<(String, Json)> any(Object? node, Set<String> keys) sync* {
  if (node is Map) {
    for (final e in node.entries) {
      if (keys.contains(e.key) && e.value is Json) {
        yield (e.key as String, e.value as Json);
      } else {
        yield* any(e.value, keys);
      }
    }
  } else if (node is List) {
    for (final n in node) {
      yield* any(n, keys);
    }
  }
}

Iterable<Json> all(Object? node, String key) => any(node, {key}).map((e) => e.$2);

/// The words of any of YouTube's three kinds of text.
String text(Object? t) {
  if (t is String) return t;
  if (t is! Map) return '';
  if (t['simpleText'] case final String s) return s;
  if (t['content'] case final String s) return s;
  final runs = t['runs'];
  return runs is List ? runs.map((r) => at(r, ['text']) ?? '').join() : '';
}

/// The address of the largest picture in [node].
String? picture(Object? node) {
  List<dynamic>? list;
  void look(Object? n) {
    if (list != null) return;
    if (n is Map) {
      for (final k in const ['thumbnails', 'sources']) {
        final l = n[k];
        if (l is List && l.isNotEmpty && at(l.last, ['url']) is String) {
          list = l;
          return;
        }
      }
      n.values.forEach(look);
    } else if (n is List) {
      n.forEach(look);
    }
  }

  look(node);
  if (list == null) return null;
  final url = at(list!.last, ['url']) as String;
  return url.startsWith('//') ? 'https:$url' : url;
}

String? _channelId(Object? node) => all(
  node,
  'browseEndpoint',
).map((b) => b['browseId']).whereType<String>().where((b) => b.startsWith('UC')).firstOrNull;

Duration? clock(String s) {
  final parts = s.trim().split(':').map(int.tryParse).toList();
  if (parts.length < 2 || parts.length > 4 || parts.contains(null)) return null;
  return Duration(seconds: parts.fold(0, (sum, p) => sum * 60 + p!));
}

bool _badge(Object? badges, String style) =>
    all({'b': badges}, 'metadataBadgeRenderer').any((b) => '${b['style']}'.startsWith(style));

/// The word on YouTube's web page says "Streamed 3 days ago" and so on; phones too.
Video? _fromRenderer(Json r) {
  final id = r['videoId'];
  if (id is! String) return null;
  final by = r['shortBylineText'] ?? r['ownerText'] ?? r['longBylineText'];
  final overlay = all(r['thumbnailOverlays'], 'thumbnailOverlayTimeStatusRenderer').firstOrNull;
  final live = _badge(r['badges'], 'BADGE_STYLE_TYPE_LIVE_NOW') || overlay?['style'] == 'LIVE';
  final brief = r['shortViewCountText'];
  return Video(
    id: id,
    title: text(r['title'] ?? r['headline']),
    channel: text(by),
    channelId: _channelId(by),
    avatar: picture(r['channelThumbnailSupportedRenderers'] ?? r['channelThumbnail'] ?? r['avatar']),
    verified: _badge(r['ownerBadges'], 'BADGE_STYLE_TYPE_VERIFIED'),
    artist: _badge(r['ownerBadges'], 'BADGE_STYLE_TYPE_VERIFIED_ARTIST'),
    views: _fewer(text(brief).isNotEmpty ? text(brief) : text(r['viewCountText'])),
    when: text(r['publishedTimeText']),
    length: clock(text(r['lengthText'])) ?? clock(text(overlay?['text'])),
    live: live,
    upcoming: r['upcomingEventData'] != null || overlay?['style'] == 'UPCOMING',
    short: overlay?['style'] == 'SHORTS',
    thumb: picture(r['thumbnail']),
  );
}

/// 1234567 as "1.2M".
String short(int n) {
  for (final (size, letter) in const [(1000000000, 'B'), (1000000, 'M'), (1000, 'K')]) {
    if (n >= size) {
      final v = n / size;
      return '${v < 10 ? ((v * 10).floor() / 10).toString().replaceFirst('.0', '') : v.floor()}$letter';
    }
  }
  return '$n';
}

/// "163,793 views" as "163K views".
String _fewer(String s) =>
    s.replaceFirstMapped(RegExp(r'^\d{1,3}(,\d{3})+'), (m) => short(int.parse(m[0]!.replaceAll(',', ''))));

bool _named(Object? node, String image) => node is Map
    ? node['imageName'] == image || node.values.any((v) => _named(v, image))
    : node is List && node.any((v) => _named(v, image));

Item? _fromLockup(Json l) {
  final id = l['contentId'];
  if (id is! String) return null;
  final meta = at(l, ['metadata', 'lockupMetadataViewModel']);
  final title = text(at(meta, ['title']));
  final rows = at(meta, ['metadata', 'contentMetadataViewModel', 'metadataRows']) as List? ?? const [];
  final parts = [
    for (final r in rows) ...(at(r, ['metadataParts']) as List? ?? const []),
  ];
  final badges = all(l['contentImage'], 'thumbnailBadgeViewModel').toList();
  final type = '${l['contentType']}';
  if (type.endsWith('PLAYLIST') || type.endsWith('PODCAST') || type.endsWith('ALBUM') || type.endsWith('SHOW')) {
    return Playlist(
      id: id,
      title: title,
      by:
          [
                for (final p in parts) text(at(p, ['text'])),
              ]
              .where((s) => s.isNotEmpty && !const {'View full playlist', 'Playlist', 'Podcast', 'Album'}.contains(s))
              .firstOrNull ??
          '',
      count: badges.map((b) => '${b['text']}').firstOrNull ?? '',
      thumb: picture(l['contentImage']),
      first: all(l, 'watchEndpoint').map((w) => w['videoId']).whereType<String>().firstOrNull,
    );
  }
  if (!type.endsWith('VIDEO')) return null;
  var channel = '', views = '', when = '';
  Object? by;
  for (final p in parts) {
    final t = text(at(p, ['text'])).trim();
    final said = '${at(p, ['accessibilityLabel']) ?? ''}';
    if (t.isEmpty) {
      final stack = at(p, ['avatarStack', 'avatarStackViewModel', 'text']);
      if (channel.isEmpty && stack != null) channel = text(stack);
      continue;
    }
    final icon = at(p, ['leadingIcon', 'name']);
    if (icon == 'PLAY_ARROW_OUTLINED' || RegExp(r'\b(views?|watching|waiting)$').hasMatch(t)) {
      views = RegExp('view|watching|waiting').hasMatch(t) ? t : '$t ${t == '1' ? 'view' : 'views'}';
    } else if (RegExp(r'\bago$|^Streamed|^Premiere|^Scheduled').hasMatch(t)) {
      when = RegExp(r'\d+(y|mo|w|d|h|m|s) ago').hasMatch(t) && said.isNotEmpty ? said : t;
    } else if (channel.isEmpty) {
      channel = t;
      by = p;
    }
  }
  final live = badges.any((b) => '${b['badgeStyle']}'.endsWith('_LIVE') || b['text'] == 'LIVE');
  return Video(
    id: id,
    title: title,
    channel: channel,
    channelId: _channelId(at(meta, ['image'])) ?? _channelId(by),
    avatar: picture(at(meta, ['image'])),
    verified: _named(by, 'CHECK_CIRCLE_FILLED') || _named(by, 'AUDIO_BADGE'),
    artist: _named(by, 'AUDIO_BADGE'),
    views: views,
    when: when,
    length: badges.map((b) => clock('${b['text']}')).nonNulls.firstOrNull,
    live: live,
    upcoming: badges.any((b) => b['text'] == 'Upcoming'),
    short: badges.any((b) => b['text'] == 'SHORTS'),
    thumb: picture(l['contentImage']),
  );
}

Video? _fromShort(Json s) {
  final id = all(s['onTap'], 'reelWatchEndpoint').map((r) => r['videoId']).whereType<String>().firstOrNull;
  if (id == null) return null;
  final row = at(s, ['overlayMetadata', 'secondRow', 'metadataParts', 0, 'text']);
  final second = text(at(s, ['overlayMetadata', 'secondaryText']) ?? row);
  return Video(
    id: id,
    title: text(at(s, ['overlayMetadata', 'primaryText'])),
    views: second.split(' · ').first,
    when: second.contains(' · ') ? second.split(' · ').last : '',
    short: true,
  );
}

const _kinds = {
  'videoRenderer',
  'gridVideoRenderer',
  'compactVideoRenderer',
  'playlistVideoRenderer',
  'videoCardRenderer',
  'lockupViewModel',
  'shortsLockupViewModel',
  'channelRenderer',
  'gridShelfViewModel',
  'reelShelfRenderer',
  'shelfRenderer',
  'richShelfRenderer',
  'channelVideoPlayerRenderer',
  'gridShowRenderer',
  'backstagePostRenderer',
  'officialCardViewModel',
};

/// The videos, channels, playlists and rows of them in [node], in page order.
List<Item> items(Object? node) {
  final out = <Item>[];
  for (final (kind, r) in any(node, _kinds)) {
    switch (kind) {
      case 'lockupViewModel':
        if (_fromLockup(r) case final Item i) out.add(i);
      case 'shortsLockupViewModel':
        if (_fromShort(r) case final Item i) out.add(i);
      // A famous channel, with some of what it has.
      case 'officialCardViewModel':
        final head = at(r, ['header', 'pageHeaderViewModel']);
        final id = _channelId(head);
        if (id == null) continue;
        final facts = [
          for (final m in all(at(head, ['metadata']), 'contentMetadataViewModel').take(1))
            for (final row in m['metadataRows'] as List? ?? const [])
              for (final p in at(row, ['metadataParts']) as List? ?? const []) text(at(p, ['text'])),
        ];
        final c = Channel(
          id: id,
          name: text(at(head, ['title', 'dynamicTextViewModel', 'text'])),
          avatar: picture(at(head, ['image'])),
          handle: facts.where((f) => f.startsWith('@')).firstOrNull ?? '',
          subscribers: facts.where((f) => f.contains('subscriber')).firstOrNull ?? '',
          verified: at(head, ['title', 'dynamicTextViewModel', 'text', 'attachmentRuns']) != null,
        );
        final inside = [
          for (final i in items(r['contents']))
            i is Video && i.avatar == null && (i.channelId ?? id) == id
                ? i.copyWith(channel: c.name, channelId: id, avatar: c.avatar, verified: c.verified)
                : i,
        ];
        out.add(c);
        if (inside.isNotEmpty) out.add(Shelf('From ${c.name}', inside));
      case 'gridShowRenderer':
        final id = all(r['navigationEndpoint'], 'browseEndpoint').firstOrNull?['browseId'];
        if (id is String && id.startsWith('VL')) {
          out.add(Playlist(id: id.substring(2), title: text(r['title']), thumb: picture(r['thumbnailRenderer'])));
        }
      case 'backstagePostRenderer':
        out.add(
          Post(
            id: '${r['postId']}',
            author: text(r['authorText']),
            avatar: picture(r['authorThumbnail']),
            when: text(r['publishedTimeText']),
            text: text(r['contentText']),
            likes: text(r['voteCount']),
            images: [for (final i in all(r['backstageAttachment'], 'backstageImageRenderer')) ?picture(i['image'])],
            video: items(r['backstageAttachment']).whereType<Video>().firstOrNull,
          ),
        );
      case 'channelRenderer':
        // The handle is where the number of subscribers used to be.
        final a = text(r['subscriberCountText']), b = text(r['videoCountText']);
        out.add(
          Channel(
            id: '${r['channelId']}',
            name: text(r['title']),
            avatar: picture(r['thumbnail']),
            handle: a.startsWith('@') ? a : '',
            subscribers: b.contains('subscriber') ? b : (a.contains('subscriber') ? a : ''),
            about: text(r['descriptionSnippet']),
            verified: _badge(r['ownerBadges'], 'BADGE_STYLE_TYPE_VERIFIED'),
          ),
        );
      case 'gridShelfViewModel' || 'reelShelfRenderer' || 'shelfRenderer' || 'richShelfRenderer':
        final inside = items(r['contents'] ?? r['items'] ?? r['content']);
        if (inside.isEmpty) continue;
        final playlist = at(r, ['endpoint', 'browseEndpoint', 'browseId']);
        final title = text(r['title'] ?? at(r, ['header', 'gridShelfHeaderViewModel', 'title']));
        out.add(
          Shelf(
            title.isEmpty && inside.every((i) => i is Video && i.short) ? 'Shorts' : title,
            inside,
            playlist: playlist is String && playlist.startsWith('VL') ? playlist.substring(2) : null,
          ),
        );
      default:
        if (_fromRenderer(r) case final Video v) out.add(v);
    }
  }
  return out;
}

/// What asks for the rest of the list in [node].
String? continuation(Object? node) {
  Iterable<String> tokens(String kind) =>
      all(node, kind).map((c) => all(c, 'continuationCommand').map(_token).nonNulls.firstOrNull).nonNulls;
  return tokens('continuationItemRenderer').lastOrNull ?? tokens('continuationItemViewModel').firstOrNull;
}

/// The newer kind has the command within a command of the same name.
String? _token(Object? c) => at(c, ['token']) is String
    ? at(c, ['token']) as String
    : all(c, 'continuationCommand').map((i) => i['token']).whereType<String>().firstOrNull;

Page page(Object? node) => Page(items(node), continuation(node));

List<ChipLink> chips(Object? node) => [
  for (final c in all(all(node, 'chipBarViewModel').firstOrNull, 'chipViewModel'))
    if (all(c['tapCommand'], 'continuationCommand').firstOrNull?['token'] case final String token)
      ChipLink(text(c['text']), token, selected: c['selected'] == true),
];

ChannelPage channelPage(Json j, String id) {
  final header = all(j['header'], 'pageHeaderViewModel').firstOrNull;
  final about = at(j, ['metadata', 'channelMetadataRenderer']);
  final facts = [
    for (final p in all(at(header, ['metadata']), 'contentMetadataViewModel').take(1))
      for (final r in p['metadataRows'] as List? ?? const [])
        for (final m in at(r, ['metadataParts']) as List? ?? const []) text(at(m, ['text'])),
  ];
  final tabs = [
    for (final t in all(at(j, ['contents']), 'tabRenderer')) t,
  ];
  final open = tabs.where((t) => t['selected'] == true).firstOrNull ?? tabs.firstOrNull;
  return ChannelPage(
    channel: Channel(
      id: at(about, ['externalId']) as String? ?? id,
      name: at(about, ['title']) as String? ?? text(at(header, ['title', 'dynamicTextViewModel', 'text'])),
      avatar: picture(at(header, ['image'])) ?? picture(at(about, ['avatar'])),
      handle: facts.where((f) => f.startsWith('@')).firstOrNull ?? '',
      subscribers: facts.where((f) => f.contains('subscriber')).firstOrNull ?? '',
      about: at(about, ['description']) as String? ?? '',
      verified: _named(at(header, ['title']), 'CHECK_CIRCLE_FILLED') || _named(at(header, ['title']), 'AUDIO_BADGE'),
    ),
    banner: picture(at(header, ['banner'])),
    videoCount: facts.where((f) => RegExp(r'videos?$').hasMatch(f)).firstOrNull ?? '',
    tabs: [
      for (final t in tabs)
        if (at(t, ['endpoint', 'browseEndpoint', 'params']) case final String params) ('${t['title']}', params),
    ],
    home: page(open?['content']),
  );
}

PlaylistPage playlistPage(Json j) {
  final h = all(j['header'], 'pageHeaderViewModel').firstOrNull;
  final by = all(at(h, ['metadata']), 'avatarStackViewModel').firstOrNull;
  final facts = [
    for (final r in at(h, ['metadata', 'contentMetadataViewModel', 'metadataRows']) as List? ?? const [])
      for (final m in at(r, ['metadataParts']) as List? ?? const [])
        if (text(at(m, ['text'])) case final String s when s.isNotEmpty && s != 'Playlist') s,
  ];
  final list = page(at(j, ['contents']) ?? j);
  return PlaylistPage(
    title: text(at(h, ['title', 'dynamicTextViewModel', 'text'])),
    by: text(at(by, ['text'])).replaceFirst(RegExp('^by '), ''),
    byId: _channelId(by),
    about: text(at(h, ['description', 'descriptionPreviewViewModel', 'description'])),
    facts: facts.join(' · '),
    thumb: picture(at(h, ['heroImage'])) ?? list.items.whereType<Video>().firstOrNull?.bigThumb,
    page: list,
  );
}

WatchInfo watchInfo(Json j, String id) {
  final results = at(j, ['contents', 'twoColumnWatchNextResults']);
  final main = at(results, ['results']);
  final first = all(main, 'videoPrimaryInfoRenderer').firstOrNull;
  final second = all(main, 'videoSecondaryInfoRenderer').firstOrNull;
  final owner = at(second, ['owner', 'videoOwnerRenderer']);
  final count = at(first, ['viewCount', 'videoViewCountRenderer']);
  final full = text(at(count, ['viewCount']));
  final short = text(at(count, ['shortViewCount'])).isNotEmpty
      ? text(at(count, ['shortViewCount']))
      : text(at(count, ['extraShortViewCount']));
  final live = at(count, ['isLive']) == true;
  final like = all(first, 'segmentedLikeDislikeButtonViewModel').firstOrNull;
  final likes = all(like?['likeButtonViewModel'], 'buttonViewModel').map((b) => b['title']).whereType<String>();
  final panels = at(j, ['engagementPanels']);
  String? commentsToken;
  for (final s in all(main, 'itemSectionRenderer')) {
    if ('${s['sectionIdentifier']}'.contains('comment')) commentsToken ??= continuation(s);
  }
  var commentCount = '';
  for (final p in all({'x': panels}, 'engagementPanelSectionListRenderer')) {
    if ('${p['panelIdentifier']}'.contains('comments-section')) {
      commentCount = text(at(p, ['header', 'engagementPanelTitleHeaderRenderer', 'contextualInfo']));
      commentsToken ??= continuation(p);
    }
  }
  final chapters = <Chapter>[];
  for (final p in all({'x': panels}, 'engagementPanelSectionListRenderer')) {
    if (!'${p['panelIdentifier'] ?? p['targetId']}'.contains('macro-markers') || chapters.isNotEmpty) continue;
    for (final m in all(p, 'macroMarkersListItemRenderer')) {
      final start = clock(text(m['timeDescription']));
      if (start != null) chapters.add(Chapter(text(m['title']), start, picture(m['thumbnail'])));
    }
  }
  final artist = _badge(at(owner, ['badges']), 'BADGE_STYLE_TYPE_VERIFIED_ARTIST');
  return WatchInfo(
    video: Video(
      id: id,
      title: text(at(first, ['title'])),
      channel: text(at(owner, ['title'])),
      channelId: _channelId(owner),
      avatar: picture(at(owner, ['thumbnail'])),
      verified: _badge(at(owner, ['badges']), 'BADGE_STYLE_TYPE_VERIFIED'),
      artist: artist,
      views: short.isEmpty || RegExp('view|watching').hasMatch(short) ? short : '$short ${live ? 'watching' : 'views'}',
      when: text(at(first, ['relativeDateText'])),
      live: live,
    ),
    fullViews: full,
    date: text(at(first, ['dateText'])),
    likes: likes.where((l) => RegExp(r'^\d').hasMatch(l)).firstOrNull ?? '',
    description: text(at(second, ['attributedDescription'])),
    subscribers: text(at(owner, ['subscriberCountText'])),
    commentCount: commentCount,
    commentsToken: commentsToken,
    related: page(at(results, ['secondaryResults'])),
    chapters: chapters,
    queue: [
      for (final v in all(at(results, ['playlist']), 'playlistPanelVideoRenderer'))
        if (_fromRenderer(v) case final Video v) v,
    ],
  );
}

CommentPage commentPage(Json j) {
  final entities = <String, Json>{};
  final hearts = <String, bool>{};
  for (final m in at(j, ['frameworkUpdates', 'entityBatchUpdate', 'mutations']) as List? ?? const []) {
    if (at(m, ['payload', 'commentEntityPayload']) case final Json c) entities['${c['key']}'] = c;
    if (at(m, ['payload', 'engagementToolbarStateEntityPayload']) case final Json t) {
      hearts['${t['key']}'] = t['heartState'] == 'TOOLBAR_HEART_STATE_HEARTED';
    }
  }
  Comment? read(Json view, Json? replies) {
    final c = entities['${view['commentKey']}'];
    if (c == null) return null;
    final by = c['author'], bar = c['toolbar'];
    final likes = '${at(bar, ['likeCountNotliked']) ?? ''}'.trim();
    return Comment(
      id: '${at(c, ['properties', 'commentId'])}',
      author: '${at(by, ['displayName']) ?? ''}',
      authorId: at(by, ['channelId']) as String?,
      avatar: at(by, ['avatarThumbnailUrl']) as String?,
      text: text(at(c, ['properties', 'content'])),
      when: '${at(c, ['properties', 'publishedTime']) ?? ''}',
      likes: likes == '0' ? '' : likes,
      replies: int.tryParse('${at(bar, ['replyCount'])}'.replaceAll(',', '')) ?? 0,
      repliesToken: continuation(replies),
      hearted: hearts['${view['toolbarStateKey']}'] ?? false,
      pinned: view['pinnedText'] != null,
      creator: at(by, ['isCreator']) == true,
      verified: at(by, ['isVerified']) == true,
    );
  }

  final comments = <Comment>[];
  String? next;
  for (final e in j['onResponseReceivedEndpoints'] as List? ?? const []) {
    final list =
        (at(e, ['reloadContinuationItemsCommand']) ?? at(e, ['appendContinuationItemsAction'])) as Json? ?? const {};
    for (final i in list['continuationItems'] as List? ?? const []) {
      if (at(i, ['commentThreadRenderer']) case final Json t) {
        final v = at(t, ['commentViewModel', 'commentViewModel']);
        if (v is Json) {
          if (read(v, at(t, ['replies']) as Json?) case final Comment c) comments.add(c);
        }
      } else if (at(i, ['commentViewModel']) case final Json v) {
        if (read(v, null) case final Comment c) comments.add(c);
      } else if (at(i, ['continuationItemRenderer']) != null) {
        next = continuation(i);
      }
    }
  }
  final header = all(j, 'commentsHeaderRenderer').firstOrNull;
  return CommentPage(
    comments,
    next: next,
    count: text(header?['countText']).replaceAll(RegExp(r'\s*Comments?'), ''),
    sorts: [
      for (final s in all(header, 'sortFilterSubMenuRenderer').expand((s) => s['subMenuItems'] as List? ?? const []))
        if (at(s, ['serviceEndpoint', 'continuationCommand', 'token']) case final String token)
          ChipLink('${at(s, ['title'])}', token, selected: at(s, ['selected']) == true),
    ],
  );
}

/// The largest set of small pictures in the player's answer.
Storyboard? storyboard(String? spec) {
  if (spec == null) return null;
  final parts = spec.split('|');
  if (parts.length < 2) return null;
  final n = parts.length - 2;
  final f = parts.last.split('#');
  if (f.length < 8) return null;
  final nums = f.take(6).map((s) => int.tryParse(s) ?? 0).toList();
  if (nums.take(5).any((x) => x <= 0)) return null;
  return Storyboard(
    nums[0],
    nums[1],
    nums[2],
    nums[3],
    nums[4], //
    Duration(milliseconds: nums[5]),
    '${parts.first.replaceFirst(r'$L', '$n').replaceFirst(r'$N', f[6])}&sigh=${f[7]}',
  );
}

/// Captions in YouTube's "json3".
List<Cue> cues(String body) {
  final out = <Cue>[];
  for (final e in (jsonDecode(body) as Map)['events'] as List? ?? const []) {
    final segs = at(e, ['segs']);
    if (segs is! List) continue;
    final t = segs.map((s) => at(s, ['utf8']) ?? '').join().trim();
    final from = at(e, ['tStartMs']) as num? ?? 0;
    if (t.isEmpty) continue;
    out.add(
      Cue(
        Duration(milliseconds: from.toInt()),
        Duration(milliseconds: (from + (at(e, ['dDurationMs']) as num? ?? 3000)).toInt()),
        t,
      ),
    );
  }
  return out;
}

/// What's said at [t]: the last two lines, as automatic captions come one line at a time.
String cueAt(List<Cue> cues, Duration t) {
  final now = [
    for (final c in cues)
      if (c.start <= t && t < c.end) c.text,
  ];
  return (now.length > 2 ? now.sublist(now.length - 2) : now).join('\n');
}

/// How long ago "3 days ago" is, for putting videos of many channels in order.
Duration age(String when) {
  // "3 days ago", and on Shorts "3d ago".
  final m = RegExp(r'(\d+)\s*(mo|[smhdwy])').firstMatch(when);
  if (m == null) return when.isEmpty ? const Duration(days: 99999) : Duration.zero;
  const unit = {'s': 1, 'm': 60, 'h': 3600, 'd': 86400, 'w': 604800, 'mo': 2592000, 'y': 31536000};
  return Duration(seconds: int.parse(m[1]!) * unit[m[2]]!);
}
