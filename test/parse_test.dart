import 'package:flutter_test/flutter_test.dart';
import 'package:mytube/data/api.dart';
import 'package:mytube/data/manifest.dart';
import 'package:mytube/data/models.dart';
import 'package:mytube/data/parse.dart';

Map<String, dynamic> lockup(String id, List<Object> parts) => {
  'lockupViewModel': {
    'contentId': id,
    'contentType': 'LOCKUP_CONTENT_TYPE_VIDEO',
    'contentImage': {
      'thumbnailViewModel': {
        'image': {
          'sources': [
            {'url': 'https://i.ytimg.com/vi/$id/hq720.jpg'},
          ],
        },
        'overlays': [
          {
            'thumbnailBadgeViewModel': {'text': '1:02:03'},
          },
        ],
      },
    },
    'metadata': {
      'lockupMetadataViewModel': {
        'title': {'content': 'A title'},
        'metadata': {
          'contentMetadataViewModel': {
            'metadataRows': [
              {
                'metadataParts': [
                  {
                    'text': {'content': 'A channel'},
                  },
                ],
              },
              {'metadataParts': parts},
            ],
          },
        },
      },
    },
  },
};

Map<String, dynamic> file(int itag, String mime, {int? w, int? h, Map<String, dynamic> more = const {}}) => {
  'itag': itag,
  'url': 'https://x.test/a?itag=$itag&b=1',
  'mimeType': mime,
  'bitrate': 1000,
  'width': ?w,
  'height': ?h,
  'initRange': {'start': '0', 'end': '220'},
  'indexRange': {'start': '221', 'end': '900'},
  'approxDurationMs': '60000',
  ...more,
};

