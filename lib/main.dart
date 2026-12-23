import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyWaveApp());
}

const accent = Color(0xFFB7A7FF);
const background = Color(0xFF08090C);

class Track {
  const Track({required this.id, required this.title, required this.artist, required this.artwork, required this.preview, this.isPreview = false});
  final String id;
  final String title;
  final String artist;
  final String artwork;
  final String preview;
  final bool isPreview;

  factory Track.fromJson(Map<String, dynamic> json) => Track(
    id: (json['id'] ?? json['trackId'] ?? '').toString(),
    title: (json['title'] ?? json['trackName'] ?? 'Без названия').toString(),
    artist: (json['user'] is Map ? (json['user']['name'] ?? 'Неизвестный исполнитель') : (json['artistName'] ?? 'Неизвестный исполнитель')).toString(),
    artwork: (json['artwork'] is Map ? (json['artwork']['150x150'] ?? json['artwork']['480x480'] ?? '') : (json['artworkUrl100'] ?? '')).toString(),
    preview: (json['preview'] ?? json['previewUrl'] ?? '').toString(),
    isPreview: json['isPreview'] == true || json['previewUrl'] != null,
  );

  Map<String, dynamic> toJson() => {
    'id': id, 'title': title, 'user': {'name': artist},
    'artwork': {'150x150': artwork}, 'preview': preview, 'isPreview': isPreview,
  };
}


class AnimatedGlowLayer extends StatefulWidget {
  const AnimatedGlowLayer({super.key});

  @override
  State<AnimatedGlowLayer> createState() => _AnimatedGlowLayerState();
}

class _AnimatedGlowLayerState extends State<AnimatedGlowLayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, child) {
      final t = _controller.value * 2 * math.pi;
      return Stack(children: [
        Positioned(
          top: 90 + math.sin(t) * 34,
          right: -90 + math.cos(t * .7) * 28,
          child: _glow(const Color(0xFF7770B8), 210),
        ),
        Positioned(
          bottom: 110 + math.cos(t * .8) * 38,
          left: -125 + math.sin(t * .6) * 24,
          child: _glow(const Color(0xFF536F91), 230),
        ),
      ]);
    },
  );

  Widget _glow(Color color, double size) => IgnorePointer(
    child: ImageFiltered(
      imageFilter: ImageFilter.blur(sigmaX: 58, sigmaY: 58),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color.withValues(alpha: .13),
        ),
      ),
    ),
  );
}

class WaveEqualizer extends StatefulWidget {
  const WaveEqualizer({super.key, required this.playing});
  final bool playing;

  @override
  State<WaveEqualizer> createState() => _WaveEqualizerState();
}

class _WaveEqualizerState extends State<WaveEqualizer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 920),
  );

  @override
  void initState() {
    super.initState();
    if (widget.playing) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant WaveEqualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.playing && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 28,
    height: 28,
    child: AnimatedBuilder(
      animation: _controller,
      builder: (context, child) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: List.generate(4, (index) {
          final wave = math.sin(_controller.value * 2 * math.pi + index * 1.35);
          final height = widget.playing ? 6 + ((wave + 1) * 7) : 5.0 + (index.isEven ? 2 : 0);
          return Container(
            width: 3.5,
            height: height,
            margin: const EdgeInsets.symmetric(horizontal: 1.2),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: widget.playing ? .95 : .65),
              borderRadius: BorderRadius.circular(4),
            ),
          );
        }),
      ),
    ),
  );
}

