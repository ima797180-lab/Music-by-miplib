import 'dart:convert';
import 'dart:io';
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
  const Track({required this.id, required this.title, required this.artist, required this.artwork, required this.preview});
  final String id;
  final String title;
  final String artist;
  final String artwork;
  final String preview;

  factory Track.fromJson(Map<String, dynamic> json) => Track(
    id: (json['id'] ?? json['trackId'] ?? '').toString(),
    title: (json['trackName'] ?? 'Без названия').toString(),
    artist: (json['user'] is Map ? (json['user']['name'] ?? 'Неизвестный исполнитель') : (json['artistName'] ?? 'Неизвестный исполнитель')).toString(),
    artwork: (json['artwork'] is Map ? (json['artwork']['150x150'] ?? json['artwork']['480x480'] ?? '') : (json['artworkUrl100'] ?? '')).toString(),
    preview: (json['preview'] ?? json['previewUrl'] ?? '').toString(),
  );

  Map<String, dynamic> toJson() => {
    'id': id, 'title': title, 'user': {'name': artist},
    'artwork': {'150x150': artwork}, 'preview': preview,
  };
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
    if (term.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() { loading = true; message = ''; tab = 0; });
    try {
      final uri = Uri.https('api.audius.co', '/v1/tracks/search', {
        'query': term, 'limit': '35', 'sort_method': 'relevant',
      });
      final response = await http.get(uri).timeout(const Duration(seconds: 25));
      if (response.statusCode != 200) {
        throw HttpException('Audius search returned ${response.statusCode}');
      }
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      final tracks = (json['data'] as List? ?? [])
          .map((e) => Track.fromJson(Map<String, dynamic>.from(e as Map)))
          .where((e) => e.id.isNotEmpty)
          .map((e) => Track(
            id: e.id,
            title: e.title,
            artist: e.artist,
            artwork: e.artwork,
            preview: 'https://api.audius.co/v1/tracks/${e.id}/stream',
          )).toList();
      if (!mounted) return;
      setState(() {
        results = tracks;
        if (tracks.isEmpty) message = 'Ничего не найдено. Попробуй другой запрос.';
      });
    } catch (error) {
      if (mounted) setState(() => message = 'Не удалось связаться с Audius. Проверь интернет и попробуй ещё раз.');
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
      Container(color: Colors.black.withValues(alpha: video == null ? 0.02 : 0.34)),

      SafeArea(child: Column(children: [
        _header(),
        Expanded(child: IndexedStack(index: tab, children: [
          _home(), _savedPage(), _profilePage(), _customPage(),
        ])),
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
      colors: [Color(0xFF1B1D2A), Color(0xFF0B0C11), background],
    )));
  }

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
    child: Row(children: [
      Container(width: 38, height: 38, decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .10), borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Colors.white.withValues(alpha: .14)),
      ), child: const Icon(Icons.graphic_eq_rounded, color: accent)),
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
      IconButton(onPressed: () => _search(search.text), icon: const Icon(Icons.arrow_forward_rounded, color: accent)),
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
      IconButton(onPressed: _renameProfile, icon: const Icon(Icons.edit_rounded)),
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
        IconButton(visualDensity: VisualDensity.compact, onPressed: () => _toggleSaved(track),
          icon: Icon(bookmarked ? Icons.bookmark : Icons.bookmark_border,
            color: bookmarked ? accent : Colors.white60, size: 21)),
        IconButton(visualDensity: VisualDensity.compact, onPressed: () => _play(track),
          icon: Icon(active && playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            color: accent, size: 27)),
      ]),
    ));
  }

  Widget _miniPlayer() => Padding(padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
    child: GestureDetector(onTap: _openPlayer, child: _glass(radius: 19,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Row(children: [
        const Icon(Icons.graphic_eq_rounded, color: accent, size: 25),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(current?.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          Text(current?.artist ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10, color: Colors.white54)),
        ])),
        IconButton(onPressed: () async {
          if (playing) { await audio.pause(); } else { await audio.play(); }
        }, icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: accent)),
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
          if ((current?.artwork ?? '').isNotEmpty)
            ClipRRect(borderRadius: BorderRadius.circular(20),
              child: Image.network(current!.artwork, width: 210, height: 210, fit: BoxFit.cover))
          else const Icon(Icons.album_rounded, size: 145, color: accent),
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
          IconButton.filled(onPressed: () async {
            if (playing) { await audio.pause(); } else { await audio.play(); }
          }, iconSize: 34, icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded)),
          const SizedBox(height: 8),
          const Text('Доступно превью композиции', style: TextStyle(color: Colors.white38, fontSize: 11)),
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
                color: selected ? Colors.white.withValues(alpha: .10) : Colors.transparent,
                borderRadius: BorderRadius.circular(18)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(item.$1, size: 20, color: selected ? accent : Colors.white60),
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

  Widget _glass({required Widget child, EdgeInsetsGeometry padding = const EdgeInsets.all(12), double radius = 20}) =>
    ClipRRect(borderRadius: BorderRadius.circular(radius), child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
      child: Container(padding: padding, decoration: BoxDecoration(
        color: const Color(0xFF17191F).withValues(alpha: .72),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: Colors.white.withValues(alpha: .12)),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 18, offset: Offset(0, 7))],
      ), child: child),
    ));
}
