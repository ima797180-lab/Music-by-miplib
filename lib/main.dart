import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'package:url_launcher/url_launcher.dart';

void main() { WidgetsFlutterBinding.ensureInitialized(); runApp(const MyWave()); }
const bg = Color(0xFF080A10), blue = Color(0xFF9BD5FF), violet = Color(0xFFC69AFF);

class Track {
  const Track(this.id, this.title, this.artist, this.cover, this.url, [this.duration = 0]);
  final String id, title, artist, cover, url;
  final int duration;
  factory Track.api(Map<String,dynamic> m) {
    final a=m['artwork'], u=m['user'], id=(m['id']??'').toString();
    return Track(id,(m['title']??'Без названия').toString(),
      u is Map ? (u['name']??'Неизвестный исполнитель').toString() : 'Неизвестный исполнитель',
      a is Map ? (a['480x480']??a['150x150']??'').toString() : '',
      'https://api.audius.co/v1/tracks/$id/stream',
      m['duration'] is num ? (m['duration'] as num).toInt() : 0);
  }
  factory Track.saved(Map<String,dynamic> m)=>Track(
    (m['id']??'').toString(),(m['title']??'').toString(),(m['artist']??'').toString(),
    (m['cover']??'').toString(),(m['url']??'').toString(),
    m['duration'] is num ? (m['duration'] as num).toInt() : 0);
  factory Track.freeToUse(Map<String,dynamic> m) {
    final artists=m['artists'] as List? ?? [];
    var artist='Независимый артист';
    if(artists.isNotEmpty) {
      final first=artists.first;
      if(first is List && first.length>1 && first[1] is Map) artist=(first[1]['name']??artist).toString();
      else if(first is Map) artist=(first['name']??artist).toString();
    }
    final files=m['files'] is Map ? Map<String,dynamic>.from(m['files']) : <String,dynamic>{};
    final art=m['thumbnails'] is Map ? Map<String,dynamic>.from(m['thumbnails']) : <String,dynamic>{};
    return Track('ftu:${m['id']??''}',(m['title']??'Без названия').toString(),artist,
      (art['md']??art['sm']??'').toString(),(files['mp3']??'').toString(),
      m['duration'] is num ? (m['duration'] as num).round() : 0);
  }
  Map<String,dynamic> json()=>{'id':id,'title':title,'artist':artist,'cover':cover,'url':url,'duration':duration};
}

class MyWave extends StatelessWidget {
  const MyWave({super.key});
  @override Widget build(BuildContext context)=>MaterialApp(
    debugShowCheckedModeBanner:false,title:'My Wave',
    theme:ThemeData(brightness:Brightness.dark,scaffoldBackgroundColor:bg,
      colorScheme:ColorScheme.fromSeed(seedColor:blue,brightness:Brightness.dark),useMaterial3:true),
    home:const WaveHome());
}