class MyWaveApp extends StatelessWidget {
  const MyWaveApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'My Wave',
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: background,
      colorScheme: ColorScheme.fromSeed(seedColor: accent, brightness: Brightness.dark),
      iconButtonTheme: IconButtonThemeData(style: ButtonStyle(
        foregroundColor: const WidgetStatePropertyAll(accent),
        backgroundColor: WidgetStatePropertyAll(Colors.white.withValues(alpha: .075)),
        side: WidgetStatePropertyAll(BorderSide(color: Colors.white.withValues(alpha: .13))),
        shape: const WidgetStatePropertyAll(RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(13)),
        )),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(9)),
        minimumSize: const WidgetStatePropertyAll(Size(38, 38)),
      )),
      useMaterial3: true,
      fontFamily: 'sans-serif',
      textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'sans-serif'),
    ),
    home: const WaveHome(),
  );
}

class WaveHome extends StatefulWidget {
  const WaveHome({super.key});
  @override
  State<WaveHome> createState() => _WaveHomeState();
}

class _WaveHomeState extends State<WaveHome> {
  final search = TextEditingController();
  final audio = AudioPlayer();
  final picker = ImagePicker();

  List<Track> results = [];
  List<Track> saved = [];
  Track? current;
  VideoPlayerController? video;
  String wallpaperPath = '';
  String profileName = 'Мой профиль';
  String message = '';
  bool loading = false;
  bool playing = false;
  int tab = 0;

  @override
  void initState() {
    super.initState();
    audio.playerStateStream.listen((state) {
      if (mounted) setState(() => playing = state.playing);
    });
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final raw = jsonDecode(prefs.getString('saved_tracks') ?? '[]') as List;
      saved = raw.map((e) => Track.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    } catch (_) {
      saved = [];
    }
    profileName = prefs.getString('profile_name') ?? 'Мой профиль';
    wallpaperPath = prefs.getString('wallpaper_video') ?? '';
    if (wallpaperPath.isNotEmpty && File(wallpaperPath).existsSync()) {
      await _setWallpaper(wallpaperPath, save: false);
    }
    if (mounted) setState(() {});
  }

  Future<void> _search(String query) async {
    final term = query.trim();
    if (term.isEmpty || loading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      loading = true;
      message = '';
      tab = 0;
      results = [];
    });

