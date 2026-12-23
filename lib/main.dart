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
      'https://discoveryprovider.audius.co/v1/tracks/$id/stream',
      m['duration'] is num ? (m['duration'] as num).toInt() : 0);
  }
  factory Track.saved(Map<String,dynamic> m)=>Track(
    (m['id']??'').toString(),(m['title']??'').toString(),(m['artist']??'').toString(),
    (m['cover']??'').toString(),(m['url']??'').toString(),
    m['duration'] is num ? (m['duration'] as num).toInt() : 0);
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
class _WaveHomeState extends State<WaveHome> {
  final q=TextEditingController(), audio=AudioPlayer(), picker=ImagePicker();
  List<Track> found=[], saved=[];
  Track? current; VideoPlayerController? wallpaper;
  String wallPath='', profile='Мой профиль', error='';
  bool loading=false, playing=false; int tab=0;

  @override void initState(){super.initState();
    audio.playerStateStream.listen((s){if(mounted)setState(()=>playing=s.playing);});
    _restore();
  }
  Future<void> _restore() async {
    final p=await SharedPreferences.getInstance();
    try{saved=(jsonDecode(p.getString('saved_tracks')??'[]') as List)
      .map((e)=>Track.saved(Map<String,dynamic>.from(e as Map))).toList();}catch(_){saved=[];}
    profile=p.getString('profile')??'Мой профиль'; wallPath=p.getString('wallpaper')??'';
    if(wallPath.isNotEmpty && File(wallPath).existsSync()) await _setWall(wallPath,save:false);
    if(mounted)setState((){});
  }

  Future<void> _search(String value) async {
    final term=value.trim(); if(term.isEmpty||loading)return;
    FocusScope.of(context).unfocus();
    setState(()=>{loading=true,error='',found=<Track>[],tab=0});
    try{
      final uri=Uri.https('discoveryprovider.audius.co','/v1/tracks/search',
        {'query':term,'limit':'30','sort_method':'relevant'});
      final r=await http.get(uri).timeout(const Duration(seconds:20));
      if(r.statusCode!=200)throw HttpException('Каталог недоступен: HTTP ${r.statusCode}');
      final body=jsonDecode(r.body) as Map<String,dynamic>;
      final tracks=(body['data'] as List? ??[])
        .map((e)=>Track.api(Map<String,dynamic>.from(e as Map)))
        .where((t)=>t.id.isNotEmpty).toList();
      if(mounted)setState(()=>{found=tracks,error=tracks.isEmpty?'Ничего не найдено. Попробуй другой запрос.':''});
    }on SocketException{if(mounted)setState(()=>error='Нет соединения. Проверь интернет.');}
    on HttpException catch(e){if(mounted)setState(()=>error=e.message);}
    catch(_){if(mounted)setState(()=>error='Музыкальный каталог сейчас недоступен.');}
    finally{if(mounted)setState(()=>loading=false);}
  }

