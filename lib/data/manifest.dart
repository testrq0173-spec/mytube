import 'dart:convert';

import 'parse.dart';

/// Itags whose sound is changed (evened out, voices made louder), beside the usual ones.
bool _altered(Json f) {
  if (f['isDrc'] == true) return true;
  final x = f['xtags'];
  if (x is! String) return false;
  try {
    final s = latin1.decode(base64Url.decode(base64Url.normalize(x)));
    return s.contains('drc') || s.contains('vb');
  } on FormatException {
    return false;
  }
}

String _esc(String s) => const HtmlEscape(HtmlEscapeMode.attribute).convert(s);

/// A DASH manifest of YouTube's separate picture and sound files, so that the player can
/// change quality by itself, or to the one that's asked for, without starting over.
/// Null when there's no picture or no sound with an address of its own.
String? dashManifest(List<dynamic> formats) {
  bool usable(Json f) => f['url'] is String && f['indexRange'] != null && f['initRange'] != null && !_altered(f);
  final files = formats.whereType<Json>().where(usable).toList();
  final sets = <String, List<Json>>{};
  for (final f in files) {
    final type = '${f['mimeType']}'.split(';').first;
    final codec = _codec(f);
    // AV1 is left out: many phones have no chip for it, and VP9 has every size it has.
    if (codec.startsWith('av01')) continue;
    // Dubs: one set per language.
    final track = at(f, ['audioTrack', 'id']) ?? '';
    // Two of the same size (HDR beside the usual) would confuse the choice.
    if (f['qualityLabel'] case final String q when q.contains('HDR')) continue;
    (sets['$type ${codec.split('.').first} $track'] ??= []).add(f);
  }
  final video = sets.keys.where((k) => k.startsWith('video')).toList();
  var audio = sets.keys.where((k) => k.startsWith('audio')).toList();
  if (video.isEmpty || audio.isEmpty) return null;
  // One kind of sound is enough: Opus where there is, else AAC.
  final opus = audio.where((k) => k.contains(' opus')).toList();
  if (opus.isNotEmpty) audio = opus;
  final ms = files.map((f) => int.tryParse('${f['approxDurationMs']}') ?? 0).fold(0, (a, b) => a > b ? a : b);
  final out = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8"?>'
    '<MPD xmlns="urn:mpeg:dash:schema:mpd:2011" profiles="urn:mpeg:dash:profile:isoff-on-demand:2011" '
    'type="static" minBufferTime="PT1.5S" mediaPresentationDuration="PT${ms / 1000}S"><Period>',
  );
  for (final k in [...video, ...audio]) {
    final set = sets[k]!;
    final sound = k.startsWith('audio');
    final track = set.first['audioTrack'] as Json?;
    out.write('<AdaptationSet mimeType="${k.split(' ').first}" subsegmentAlignment="true"');
    if (track != null) out.write(' lang="${_esc('${track['id']}'.split('.').first)}"');
    out.write('>');
    if (sound) {
      final original =
          track == null || '${track['displayName']}'.contains('original') || track['audioIsDefault'] == true;
      out.write('<Role schemeIdUri="urn:mpeg:dash:role:2011" value="${original ? 'main' : 'dub'}"/>');
      if (track != null) out.write('<Label>${_esc('${track['displayName']}')}</Label>');
    }
    for (final f in set) {
      out.write('<Representation id="${f['itag']}" codecs="${_esc(_codec(f))}" bandwidth="${f['bitrate']}"');
      if (sound) {
        out.write(' audioSamplingRate="${f['audioSampleRate'] ?? 48000}"');
      } else {
        out.write(' width="${f['width']}" height="${f['height']}" frameRate="${f['fps'] ?? 30}"');
      }
      final (init, index) = (f['initRange'] as Json, f['indexRange'] as Json);
      out.write(
        '><BaseURL>${_esc('${f['url']}')}</BaseURL>'
        '<SegmentBase indexRange="${index['start']}-${index['end']}">'
        '<Initialization range="${init['start']}-${init['end']}"/></SegmentBase></Representation>',
      );
    }
    out.write('</AdaptationSet>');
  }
  out.write('</Period></MPD>');
  return out.toString();
}

String _codec(Json f) => RegExp('codecs="([^"]+)"').firstMatch('${f['mimeType']}')?[1] ?? '';

/// "1080p60" for a picture of this size, however wide or tall its shape is.
int linesOf(int width, int height) {
  const long = {256: 144, 426: 240, 640: 360, 854: 480, 1280: 720, 1920: 1080, 2560: 1440, 3840: 2160, 7680: 4320};
  final side = width > height ? width : height;
  final short = width > height ? height : width;
  // Squarer than 16:9: the short side says it.
  if (side * 9 < short * 16 - 32) {
    return (long.values.toList()..sort((a, b) => (a - short).abs().compareTo((b - short).abs()))).first;
  }
  return long[(long.keys.toList()..sort((a, b) => (a - side).abs().compareTo((b - side).abs()))).first]!;
}