    try {
      List<Track> tracks = [];

      // Primary source: Audius public music catalogue.
      try {
        final audiusUri = Uri.https('api.audius.co', '/v1/tracks/search', {
          'query': term,
          'limit': '35',
          'sort_method': 'relevant',
        });
        final response = await http.get(audiusUri).timeout(const Duration(seconds: 15));
        if (response.statusCode == 200) {
          final payload = jsonDecode(response.body) as Map<String, dynamic>;
          final data = payload['data'] as List? ?? [];
          tracks = data
              .map((item) => Map<String, dynamic>.from(item as Map))
              .map((item) => Track(
                    id: (item['id'] ?? '').toString(),
                    title: (item['title'] ?? item['trackName'] ?? 'Без названия').toString(),
                    artist: (item['user'] is Map
                        ? (item['user']['name'] ?? 'Неизвестный исполнитель')
                        : 'Неизвестный исполнитель').toString(),
                    artwork: (item['artwork'] is Map
                        ? (item['artwork']['480x480'] ?? item['artwork']['150x150'] ?? '')
                        : '').toString(),
                    preview: Uri.https('api.audius.co', '/v1/tracks/${item['id']}/stream').toString(),
                  ))
              .where((track) => track.id.isNotEmpty)
              .toList();
        }
      } catch (_) {
        // Continue with the independent public catalogue below.
      }

      // Retry the public Audius catalogue through its independent discovery node.
      if (tracks.isEmpty) {
        try {
          final mirrorUri = Uri.https('discoveryprovider.audius.co', '/v1/tracks/search', {
            'query': term, 'limit': '35', 'sort_method': 'relevant',
          });
          final mirrorResponse = await http.get(mirrorUri).timeout(const Duration(seconds: 15));
          if (mirrorResponse.statusCode == 200) {
            final mirrorPayload = jsonDecode(mirrorResponse.body) as Map<String, dynamic>;
            final mirrorData = mirrorPayload['data'] as List? ?? [];
            tracks = mirrorData.map((item) => Map<String, dynamic>.from(item as Map)).map((item) => Track(
              id: (item['id'] ?? '').toString(),
              title: (item['title'] ?? 'Без названия').toString(),
              artist: (item['user'] is Map ? (item['user']['name'] ?? 'Неизвестный исполнитель') : 'Неизвестный исполнитель').toString(),
              artwork: (item['artwork'] is Map ? (item['artwork']['480x480'] ?? item['artwork']['150x150'] ?? '') : '').toString(),
              preview: Uri.https('discoveryprovider.audius.co', '/v1/tracks/${item['id']}/stream').toString(),
            )).where((track) => track.id.isNotEmpty).toList();
          }
        } catch (_) {
          // Continue to the preview-only catalogue below.
        }
      }

      // Last fallback: Apple Search provides short previews, not full tracks.
      if (tracks.isEmpty) {
        final appleUri = Uri.https('itunes.apple.com', '/search', {
          'term': term,
          'media': 'music',
          'entity': 'song',
          'limit': '35',
        });
        final response = await http.get(appleUri).timeout(const Duration(seconds: 20));
        if (response.statusCode != 200) {
          throw HttpException('Music search returned HTTP ${response.statusCode}');
        }
        final payload = jsonDecode(response.body) as Map<String, dynamic>;
        tracks = (payload['results'] as List? ?? [])
            .map((item) => Track.fromJson(Map<String, dynamic>.from(item as Map)))
            .where((track) => track.id.isNotEmpty && track.preview.isNotEmpty)
            .toList();
      }

      if (!mounted) return;
      setState(() {
        results = tracks;
        if (tracks.isEmpty) {
          message = 'Ничего не найдено. Попробуй другое название или исполнителя.';
        }
      });
    } catch (error) {
      if (mounted) {
        setState(() => message = 'Не удалось выполнить поиск. Проверь подключение к интернету и попробуй ещё раз.');
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _play(Track track) async {
    try {
      if (current?.id == track.id && playing) {
        await audio.pause();
        return;
      }
      setState(() { current = track; message = ''; });
      await audio.setUrl(track.preview);
      await audio.play();
    } catch (_) {
      if (mounted) setState(() => message = 'Не удалось воспроизвести этот фрагмент.');
    }
  }

  Future<void> _toggleSaved(Track track) async {
    setState(() {
      if (saved.any((e) => e.id == track.id)) {
        saved.removeWhere((e) => e.id == track.id);
      } else {
        saved.insert(0, track);
      }
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('saved_tracks', jsonEncode(saved.map((e) => e.toJson()).toList()));
  }

  bool _isSaved(Track track) => saved.any((e) => e.id == track.id);

  Future<void> _chooseWallpaper() async {
    try {
      final picked = await picker.pickVideo(source: ImageSource.gallery);
      if (picked == null) return;
      final source = File(picked.path);
      if (!await source.exists()) throw Exception('Video file is missing');
      final directory = await getApplicationSupportDirectory();
      final extension = picked.path.contains('.') ? picked.path.split('.').last.toLowerCase() : 'mp4';
      final destination = File('${directory.path}/my_wave_wallpaper.$extension');
      if (await destination.exists()) await destination.delete();
      final saved = await source.copy(destination.path);
      await _setWallpaper(saved.path);
    } catch (_) {
      if (mounted) setState(() => message = 'Не удалось сохранить видеообои. Выбери другое видео.');
    }
  }

  Future<void> _setWallpaper(String path, {bool save = true}) async {
    try {
      final next = VideoPlayerController.file(File(path));
      await next.initialize();
      await next.setLooping(true);
      await next.setVolume(0);
      await next.play();
      final old = video;
      if (!mounted) { await next.dispose(); return; }
      setState(() { video = next; wallpaperPath = path; });
      await old?.dispose();
      if (save) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('wallpaper_video', path);
      }
    } catch (_) {
      if (mounted) setState(() => message = 'Не получилось открыть выбранное видео.');
    }
  }

  Future<void> _removeWallpaper() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('wallpaper_video');
    await video?.dispose();
    if (mounted) setState(() { video = null; wallpaperPath = ''; });
  }

  Future<void> _renameProfile() async {
    final controller = TextEditingController(text: profileName);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1B1D23),
        title: const Text('Имя профиля'),
        content: TextField(controller: controller, autofocus: true, decoration: const InputDecoration(hintText: 'Имя')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('Сохранить')),
        ],
      ),
    );
    if (value == null || value.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('profile_name', value);
    if (mounted) setState(() => profileName = value);
  }

  @override
  void dispose() {
    search.dispose();
    audio.dispose();
    video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.transparent,
    extendBody: true,
    body: Stack(fit: StackFit.expand, children: [
      _wallpaper(),
      const Positioned.fill(child: AnimatedGlowLayer()),
      Container(color: Colors.black.withValues(alpha: video == null ? 0.02 : 0.34)),

      SafeArea(child: Column(children: [
        _header(),
        Expanded(child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 420),
          reverseDuration: const Duration(milliseconds: 300),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(0.025, 0.015), end: Offset.zero).animate(animation),
              child: child,
            ),
          ),
          child: KeyedSubtree(key: ValueKey<int>(tab), child: [
            _home(), _savedPage(), _profilePage(), _customPage(),
          ][tab]),
        )),
        if (current != null) _miniPlayer(),
        const SizedBox(height: 84),
      ])),
    ]),
    bottomNavigationBar: _navigation(),
  );

  Widget _wallpaper() {
    final v = video;
    if (v != null && v.value.isInitialized) {
      return FittedBox(fit: BoxFit.cover, child: SizedBox(
        width: v.value.size.width, height: v.value.size.height, child: VideoPlayer(v),
      ));
    }
    return const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [Color(0xFF202331), Color(0xFF101218), background],
    )));
  }

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
    child: Row(children: [
      _glass(radius: 13, padding: const EdgeInsets.all(8),
        child: const Icon(Icons.graphic_eq_rounded, color: accent, size: 22)),
      const SizedBox(width: 11),
      const Text('MY WAVE', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: 0.4)),
      const Spacer(),
      Text(['DISCOVER', 'SAVED', 'PROFILE', 'STUDIO'][tab],
        style: TextStyle(color: Colors.white.withValues(alpha: .45), fontSize: 10, letterSpacing: 0.4)),
    ]),
  );

  Widget _home() => ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 18), children: [

    _glass(child: Row(children: [
      const Icon(Icons.search_rounded, color: Colors.white60),
      const SizedBox(width: 10),
      Expanded(child: TextField(controller: search, textInputAction: TextInputAction.search,
        onSubmitted: _search, decoration: const InputDecoration(
          hintText: 'Трек или исполнитель', border: InputBorder.none,
        ))),
      _glassButton(Icons.arrow_forward_rounded, () => _search(search.text)),
    ]), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3)),
    const SizedBox(height: 22),
    Row(children: [
      const Text('Результаты', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      const Spacer(),
      if (loading) const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2)),
    ]),
    if (message.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 14),
      child: Text(message, style: const TextStyle(color: Color(0xFFFFB4AB)))),
    if (results.isEmpty && !loading && message.isEmpty)
      Padding(padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(child: Text('Здесь появятся найденные треки',
          style: TextStyle(color: Colors.white.withValues(alpha: .42))))),
    ...results.map(_trackTile),
  ]);

  Widget _savedPage() => ListView(padding: const EdgeInsets.all(20), children: [
    const Text('Сохранённое', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
    const SizedBox(height: 7),
    Text(saved.length.toString() + ' треков', style: const TextStyle(color: Colors.white54)),
    const SizedBox(height: 20),
    if (saved.isEmpty) _empty(Icons.bookmark_border_rounded, 'Пока пусто', 'Добавляй понравившиеся треки в избранное.'),
    ...saved.map(_trackTile),
  ]);

  Widget _profilePage() => ListView(padding: const EdgeInsets.all(20), children: [
    const Text('Профиль', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
    const SizedBox(height: 22),
    _glass(child: Row(children: [
      const CircleAvatar(radius: 27, backgroundColor: Color(0x332D244B),
        child: Icon(Icons.person_rounded, color: accent, size: 30)),
      const SizedBox(width: 14),
      Expanded(child: Text(profileName, style: const TextStyle(fontWeight: FontWeight.w600))),
      _glassButton(Icons.edit_rounded, _renameProfile),
    ])),
    const SizedBox(height: 12),
    _setting(Icons.bookmark_outline, 'Сохранённые треки', saved.length.toString() + ' треков',
      () => setState(() => tab = 1)),
    _setting(Icons.wallpaper_rounded, 'Живые обои', 'Выбрать видео из галереи', _chooseWallpaper),
    _setting(Icons.tune_rounded, 'Кастомизация', 'Настроить внешний вид', () => setState(() => tab = 3)),
  ]);

  Widget _customPage() => ListView(padding: const EdgeInsets.all(20), children: [
    const Text('Кастомизация', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
    const SizedBox(height: 8),
    const Text('Настрой My Wave под себя', style: TextStyle(color: Colors.white54)),
    const SizedBox(height: 22),
    _glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Цвет акцента', style: TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 15),
      Row(children: [
        _colorDot(const Color(0xFFB7A7FF)), _colorDot(const Color(0xFF8FD9C8)),
        _colorDot(const Color(0xFFFFB4C8)), _colorDot(const Color(0xFF9BC8FF)),
        _colorDot(const Color(0xFFE7D28C)),
      ]),
      const SizedBox(height: 12),
      const Text('Тёмный минималистичный стиль', style: TextStyle(color: Colors.white54, fontSize: 12)),
    ])),
    const SizedBox(height: 12),
    _setting(Icons.video_library_outlined, 'Выбрать видеообои', 'Видео из галереи телефона', _chooseWallpaper),
    if (video != null) _setting(Icons.close_rounded, 'Убрать видеообои', 'Вернуть стандартный фон', _removeWallpaper),
  ]);

  Widget _colorDot(Color color) => Container(
    margin: const EdgeInsets.only(right: 13), width: 27, height: 27,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle,
      border: Border.all(color: Colors.white70, width: 1.3)),
  );

  Widget _empty(IconData icon, String title, String subtitle) => Padding(
    padding: const EdgeInsets.only(top: 55),
    child: Column(children: [
      Icon(icon, size: 48, color: Colors.white30),
      const SizedBox(height: 15),
      Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
      const SizedBox(height: 7),
      Text(subtitle, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54)),
    ]),
  );

  Widget _trackTile(Track track) {
    final active = current?.id == track.id;
    final bookmarked = _isSaved(track);
    return Padding(padding: const EdgeInsets.only(bottom: 9), child: _glass(
      radius: 18, padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
      child: Row(children: [
        ClipRRect(borderRadius: BorderRadius.circular(11), child: track.artwork.isEmpty
          ? Container(width: 48, height: 48, color: const Color(0xFF20222A), child: const Icon(Icons.music_note))
          : Image.network(track.artwork, width: 48, height: 48, fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(width: 48, height: 48,
              color: const Color(0xFF20222A), child: const Icon(Icons.music_note)))),
        const SizedBox(width: 11),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(track.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: Colors.white54)),
        ])),
        _glassButton(bookmarked ? Icons.bookmark : Icons.bookmark_border,
          () => _toggleSaved(track), color: bookmarked ? accent : Colors.white60, size: 19),
        _glassButton(active && playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
          () => _play(track), size: 23),
      ]),
    ));
  }

  Widget _miniPlayer() => Padding(padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
    child: GestureDetector(onTap: _openPlayer, child: _glass(radius: 19,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Row(children: [
        WaveEqualizer(playing: playing),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AnimatedSwitcher(duration: const Duration(milliseconds: 320), child: Text(
            current?.title ?? '', key: ValueKey(current?.id), maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
          AnimatedSwitcher(duration: const Duration(milliseconds: 320), child: Text(
            current?.artist ?? '', key: ValueKey('artist-${current?.id}'), maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10, color: Colors.white54))),
        ])),
        _glassButton(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, () async {
          if (playing) { await audio.pause(); } else { await audio.play(); }
        }),
      ]),
    )));

  void _openPlayer() {
    showModalBottomSheet<void>(context: context, backgroundColor: Colors.transparent,
      isScrollControlled: true, builder: (ctx) => SafeArea(child: _glass(radius: 27,
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 30),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 38, height: 4, decoration: BoxDecoration(color: Colors.white30,
            borderRadius: BorderRadius.circular(4))),
          const SizedBox(height: 23),
          AnimatedContainer(
            duration: const Duration(milliseconds: 520),
            curve: Curves.easeOutCubic,
            width: playing ? 226 : 210,
            height: playing ? 226 : 210,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              boxShadow: [BoxShadow(color: accent.withValues(alpha: playing ? .22 : .08), blurRadius: playing ? 34 : 18, spreadRadius: playing ? 2 : 0)],
            ),
            child: ClipRRect(borderRadius: BorderRadius.circular(24), child: (current?.artwork ?? '').isNotEmpty
              ? Image.network(current!.artwork, fit: BoxFit.cover)
              : const ColoredBox(color: Color(0xFF20222A), child: Icon(Icons.album_rounded, size: 110, color: accent))),
          ),
          const SizedBox(height: 20),
          Text(current?.title ?? '', textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(current?.artist ?? '', style: const TextStyle(color: Colors.white60)),
          const SizedBox(height: 15),
          StreamBuilder<Duration>(stream: audio.positionStream, builder: (ctx, snapshot) {
            final position = snapshot.data ?? Duration.zero;
            final duration = audio.duration ?? const Duration(seconds: 30);
            final max = duration.inMilliseconds.toDouble().clamp(1.0, double.infinity).toDouble();
            return Column(children: [
              Slider(value: position.inMilliseconds.toDouble().clamp(0.0, max).toDouble(),
                max: max, activeColor: accent,
                onChanged: (value) => audio.seek(Duration(milliseconds: value.round()))),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(_formatTime(position), style: const TextStyle(color: Colors.white54, fontSize: 11)),
                Text(_formatTime(duration), style: const TextStyle(color: Colors.white54, fontSize: 11)),
              ]),
            ]);
          }),
          const SizedBox(height: 8),
          AnimatedScale(scale: playing ? 1.06 : 1.0, duration: const Duration(milliseconds: 260), curve: Curves.easeOutBack,
            child: IconButton.filled(onPressed: () async {
              if (playing) { await audio.pause(); } else { await audio.play(); }
            }, iconSize: 34, icon: AnimatedSwitcher(duration: const Duration(milliseconds: 180), child: Icon(
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded, key: ValueKey(playing))))),
          const SizedBox(height: 8),
          Text(current?.isPreview == true ? 'Короткое превью • Apple Music' : 'Полное воспроизведение • Audius',
            style: const TextStyle(color: Colors.white38, fontSize: 11)),
        ]),
      )));
  }

  String _formatTime(Duration value) =>
      value.inMinutes.remainder(60).toString() + ':' +
      value.inSeconds.remainder(60).toString().padLeft(2, '0');

  Widget _setting(IconData icon, String title, String subtitle, VoidCallback action) =>
    Padding(padding: const EdgeInsets.only(bottom: 9), child: _glass(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: InkWell(onTap: action, borderRadius: BorderRadius.circular(16),
        child: Row(children: [
          Icon(icon, color: accent, size: 22),
          const SizedBox(width: 13),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            Text(subtitle, style: const TextStyle(fontSize: 11, color: Colors.white54)),
          ])),
          const Icon(Icons.chevron_right_rounded, color: Colors.white38),
        ]),
      ),
    ));

  Widget _navigation() {
    const items = [
      (Icons.search_rounded, 'Поиск'), (Icons.bookmark_outline_rounded, 'Сохранено'),
      (Icons.person_outline_rounded, 'Профиль'), (Icons.tune_rounded, 'Стиль'),
    ];
    return SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 9),
      child: _glass(radius: 24, padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 7),
        child: Row(children: List.generate(items.length, (index) {
          final item = items[index];
          final selected = tab == index;
          return Expanded(child: InkWell(borderRadius: BorderRadius.circular(18),
            onTap: () => setState(() => tab = index),
            child: AnimatedContainer(duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: BoxDecoration(
                gradient: selected ? LinearGradient(
                  begin: Alignment.topLeft, end: Alignment.bottomRight,
                  colors: [Colors.white.withValues(alpha: .19), accent.withValues(alpha: .10), Colors.white.withValues(alpha: .035)],
                ) : null,
                color: selected ? null : Colors.transparent,
                borderRadius: BorderRadius.circular(18),
                border: selected ? Border.all(color: Colors.white.withValues(alpha: .22)) : null,
                boxShadow: selected ? [BoxShadow(color: accent.withValues(alpha: .10), blurRadius: 16, spreadRadius: 0)] : const [],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                AnimatedScale(scale: selected ? 1.08 : 1, duration: const Duration(milliseconds: 220), curve: Curves.easeOutBack,
                  child: Icon(item.$1, size: 20, color: selected ? accent : Colors.white60)),
                const SizedBox(height: 3),
                Text(item.$2, style: TextStyle(fontSize: 9,
                  color: selected ? Colors.white : Colors.white54)),
              ]),
            ),
          ));
        })),
      ),
    ));
  }

  Widget _glassButton(IconData icon, VoidCallback onPressed, {Color color = accent, double size = 20}) =>
    _glass(radius: 14, padding: const EdgeInsets.all(1), child: IconButton(
      onPressed: onPressed,
      icon: Icon(icon, color: color, size: size),
      style: IconButton.styleFrom(
        backgroundColor: Colors.transparent,
        foregroundColor: color,
        minimumSize: const Size(42, 42),
        padding: const EdgeInsets.all(9),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
    ));

  Widget _glass({required Widget child, EdgeInsetsGeometry padding = const EdgeInsets.all(12), double radius = 20}) =>
    ClipRRect(borderRadius: BorderRadius.circular(radius), child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 42, sigmaY: 42),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [
              const Color(0xFF9AD8FF).withValues(alpha: .16),
              const Color(0xFF445A78).withValues(alpha: .20),
              const Color(0xFF4D174F).withValues(alpha: .25),
            ],
            stops: const [0, .48, 1],
          ),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: Colors.white.withValues(alpha: .34), width: 1.15),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: .28), blurRadius: 28, offset: const Offset(0, 10)),
            BoxShadow(color: const Color(0xFF83CFFF).withValues(alpha: .055), blurRadius: 26, spreadRadius: -3),
            BoxShadow(color: Colors.white.withValues(alpha: .045), blurRadius: 1, spreadRadius: .5),
          ],
        ),
        child: Stack(children: [
          Positioned(left: 12, right: 12, top: 0, child: IgnorePointer(child: Container(
            height: 1,
            decoration: BoxDecoration(gradient: LinearGradient(colors: [
              Colors.transparent, Colors.white.withValues(alpha: .32), Colors.transparent,
            ])),
          ))),
          child,
        ]),
      ),
    ));
}