void main() {
  test('the newer kind of video, with its short words for time and views', () {
    final v =
        items([
              lockup('abc', [
                {
                  'text': {'content': '1.8B'},
                  'leadingIcon': {'name': 'PLAY_ARROW_OUTLINED'},
                },
                {
                  'text': {'content': '17y ago'},
                  'accessibilityLabel': '17 years ago',
                },
              ]),
            ]).single
            as Video;
    expect((v.id, v.title, v.channel, v.views, v.when), ('abc', 'A title', 'A channel', '1.8B views', '17 years ago'));
    expect(v.length, const Duration(hours: 1, minutes: 2, seconds: 3));
  });

  test('the older kind, live and with a full number of views', () {
    Video read(Map<String, dynamic> more) =>
        items({
              'videoRenderer': {
                'videoId': 'x',
                'title': {
                  'runs': [
                    {'text': 'T'},
                  ],
                },
                ...more,
              },
            }).single
            as Video;
    expect(
      read({
        'viewCountText': {'simpleText': '163,793 views'},
      }).views,
      '163K views',
    );
    expect(
      read({
        'badges': [
          {
            'metadataBadgeRenderer': {'style': 'BADGE_STYLE_TYPE_LIVE_NOW'},
          },
        ],
      }).live,
      true,
    );
  });

  test('numbers, clocks and ages', () {
    expect(
      [
        for (final n in [999, 1200, 15300, 1000000, 1851232257]) short(n),
      ],
      ['999', '1.2K', '15K', '1M', '1.8B'],
    );
    expect(clock('1:02:03')!.inSeconds, 3723);
    expect(clock('LIVE'), null);
    expect(age('3 days ago'), age('3d ago'));
    expect(age('Streamed 2 weeks ago').inDays, 14);
    expect(age('2 months ago') > age('5 weeks ago'), true);
  });

  test('a list goes on with either kind of token', () {
    Map<String, dynamic> token(String t) => {
      'continuationCommand': {'token': t},
    };
    expect(
      continuation([
        {
          'continuationItemRenderer': {'continuationEndpoint': token('a')},
        },
      ]),
      'a',
    );
    expect(
      continuation([
        {
          'continuationItemViewModel': {
            'continuationCommand': {'innertubeCommand': token('b')},
          },
        },
      ]),
      'b',
    );
    expect(continuation(const {}), null);
  });

  test('captions, two lines at most', () {
    final c = cues(
      '{"events":[{"tStartMs":0,"dDurationMs":4000,"segs":[{"utf8":"one"}]},'
      '{"tStartMs":1000,"dDurationMs":4000,"segs":[{"utf8":"two"}]},'
      '{"tStartMs":1500,"dDurationMs":10,"segs":[{"utf8":"\\n"}]},'
      '{"tStartMs":2000,"dDurationMs":4000,"segs":[{"utf8":"three"}]}]}',
    );
    expect(cueAt(c, const Duration(milliseconds: 500)), 'one');
    expect(cueAt(c, const Duration(milliseconds: 2500)), 'two\nthree');
    expect(cueAt(c, const Duration(seconds: 9)), '');
  });

  test('small pictures for finding a place', () {
    final s = storyboard(r'https://i.test/L$L/$N.jpg?a=1|48#27#100#10#10#0#default#rsX|160#90#108#5#5#2000#M$M#rsY')!;
    final at = s.at(const Duration(seconds: 60), const Duration(minutes: 4));
    expect(at.url, r'https://i.test/L1/M1.jpg?a=1&sigh=rsY');
    expect((at.column, at.row), (0, 1));
  });

  test('search filters as YouTube writes them', () {
    expect(const SearchFilter().params, null);
    expect(const SearchFilter(type: 1).params, 'EgIQAQ==');
    expect(const SearchFilter(sort: 3, date: 3, type: 1).params, 'CAMSBAgDEAE=');
  });

  group('manifest', () {
    test('has the sizes, one kind of sound, and no AV1 or changed sound', () {
      final m = dashManifest([
        file(248, 'video/webm; codecs="vp9"', w: 1920, h: 1080),
        file(137, 'video/mp4; codecs="avc1.640028"', w: 1920, h: 1080),
        file(399, 'video/mp4; codecs="av01.0.08M.08"', w: 1920, h: 1080),
        file(140, 'audio/mp4; codecs="mp4a.40.2"'),
        file(251, 'audio/webm; codecs="opus"'),
        file(250, 'audio/webm; codecs="opus"', more: {'isDrc': true}),
      ])!;
      final ids = RegExp('Representation id="(\\d+)"').allMatches(m).map((x) => x[1]).toList();
      expect(ids, ['248', '137', '251']);
      expect(m, contains('a?itag=248&amp;b=1'));
      expect(m, contains('indexRange="221-900"'));
      expect(m, contains('PT60.0S'));
    });
    test('knows the original among dubs', () {
      Map<String, dynamic> dub(String id, String name, bool own) => {
        'audioTrack': {'id': id, 'displayName': name, 'audioIsDefault': own},
      };
      final m = dashManifest([
        file(136, 'video/mp4; codecs="avc1.4d401f"', w: 1280, h: 720),
        file(251, 'audio/webm; codecs="opus"', more: dub('hi.3', 'Hindi', false)),
        file(251, 'audio/webm; codecs="opus"', more: dub('en.4', 'English original', true)),
      ])!;
      expect(m.indexOf('value="dub"') > m.indexOf('lang="hi"'), true);
      expect(m.indexOf('value="main"') > m.indexOf('lang="en"'), true);
    });
    test('is none without picture or sound', () {
      expect(dashManifest([file(251, 'audio/webm; codecs="opus"')]), null);
      expect(dashManifest(const []), null);
    });
    test('names sizes by lines, whatever the shape', () {
      expect(linesOf(1920, 1080), 1080);
      expect(linesOf(1920, 800), 1080);
      expect(linesOf(1080, 1920), 1080);
      expect(linesOf(1440, 1080), 1080);
      expect(linesOf(256, 144), 144);
    });
  });
}