  Future<void> _play(Track t) async {
    try{
      if(current?.id==t.id){playing?await audio.pause():await audio.play();return;}
      setState(()=>{current=t,error=''});
      await audio.setUrl(t.url); await audio.play();
    }catch(_){if(mounted)setState(()=>error='Не удалось запустить поток. Попробуй другой трек.');}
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
      final copy=await File(f.path).copy('${d.path}/my_wave_wallpaper.$ext');
      await _setWall(copy.path);
    }catch(_){if(mounted)setState(()=>error='Не удалось открыть видео.');}
  }
  Future<void> _setWall(String path,{bool save=true}) async {
    final next=VideoPlayerController.file(File(path));
    try{
      await next.initialize();await next.setLooping(true);await next.setVolume(0);await next.play();
      final old=wallpaper;if(!mounted){await next.dispose();return;}
      setState(()=>{wallpaper=next,wallPath=path});await old?.dispose();
      if(save){final p=await SharedPreferences.getInstance();await p.setString('wallpaper',path);}
    }catch(_){await next.dispose();rethrow;}
  }
  Future<void> _clearWall() async {
    final p=await SharedPreferences.getInstance();await p.remove('wallpaper');
    await wallpaper?.dispose();if(mounted)setState(()=>{wallpaper=null,wallPath=''});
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
  @override void dispose(){q.dispose();audio.dispose();wallpaper?.dispose();super.dispose();}

  @override Widget build(BuildContext context)=>Scaffold(
    extendBody:true,backgroundColor:bg,
    body:Stack(fit:StackFit.expand,children:[
      _background(),const Positioned.fill(child:IgnorePointer(child:_Glow())),
      ColoredBox(color:Colors.black.withValues(alpha:.24)),
      SafeArea(bottom:false,child:Column(children:[
        Padding(padding:const EdgeInsets.fromLTRB(22,12,22,10),child:Row(children:[
          const Text('my wave',style:TextStyle(fontSize:24,fontWeight:FontWeight.w700,letterSpacing:-1)),
          const Spacer(),Text(['DISCOVER','LIBRARY','PROFILE','SETTINGS'][tab],
            style:TextStyle(fontSize:9,letterSpacing:2,color:Colors.white.withValues(alpha:.5)))])),
        Expanded(child:AnimatedSwitcher(duration:const Duration(milliseconds:330),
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
    return const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
      begin:Alignment.topLeft,end:Alignment.bottomRight,
      colors:[Color(0xFF1A3043),Color(0xFF10131C),Color(0xFF291735),bg],stops:[0,.38,.75,1])));
  }
  Widget _page()=>tab==0?_discover():tab==1?_library():tab==2?_profilePage():_settings();

  Widget _discover()=>ListView(padding:const EdgeInsets.fromLTRB(20,18,20,24),children:[
    const Text('Найди свой звук',style:TextStyle(fontSize:30,height:1.1,fontWeight:FontWeight.w700,letterSpacing:-1.2)),
    const SizedBox(height:8),Text('Поиск и прослушивание в одном месте',style:TextStyle(color:Colors.white.withValues(alpha:.6),fontSize:13)),
    const SizedBox(height:22),
    _glass(radius:22,padding:const EdgeInsets.fromLTRB(14,2,5,2),child:Row(children:[
      Icon(Icons.search,color:Colors.white.withValues(alpha:.7)),const SizedBox(width:10),
      Expanded(child:TextField(controller:q,textInputAction:TextInputAction.search,onSubmitted:_search,
        decoration:InputDecoration(hintText:'Трек или исполнитель',hintStyle:TextStyle(color:Colors.white.withValues(alpha:.4)),border:InputBorder.none))),
      IconButton(onPressed:loading?null:()=>_search(q.text),
        icon:loading?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.arrow_forward_rounded)),
    ])),
    const SizedBox(height:23),
    if(found.isEmpty&&!loading&&error.isEmpty)_welcome(),
    if(error.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:18),child:Text(error,style:const TextStyle(color:Color(0xFFFFB4AB)))),
    if(found.isNotEmpty)Row(children:[const Text('Результаты',style:TextStyle(fontSize:19,fontWeight:FontWeight.w700)),
      const Spacer(),Text('${found.length} треков',style:const TextStyle(color:Colors.white54,fontSize:11))]),
    const SizedBox(height:12),...found.map(_trackTile),
  ]);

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
  Widget _settings()=>ListView(padding:const EdgeInsets.all(20),children:[
    const Text('Настройки',style:TextStyle(fontSize:29,fontWeight:FontWeight.w700)),
    const SizedBox(height:8),const Text('Внешний вид и фон приложения',style:TextStyle(color:Colors.white54)),
    const SizedBox(height:22),_setting(Icons.video_library_outlined,'Выбрать видеообои','Видео из галереи телефона',_pickWall),
    if(wallpaper!=null)_setting(Icons.close_rounded,'Убрать видеообои','Вернуть стандартный фон',_clearWall),
    _glass(child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('ИСТОЧНИК МУЗЫКИ',style:TextStyle(color:blue,fontSize:10,letterSpacing:1.5)),SizedBox(height:9),
      Text('Потоковое воспроизведение из открытого каталога Audius. Внешние музыкальные сервисы не открываются.',
        style:TextStyle(color:Colors.white70,height:1.5,fontSize:12))])),
  ]);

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
      IconButton(onPressed:()async{playing?await audio.pause():await audio.play();},icon:Icon(playing?Icons.pause_rounded:Icons.play_arrow_rounded)),
    ]))));
  void _openPlayer()=>showModalBottomSheet<void>(context:context,isScrollControlled:true,backgroundColor:Colors.transparent,
    builder:(ctx)=>SafeArea(child:Padding(padding:const EdgeInsets.fromLTRB(12,0,12,10),
      child:_glass(radius:30,padding:const EdgeInsets.fromLTRB(22,14,22,25),child:Column(mainAxisSize:MainAxisSize.min,children:[
        Container(width:38,height:4,decoration:BoxDecoration(color:Colors.white38,borderRadius:BorderRadius.circular(4))),
        const SizedBox(height:24),_cover(current!,MediaQuery.of(ctx).size.width*.62),const SizedBox(height:22),
        Text(current!.title,textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:21,fontWeight:FontWeight.w700)),
        const SizedBox(height:7),Text(current!.artist,style:const TextStyle(color:Colors.white60)),const SizedBox(height:18),
        StreamBuilder<Duration>(stream:audio.positionStream,builder:(ctx,s){
          final pos=s.data??Duration.zero,dur=audio.duration??Duration(seconds:current!.duration>0?current!.duration:1);
          final max=dur.inMilliseconds>0?dur.inMilliseconds.toDouble():1.0;
          return Column(children:[Slider(value:pos.inMilliseconds.toDouble().clamp(0,max),max:max,onChanged:(v)=>audio.seek(Duration(milliseconds:v.round()))),
            Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text(_time(pos)),Text(_time(dur))])]);}),
        const SizedBox(height:12),StreamBuilder<PlayerState>(stream:audio.playerStateStream,builder:(ctx,s){
          final on=s.data?.playing??false;return GestureDetector(onTap:()async{on?await audio.pause():await audio.play();},
            child:Container(width:68,height:68,decoration:BoxDecoration(shape:BoxShape.circle,gradient:const LinearGradient(colors:[blue,violet]),
              boxShadow:[BoxShadow(color:blue.withValues(alpha:.22),blurRadius:28)]),
              child:Icon(on?Icons.pause_rounded:Icons.play_arrow_rounded,color:bg,size:35)));}),
        const SizedBox(height:14),const Text('Полное воспроизведение • Audius',style:TextStyle(color:Colors.white38,fontSize:10)),
      ])))));
  Widget _cover(Track t,double size)=>ClipRRect(borderRadius:BorderRadius.circular(13),child:t.cover.isEmpty
    ?SizedBox(width:size,height:size,child:const ColoredBox(color:Color(0xFF1B2A38),child:Icon(Icons.album_rounded,color:blue)))
    :Image.network(t.cover,width:size,height:size,fit:BoxFit.cover,errorBuilder:(_,__,___)=>SizedBox(width:size,height:size,child:const ColoredBox(color:Color(0xFF1B2A38),child:Icon(Icons.album_rounded,color:blue)))));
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
                    duration: const Duration(milliseconds: 220),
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
  }) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: .17),
              const Color(0xFF83CFFF).withValues(alpha: .11),
              const Color(0xFFB779E8).withValues(alpha: .13),
              Colors.white.withValues(alpha: .035),
            ],
            stops: const [0, .35, .72, 1],
          ),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: Colors.white.withValues(alpha: .27)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .24),
              blurRadius: 26,
              offset: const Offset(0, 9),
            ),
            BoxShadow(
              color: blue.withValues(alpha: .04),
              blurRadius: 25,
              spreadRadius: -3,
            ),
          ],
        ),
        child: child,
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