class WaveHome extends StatefulWidget {
  const WaveHome({super.key});
  @override State<WaveHome> createState()=>_WaveHomeState();
}
class _WaveHomeState extends State<WaveHome> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final q=TextEditingController(), audio=AudioPlayer(), picker=ImagePicker();
  late final AnimationController vinylController;
  List<Track> found=[], saved=[], queue=[];
  final List<String> wallChoices=[];
  int queueIndex=-1;
  Track? current; VideoPlayerController? wallpaper;
  String wallPath='', profile='Мой профиль', error='';
  double glassStrength=.17, glassBlur=30;
  int themePreset=0;
  bool animationsEnabled=true;
  bool loading=false, playing=false; int tab=0;

  @override void initState(){super.initState();
    WidgetsBinding.instance.addObserver(this);
    vinylController=AnimationController(vsync:this,duration:const Duration(seconds:12));
    audio.playerStateStream.listen((s){if(s.playing){if(!vinylController.isAnimating)vinylController.repeat();}else{vinylController.stop(canceled:false);} if(mounted)setState(()=>playing=s.playing);});
    audio.processingStateStream.listen((state){if(state==ProcessingState.completed)_nextTrack();});
    _restore();
  }
  Future<void> _restore() async {
    final p=await SharedPreferences.getInstance();
    try{saved=(jsonDecode(p.getString('saved_tracks')??'[]') as List)
      .map((e)=>Track.saved(Map<String,dynamic>.from(e as Map))).toList();}catch(_){saved=[];}
    profile=p.getString('profile')??'Мой профиль'; wallPath=p.getString('wallpaper')??'';
    try{wallChoices.addAll((jsonDecode(p.getString('wallpaper_choices')??'[]') as List).map((e)=>e.toString()).where((e)=>File(e).existsSync()));}catch(_){}
    if(wallPath.isNotEmpty && File(wallPath).existsSync() && !wallChoices.contains(wallPath))wallChoices.insert(0,wallPath);
    glassStrength=p.getDouble('glass_strength')??.17; glassBlur=p.getDouble('glass_blur')??30;
    themePreset=p.getInt('theme_preset')??0; animationsEnabled=p.getBool('animations_enabled')??true;
    if(wallPath.isNotEmpty && File(wallPath).existsSync()) await _setWall(wallPath,save:false);
    if(mounted)setState((){});
  }

  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    final v=wallpaper;
    if(v==null||!v.value.isInitialized)return;
    if(state==AppLifecycleState.resumed){if(!v.value.isPlaying)v.play();}
    else if(state==AppLifecycleState.inactive||state==AppLifecycleState.paused){v.pause();}
  }

  Future<void> _search(String value) async {
    final term=value.trim(); if(term.isEmpty||loading)return;
    FocusScope.of(context).unfocus();
    setState(() { loading=true; error=''; found=<Track>[]; tab=0; });
    try {
      // Audius provides public read-only search and streaming endpoints.
      final uri=Uri.https('api.audius.co','/v1/tracks/search',
        {'query':term,'limit':'30','sort_method':'relevant'});
      final r=await http.get(uri).timeout(const Duration(seconds:20));
      if(r.statusCode!=200)throw HttpException('Audius временно недоступен (HTTP ${r.statusCode})');
      final body=jsonDecode(r.body) as Map<String,dynamic>;
      final tracks=(body['data'] as List? ??[])
        .map((e)=>Track.api(Map<String,dynamic>.from(e as Map))).where((t)=>t.id.isNotEmpty).toList();
      if(mounted)setState(() { found=tracks; error=tracks.isEmpty?'Ничего не найдено. Попробуй другой запрос.':''; });
    } on SocketException {if(mounted)setState(()=>error='Нет соединения. Проверь интернет.');}
    on HttpException catch(e) {if(mounted)setState(()=>error=e.message);}
    catch(_) {if(mounted)setState(()=>error='Музыкальный каталог сейчас недоступен. Попробуй ещё раз.');}
    finally {if(mounted)setState(()=>loading=false);}
  }
  Future<void> _saveStyle() async {
    final p=await SharedPreferences.getInstance();
    await p.setDouble('glass_strength',glassStrength); await p.setDouble('glass_blur',glassBlur);
    await p.setInt('theme_preset',themePreset); await p.setBool('animations_enabled',animationsEnabled);
  }

  Future<void> _play(Track t) async {
    try{
      if(current?.id==t.id){playing?await audio.pause():await audio.play();return;}
      final source=found.any((e)=>e.id==t.id)?found:(saved.any((e)=>e.id==t.id)?saved:[t]);
      setState(() { queue=List<Track>.from(source); queueIndex=queue.indexWhere((e)=>e.id==t.id); current=t; error=''; });
      await audio.setUrl(t.url); await audio.play();
    }catch(_){if(mounted)setState(()=>error='Не удалось запустить поток. Попробуй другой трек.');}
  }
  Future<void> _nextTrack() async {
    if(queue.isEmpty||queueIndex<0)return;
    queueIndex=(queueIndex+1)%queue.length; final t=queue[queueIndex];
    try{setState(()=>current=t);await audio.setUrl(t.url);await audio.play();}
    catch(_){if(mounted)setState(()=>error='Не удалось включить следующий трек.');}
  }
  Future<void> _previousTrack() async {
    if(queue.isEmpty||queueIndex<0)return;
    queueIndex=(queueIndex-1+queue.length)%queue.length; final t=queue[queueIndex];
    try{setState(()=>current=t);await audio.setUrl(t.url);await audio.play();}
    catch(_){if(mounted)setState(()=>error='Не удалось включить предыдущий трек.');}
  }
  Future<void> _save(Track t) async {
    setState(()=>saved.any((e)=>e.id==t.id)?saved.removeWhere((e)=>e.id==t.id):saved.insert(0,t));
    final p=await SharedPreferences.getInstance();
    await p.setString('saved_tracks',jsonEncode(saved.map((e)=>e.json()).toList()));
  }

  Future<void> _pickWall() async {
    try{
      final f=await picker.pickVideo(source:ImageSource.gallery); if(f==null)return;
      final d=await getApplicationSupportDirectory();
      final ext=f.path.contains('.')?f.path.split('.').last:'mp4';
      final copy=await File(f.path).copy('${d.path}/my_wave_wallpaper_${DateTime.now().millisecondsSinceEpoch}.$ext');
      await _setWall(copy.path);
    }catch(_){if(mounted)setState(()=>error='Не удалось открыть видео.');}
  }
  Future<void> _setWall(String path,{bool save=true}) async {
    final next=VideoPlayerController.file(File(path));
    try{
      await next.initialize();await next.setLooping(true);await next.setVolume(0);await next.play();
      final old=wallpaper;if(!mounted){await next.dispose();return;}
      setState(() { wallpaper=next; wallPath=path; if(!wallChoices.contains(path))wallChoices.insert(0,path); });await old?.dispose();
      if(save){final p=await SharedPreferences.getInstance();await p.setString('wallpaper',path);await p.setString('wallpaper_choices',jsonEncode(wallChoices));}
    }catch(_){await next.dispose();rethrow;}
  }
  Future<void> _clearWall() async {
    final p=await SharedPreferences.getInstance();await p.remove('wallpaper');
    await wallpaper?.dispose();if(mounted)setState(() { wallpaper=null; wallPath=''; });
  }
  Future<void> _rename() async {
    final c=TextEditingController(text:profile);
    final v=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Имя профиля'),content:TextField(controller:c,autofocus:true),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),
      FilledButton(onPressed:()=>Navigator.pop(ctx,c.text.trim()),child:const Text('Сохранить'))]));
    if(v==null||v.isEmpty)return;final p=await SharedPreferences.getInstance();
    await p.setString('profile',v);if(mounted)setState(()=>profile=v);
  }
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);q.dispose();audio.dispose();vinylController.dispose();wallpaper?.dispose();super.dispose();}

  @override Widget build(BuildContext context)=>Scaffold(
    extendBody:true,backgroundColor:bg,
    body:Stack(fit:StackFit.expand,children:[
      _background(),const Positioned.fill(child:IgnorePointer(child:_Glow())),
      ColoredBox(color:Colors.black.withValues(alpha:.08)),
      SafeArea(bottom:false,child:Column(children:[
        Padding(padding:const EdgeInsets.fromLTRB(22,12,22,10),child:Row(children:[
          const Text('my wave',style:TextStyle(fontSize:24,fontWeight:FontWeight.w700,letterSpacing:-1)),
          const Spacer(),Text(['DISCOVER','LIBRARY','PROFILE','SETTINGS'][tab],
            style:TextStyle(fontSize:9,letterSpacing:2,color:Colors.white.withValues(alpha:.5)))])),
        Expanded(child:AnimatedSwitcher(duration:Duration(milliseconds:animationsEnabled?380:0),
          transitionBuilder:(c,a)=>FadeTransition(opacity:a,child:SlideTransition(
            position:Tween<Offset>(begin:const Offset(0,.02),end:Offset.zero).animate(a),child:c)),
          child:KeyedSubtree(key:ValueKey(tab),child:_page()))),
        if(current!=null)_mini(),const SizedBox(height:101),
      ])),
    ]),
    bottomNavigationBar:_nav());

  Widget _background(){
    final v=wallpaper;if(v!=null&&v.value.isInitialized)
      return FittedBox(fit:BoxFit.cover,child:SizedBox(width:v.value.size.width,height:v.value.size.height,child:VideoPlayer(v)));
    final palettes=[
      const [Color(0xFF1A3043),Color(0xFF10131C),Color(0xFF291735),bg],
      const [Color(0xFF352044),Color(0xFF17111F),Color(0xFF432238),bg],
      const [Color(0xFF123C3B),Color(0xFF0D171B),Color(0xFF172E42),bg],
    ];
    return DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
      begin:Alignment.topLeft,end:Alignment.bottomRight,
      colors:palettes[themePreset.clamp(0,2).toInt()],stops:const [0,.38,.75,1])));
  }
  Widget _page()=>tab==0?_discover():tab==1?_library():tab==2?_profilePage():_settings();

  Widget _discover()=>ListView(padding:const EdgeInsets.fromLTRB(22,22,22,28),children:[
    Row(children:[
      Text('LISTEN NOW',style:TextStyle(fontSize:10,letterSpacing:2.8,fontWeight:FontWeight.w700,color:blue.withValues(alpha:.9))),
      const Spacer(),
      Container(width:7,height:7,decoration:BoxDecoration(shape:BoxShape.circle,color:const Color(0xFF8FE5C0),boxShadow:[BoxShadow(color:const Color(0xFF8FE5C0).withValues(alpha:.65),blurRadius:10)])),
      const SizedBox(width:7),const Text('ONLINE',style:TextStyle(fontSize:9,letterSpacing:1.8,color:Colors.white54)),
    ]),
    const SizedBox(height:19),
    const Text('Find your\nfrequency.',style:TextStyle(fontSize:37,height:1.02,fontWeight:FontWeight.w700,letterSpacing:-1.8)),
    const SizedBox(height:10),
    Text('Музыка, которая звучит именно так, как ты хочешь.',style:TextStyle(color:Colors.white.withValues(alpha:.62),fontSize:13,height:1.45)),
    const SizedBox(height:25),
    _glass(radius:24,padding:const EdgeInsets.fromLTRB(16,3,7,3),child:Row(children:[
      Icon(Icons.search_rounded,color:Colors.white.withValues(alpha:.78),size:22),const SizedBox(width:12),
      Expanded(child:TextField(controller:q,textInputAction:TextInputAction.search,onSubmitted:_search,
        style:const TextStyle(fontSize:14),decoration:InputDecoration(hintText:'Трек или исполнитель',hintStyle:TextStyle(color:Colors.white38,fontSize:14),border:InputBorder.none))),
      GestureDetector(onTap:loading?null:()=>_search(q.text),child:Container(width:43,height:43,decoration:BoxDecoration(
        shape:BoxShape.circle,gradient:LinearGradient(colors:[blue.withValues(alpha:.95),const Color(0xFFC8A6FF).withValues(alpha:.85)]),
        boxShadow:[BoxShadow(color:blue.withValues(alpha:.22),blurRadius:18)]),
        child:Center(child:loading?const SizedBox(width:17,height:17,child:CircularProgressIndicator(strokeWidth:2,color:bg)):const Icon(Icons.arrow_forward_rounded,color:bg,size:21)))),
    ])),
    const SizedBox(height:27),
    if(found.isEmpty&&!loading&&error.isEmpty)...[
      Row(children:[const Text('MOODS',style:TextStyle(fontSize:10,letterSpacing:2.2,color:Colors.white54,fontWeight:FontWeight.w600)),const Spacer(),Text('CHOOSE A VIBE',style:TextStyle(fontSize:9,letterSpacing:1.5,color:blue.withValues(alpha:.75)))]),
      const SizedBox(height:13),
      Wrap(spacing:9,runSpacing:9,children:[
        _moodChip('lofi',Icons.nightlight_round),_moodChip('phonk',Icons.bolt_rounded),
        _moodChip('indie',Icons.waves_rounded),_moodChip('electronic',Icons.graphic_eq_rounded),
      ]),
      const SizedBox(height:27),
      _glass(radius:24,padding:const EdgeInsets.all(17),child:Row(children:[
        Container(width:44,height:44,decoration:BoxDecoration(shape:BoxShape.circle,color:blue.withValues(alpha:.10),border:Border.all(color:blue.withValues(alpha:.25))),
          child:const Icon(Icons.equalizer_rounded,color:blue,size:23)),
        const SizedBox(width:14),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('Your sound space',style:TextStyle(fontSize:15,fontWeight:FontWeight.w600)),
          const SizedBox(height:4),Text('Найди трек — он начнёт играть здесь, без переходов на сайты.',style:TextStyle(fontSize:11,color:Colors.white.withValues(alpha:.58),height:1.4)),
        ])),
      ])),
    ],
    if(error.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:16),child:_glass(radius:16,child:Text(error,style:const TextStyle(color:Color(0xFFFFB4AB),fontSize:12)))),
    if(found.isNotEmpty)...[
      Row(children:[const Text('Результаты поиска',style:TextStyle(fontSize:20,fontWeight:FontWeight.w700,letterSpacing:-.5)),const Spacer(),Text('${found.length} треков',style:const TextStyle(color:Colors.white54,fontSize:11))]),
      const SizedBox(height:14),...found.map(_trackTile),
    ],
  ]);

  Widget _moodChip(String label,IconData icon)=>GestureDetector(onTap:(){q.text=label;_search(label);},
    child:_glass(radius:22,padding:const EdgeInsets.symmetric(horizontal:14,vertical:10),child:Row(mainAxisSize:MainAxisSize.min,children:[
      Icon(icon,size:15,color:blue),const SizedBox(width:7),Text(label,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w500)),
    ])));
  Widget _welcome()=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    _glass(radius:26,padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Icon(Icons.graphic_eq_rounded,size:30,color:blue),const SizedBox(height:18),
      const Text('Музыка. Ничего лишнего.',style:TextStyle(fontSize:21,fontWeight:FontWeight.w700)),
      const SizedBox(height:8),Text('Введи название песни или исполнителя. Результаты появятся здесь, музыка будет играть прямо в приложении.',
        style:TextStyle(color:Colors.white.withValues(alpha:.62),height:1.5,fontSize:13))])),
    const SizedBox(height:20),Text('ПОПРОБУЙ ПОИСК',style:TextStyle(fontSize:10,letterSpacing:1.6,color:Colors.white.withValues(alpha:.45))),
    const SizedBox(height:12),Wrap(spacing:8,runSpacing:8,children:['lofi','phonk','indie','electronic'].map((s)=>
      GestureDetector(onTap:(){q.text=s;_search(s);},child:_glass(radius:24,padding:const EdgeInsets.symmetric(horizontal:15,vertical:10),child:Text(s,style:const TextStyle(fontSize:12))))).toList()),
  ]);

  Widget _library()=>ListView(padding:const EdgeInsets.all(20),children:[
    const Text('Моя музыка',style:TextStyle(fontSize:29,fontWeight:FontWeight.w700)),
    const SizedBox(height:6),Text('${saved.length} сохранённых треков',style:const TextStyle(color:Colors.white54)),
    const SizedBox(height:22),if(saved.isEmpty)_empty('Пока пусто','Сохраняй понравившиеся треки.',Icons.library_music_outlined),
    ...saved.map(_trackTile),
  ]);
  Widget _profilePage()=>ListView(padding:const EdgeInsets.all(20),children:[
    const Text('Профиль',style:TextStyle(fontSize:29,fontWeight:FontWeight.w700)),const SizedBox(height:22),
    _glass(child:Row(children:[const CircleAvatar(radius:27,backgroundColor:Color(0x334B8EC1),child:Icon(Icons.person_outline,color:blue,size:30)),
      const SizedBox(width:14),Expanded(child:Text(profile)),IconButton(onPressed:_rename,icon:const Icon(Icons.edit_outlined))])),
    const SizedBox(height:12),_setting(Icons.library_music_outlined,'Сохранённые треки','${saved.length} композиций',()=>setState(()=>tab=1)),
    _setting(Icons.wallpaper_outlined,'Живые обои','Выбрать видео из галереи',_pickWall),
  ]);
  Widget _settings()=>ListView(padding:const EdgeInsets.fromLTRB(20,18,20,34),children:[
    const Text('Стиль и эффекты',style:TextStyle(fontSize:29,fontWeight:FontWeight.w700,letterSpacing:-.8)),
    const SizedBox(height:7),const Text('Настрой интерфейс под себя',style:TextStyle(color:Colors.white54)),
    const SizedBox(height:22),
    _glass(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('ЦВЕТОВАЯ АТМОСФЕРА',style:TextStyle(color:blue,fontSize:10,letterSpacing:1.5)),
      const SizedBox(height:14),
      Row(children:[
        _paletteChoice(0,'Arctic',[const Color(0xFF1A3043),const Color(0xFF9BD5FF)]),
        const SizedBox(width:9),_paletteChoice(1,'Violet',[const Color(0xFF432238),const Color(0xFFC69AFF)]),
        const SizedBox(width:9),_paletteChoice(2,'Ocean',[const Color(0xFF123C3B),const Color(0xFF78E0D0)]),
      ]),
      const SizedBox(height:20),
      Row(children:[const Expanded(child:Text('Плотность стекла',style:TextStyle(fontSize:13))),Text('${(glassStrength*100).round()}%',style:const TextStyle(color:blue,fontSize:12))]),
      Slider(value:glassStrength,min:.06,max:.30,onChanged:(v){setState(()=>glassStrength=v);_saveStyle();}),
      Row(children:[const Expanded(child:Text('Размытие фона',style:TextStyle(fontSize:13))),Text('${glassBlur.round()} px',style:const TextStyle(color:blue,fontSize:12))]),
      Slider(value:glassBlur,min:8,max:42,onChanged:(v){setState(()=>glassBlur=v);_saveStyle();}),
      SwitchListTile.adaptive(contentPadding:EdgeInsets.zero,value:animationsEnabled,activeColor:blue,
        title:const Text('Плавные анимации',style:TextStyle(fontSize:13)),
        subtitle:const Text('Переходы и микроэффекты',style:TextStyle(fontSize:11,color:Colors.white54)),
        onChanged:(v){setState(()=>animationsEnabled=v);_saveStyle();}),
    ])),
    const SizedBox(height:12),_wallpaperLibrary(),
    if(wallpaper!=null)_setting(Icons.close_rounded,'Убрать видеообои','Вернуть градиентный фон',_clearWall),
    const SizedBox(height:12),
    _glass(child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('МУЗЫКАЛЬНЫЕ ИСТОЧНИКИ',style:TextStyle(color:blue,fontSize:10,letterSpacing:1.5)),
      SizedBox(height:9),Text('Поиск и прослушивание через Audius — открытый музыкальный каталог. Доступность отдельных треков зависит от прав и настроек автора.',
        style:TextStyle(color:Colors.white70,height:1.5,fontSize:12)),
    ])),
  ]);

  Widget _wallpaperLibrary()=>_glass(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Row(children:[const Expanded(child:Text('ЖИВЫЕ ОБОИ',style:TextStyle(color:blue,fontSize:10,letterSpacing:1.5))),
      IconButton(onPressed:_pickWall,tooltip:'Добавить видео',icon:const Icon(Icons.add_circle_outline,color:blue))]),
    const SizedBox(height:5),
    const Text('Выбирай анимированный фон. Добавленные видео останутся здесь.',style:TextStyle(color:Colors.white60,fontSize:12,height:1.4)),
    const SizedBox(height:13),
    if(wallChoices.isEmpty) _setting(Icons.video_library_outlined,'Добавить видео','Выбрать из галереи телефона',_pickWall),
    ...wallChoices.map((path){
      final active=path==wallPath;
      final name=path.split('/').last;
      return Padding(padding:const EdgeInsets.only(bottom:8),child:InkWell(
        onTap:active?null:()=>_setWall(path),
        borderRadius:BorderRadius.circular(14),
        child:Container(padding:const EdgeInsets.symmetric(horizontal:11,vertical:10),
          decoration:BoxDecoration(borderRadius:BorderRadius.circular(14),
            color:active?blue.withValues(alpha:.13):Colors.white.withValues(alpha:.045),
            border:Border.all(color:active?blue.withValues(alpha:.55):Colors.white.withValues(alpha:.10))),
          child:Row(children:[
            Container(width:40,height:40,decoration:BoxDecoration(borderRadius:BorderRadius.circular(11),
              gradient:const LinearGradient(colors:[Color(0xFF252B43),Color(0xFF684E83)])),
              child:Icon(active?Icons.play_circle_fill_rounded:Icons.movie_outlined,color:Colors.white70)),
            const SizedBox(width:11),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(name,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w600)),
              const SizedBox(height:3),Text(active?'Сейчас установлены':'Нажми, чтобы установить',style:TextStyle(fontSize:10,color:active?blue:Colors.white54))])),
            if(active)const Icon(Icons.check_circle_rounded,color:blue,size:19)
            else const Icon(Icons.chevron_right_rounded,color:Colors.white38),
          ])),
      ));
    }),
  ]));

  Widget _paletteChoice(int index,String name,List<Color> colors)=>Expanded(child:
    GestureDetector(onTap:(){setState(()=>themePreset=index);_saveStyle();},
      child:AnimatedContainer(duration:Duration(milliseconds:animationsEnabled?260:0),
        padding:const EdgeInsets.all(10),decoration:BoxDecoration(
          borderRadius:BorderRadius.circular(16),gradient:LinearGradient(colors:colors),
          border:Border.all(color:themePreset==index?Colors.white:Colors.white24,width:themePreset==index?2:1)),
        child:Column(children:[Icon(themePreset==index?Icons.check_circle:Icons.circle_outlined,color:Colors.white,size:18),
          const SizedBox(height:7),Text(name,style:const TextStyle(fontSize:10,fontWeight:FontWeight.w600))]))));


  Widget _trackTile(Track t){
    final active=current?.id==t.id, marked=saved.any((e)=>e.id==t.id);
    return Padding(padding:const EdgeInsets.only(bottom:9),child:_glass(radius:19,padding:const EdgeInsets.symmetric(horizontal:9,vertical:8),child:Row(children:[
      _cover(t,49),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(t.title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:13,fontWeight:FontWeight.w600)),
        const SizedBox(height:4),Text(t.artist,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:Colors.white60))])),
      IconButton(onPressed:()=>_save(t),icon:Icon(marked?Icons.bookmark:Icons.bookmark_border,color:marked?blue:Colors.white70,size:20)),
      IconButton(onPressed:()=>_play(t),icon:Icon(active&&playing?Icons.pause_rounded:Icons.play_arrow_rounded,size:25)),
    ])));
  }

  Widget _mini()=>Padding(padding:const EdgeInsets.fromLTRB(14,0,14,9),child:GestureDetector(onTap:_openPlayer,
    child:_glass(radius:20,padding:const EdgeInsets.symmetric(horizontal:11,vertical:8),child:Row(children:[
      _cover(current!,43),const SizedBox(width:11),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(current!.title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w600)),
        Text(current!.artist,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10,color:Colors.white60))])),
      IconButton(onPressed:_previousTrack,icon:const Icon(Icons.skip_previous_rounded)),
      IconButton(onPressed:()async{playing?await audio.pause():await audio.play();},icon:Icon(playing?Icons.pause_rounded:Icons.play_arrow_rounded)),
      IconButton(onPressed:_nextTrack,icon:const Icon(Icons.skip_next_rounded)),
    ]))));
  void _openPlayer()=>showModalBottomSheet<void>(context:context,isScrollControlled:true,backgroundColor:Colors.transparent,
    builder:(ctx)=>SafeArea(child:Padding(padding:const EdgeInsets.fromLTRB(12,0,12,10),
      child:_glass(radius:30,padding:const EdgeInsets.fromLTRB(22,14,22,25),child:Column(mainAxisSize:MainAxisSize.min,children:[
        Container(width:38,height:4,decoration:BoxDecoration(color:Colors.white38,borderRadius:BorderRadius.circular(4))),
        const SizedBox(height:24),_cover(current!,MediaQuery.of(ctx).size.width*.62),const SizedBox(height:22),
        Text(current!.title,textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:21,fontWeight:FontWeight.w700)),
        const SizedBox(height:7),Text(current!.artist,style:const TextStyle(color:Colors.white60)),
        const SizedBox(height:17),
        StreamBuilder<Duration>(stream:audio.positionStream,builder:(ctx,snap){
          final beat=(snap.data?.inMilliseconds??0)~/140;
          return Row(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.center,
            children:List.generate(25,(i){
              final h=playing?5+((i*11+beat*7)%23):4.0;
              return AnimatedContainer(duration:Duration(milliseconds:animationsEnabled?220:0),
                curve:Curves.easeOutCubic,width:3,height:h.toDouble(),
                margin:const EdgeInsets.symmetric(horizontal:2),
                decoration:BoxDecoration(borderRadius:BorderRadius.circular(9),
                  gradient:const LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[blue,violet])));
            }));
        }),
        const SizedBox(height:18),
        StreamBuilder<Duration>(stream:audio.positionStream,builder:(ctx,s){
          final pos=s.data??Duration.zero,dur=audio.duration??Duration(seconds:current!.duration>0?current!.duration:1);
          final max=dur.inMilliseconds>0?dur.inMilliseconds.toDouble():1.0;
          return Column(children:[Slider(value:pos.inMilliseconds.toDouble().clamp(0,max),max:max,onChanged:(v)=>audio.seek(Duration(milliseconds:v.round()))),
            Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text(_time(pos)),Text(_time(dur))])]);}),
        const SizedBox(height:12),Row(mainAxisAlignment:MainAxisAlignment.center,children:[
          IconButton(onPressed:_previousTrack,icon:const Icon(Icons.skip_previous_rounded,size:34)),
          const SizedBox(width:24),
          StreamBuilder<PlayerState>(stream:audio.playerStateStream,builder:(ctx,s){
          final on=s.data?.playing??false;return GestureDetector(onTap:()async{on?await audio.pause():await audio.play();},
            child:_liquidPlayButton(on));}),
          const SizedBox(width:24),IconButton(onPressed:_nextTrack,icon:const Icon(Icons.skip_next_rounded,size:34)),
        ]),
        const SizedBox(height:14),
        TextButton.icon(onPressed:()=>launchUrl(Uri.parse('https://audius.co')),
          icon:const Icon(Icons.open_in_new,size:13),label:const Text('Музыкальный каталог • Audius',style:TextStyle(fontSize:10)),
          style:TextButton.styleFrom(foregroundColor:Colors.white54)),
      ])))));
  Widget _cover(Track t,double size) {
    final art=ClipRRect(borderRadius:BorderRadius.circular(13),child:t.cover.isEmpty
      ?SizedBox(width:size,height:size,child:const ColoredBox(color:Color(0xFF1B2A38),child:Icon(Icons.album_rounded,color:blue)))
      :Image.network(t.cover,width:size,height:size,fit:BoxFit.cover,errorBuilder:(_,__,___)=>SizedBox(width:size,height:size,child:const ColoredBox(color:Color(0xFF1B2A38),child:Icon(Icons.album_rounded,color:blue)))));
    return current?.id==t.id && playing ? RotationTransition(turns:vinylController,child:art) : art;
  }
  Widget _setting(IconData i,String title,String sub,VoidCallback fn)=>Padding(padding:const EdgeInsets.only(bottom:9),
    child:_glass(radius:18,padding:const EdgeInsets.symmetric(horizontal:14,vertical:13),child:InkWell(onTap:fn,child:Row(children:[
      Icon(i,color:blue),const SizedBox(width:13),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(title,style:const TextStyle(fontSize:13,fontWeight:FontWeight.w600)),const SizedBox(height:3),
        Text(sub,style:const TextStyle(fontSize:11,color:Colors.white54))])),
      const Icon(Icons.chevron_right_rounded,color:Colors.white38)]))));
  Widget _empty(String title,String sub,IconData i)=>Padding(padding:const EdgeInsets.only(top:65),child:Column(children:[
    Icon(i,size:48,color:Colors.white30),const SizedBox(height:14),Text(title,style:const TextStyle(fontSize:17,fontWeight:FontWeight.w600)),
    const SizedBox(height:7),Text(sub,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white54,fontSize:12))]));
  Widget _nav() {
    const items = [
      (Icons.explore_outlined, 'Поиск'),
      (Icons.library_music_outlined, 'Моя музыка'),
      (Icons.person_outline, 'Профиль'),
      (Icons.tune_rounded, 'Стиль'),
    ];
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 9),
        child: _glass(
          radius: 25,
          padding: const EdgeInsets.all(6),
          child: Row(
            children: List.generate(items.length, (i) {
              final selected = tab == i;
              return Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => tab = i),
                  child: AnimatedContainer(
                    duration: Duration(milliseconds: animationsEnabled ? 260 : 0),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      color: selected
                          ? Colors.white.withValues(alpha: .12)
                          : Colors.transparent,
                      border: selected
                          ? Border.all(color: Colors.white.withValues(alpha: .2))
                          : null,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          items[i].$1,
                          size: 21,
                          color: selected ? blue : Colors.white60,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          items[i].$2,
                          style: TextStyle(
                            fontSize: 9,
                            color: selected ? Colors.white : Colors.white54,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }

  Widget _glass({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(14),
    double radius = 22,
  }) {
    final r=BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius:r,
      child:BackdropFilter(
        filter:ImageFilter.blur(sigmaX:glassBlur.clamp(18,42).toDouble(),sigmaY:glassBlur.clamp(18,42).toDouble()),
        child:Container(
          decoration:BoxDecoration(
            borderRadius:r,
            gradient:LinearGradient(
              begin:Alignment.topLeft,end:Alignment.bottomRight,
              colors:[
                Colors.white.withValues(alpha:.115),
                const Color(0xFFB9DFFF).withValues(alpha:.045),
                const Color(0xFFB58BFF).withValues(alpha:.035),
                const Color(0xFF10131D).withValues(alpha:.22),
              ],
              stops:const [0,.28,.68,1],
            ),
            border:Border.all(color:Colors.white.withValues(alpha:.23),width:1),
            boxShadow:[
              BoxShadow(color:Colors.black.withValues(alpha:.24),blurRadius:28,offset:const Offset(0,12)),
              BoxShadow(color:blue.withValues(alpha:.075),blurRadius:24,spreadRadius:-8),
            ],
          ),
          child:Stack(children:[
            Positioned.fill(child:IgnorePointer(child:DecoratedBox(decoration:BoxDecoration(
              borderRadius:r,
              gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,
                colors:[Colors.white.withValues(alpha:.17),Colors.white.withValues(alpha:.018),Colors.black.withValues(alpha:.13)],
                stops:const [0,.12,1]),
            )))),
            Positioned(left:radius*.7,right:radius*.7,top:0,child:IgnorePointer(child:Container(height:1.2,
              decoration:BoxDecoration(gradient:LinearGradient(colors:[
                Colors.transparent,Colors.white.withValues(alpha:.78),const Color(0xFFB8DFFF).withValues(alpha:.30),Colors.transparent,
              ]))))),
            Positioned(left:0,right:0,top:1,child:IgnorePointer(child:Container(height:22,
              decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,
                colors:[Colors.white.withValues(alpha:.045),Colors.transparent]))))),
            Padding(padding:padding,child:child),
          ]),
        ),
      ),
    );
  }
  Widget _liquidPlayButton(bool on) => ClipOval(
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
      child: Container(
        width: 68,
        height: 68,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: .72),
              const Color(0xFFB8DFFF).withValues(alpha: .34),
              const Color(0xFFC49AFF).withValues(alpha: .26),
              Colors.white.withValues(alpha: .12),
            ],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: .72), width: 1.2),
          boxShadow: [
            BoxShadow(color: blue.withValues(alpha: .18), blurRadius: 26, spreadRadius: 1),
            BoxShadow(color: Colors.black.withValues(alpha: .28), blurRadius: 16, offset: const Offset(0, 7)),
          ],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(top: 3, left: 12, right: 12,
              child: Container(height: 1.2, decoration: BoxDecoration(
                gradient: LinearGradient(colors: [Colors.transparent, Colors.white.withValues(alpha: .9), Colors.transparent])))),
            Icon(on ? Icons.pause_rounded : Icons.play_arrow_rounded, color: const Color(0xFF10131A), size: 35),
          ],
        ),
      ),
    ),
  );
  String _time(Duration d)=>'${d.inMinutes.remainder(60).toString().padLeft(2,'0')}:${d.inSeconds.remainder(60).toString().padLeft(2,'0')}';
}

class _Glow extends StatelessWidget {
  const _Glow();
  @override Widget build(BuildContext context)=>Stack(children:[
    Positioned(top:70,right:-100,child:_orb(violet,240)),Positioned(bottom:140,left:-120,child:_orb(blue,260))]);
  Widget _orb(Color c,double s)=>ImageFiltered(imageFilter:ImageFilter.blur(sigmaX:65,sigmaY:65),
    child:Container(width:s,height:s,decoration:BoxDecoration(shape:BoxShape.circle,color:c.withValues(alpha:.17))));
}
