import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
void main()=>runApp(const MyWave());
class MyWave extends StatelessWidget{
 const MyWave({super.key});
 @override Widget build(BuildContext context)=>MaterialApp(debugShowCheckedModeBanner:false,theme:ThemeData.dark(useMaterial3:true).copyWith(scaffoldBackgroundColor:const Color(0xff08090b),colorScheme:const ColorScheme.dark(primary:Color(0xffd9e3f0),surface:Color(0xff17191d))),home:const PlayerHome());
}
class Track{
 final String title,artist,artwork,preview;
 Track(this.title,this.artist,this.artwork,this.preview);
 factory Track.fromJson(Map<String,dynamic> j)=>Track(j['trackName']??'Без названия',j['artistName']??'Неизвестный исполнитель',j['artworkUrl100']??'',j['previewUrl']??'');
}
class PlayerHome extends StatefulWidget{const PlayerHome({super.key});@override State<PlayerHome> createState()=>_PlayerHomeState();}
class _PlayerHomeState extends State<PlayerHome>{
 final player=AudioPlayer(); final search=TextEditingController(); List<Track> tracks=[]; Track? current; bool loading=false,playing=false; String error='';
 Future<void> find(String q) async{
  if(q.trim().isEmpty)return;setState(()=>{loading=true,error=''});
  try{final uri=Uri.https('itunes.apple.com','/search',{'term':q,'entity':'song','limit':'30','media':'music'});final response=await http.get(uri).timeout(const Duration(seconds:15));if(response.statusCode!=200)throw Exception();final data=jsonDecode(response.body) as Map<String,dynamic>;final found=(data['results'] as List).map((e)=>Track.fromJson(e)).where((t)=>t.preview.isNotEmpty).toList();setState(()=>{tracks=found,error=found.isEmpty?'Ничего не найдено. Попробуй другое название.':''});}
  catch(_){setState(()=>error='Не удалось подключиться. Проверь интернет и повтори.');}finally{if(mounted)setState(()=>loading=false);}
 }
 Future<void> play(Track t) async{try{if(current?.preview==t.preview&&player.playing){await player.pause();}else{current=t;await player.setUrl(t.preview);await player.play();}if(mounted)setState(()=>playing=player.playing);}catch(_){if(mounted)setState(()=>error='Не удалось запустить этот фрагмент.');}}
 @override void initState(){super.initState();player.playerStateStream.listen((s){if(mounted)setState(()=>playing=s.playing);});}
 @override void dispose(){search.dispose();player.dispose();super.dispose();}
 @override Widget build(BuildContext context)=>Scaffold(body:Stack(children:[
  Positioned(top:-130,right:-90,child:Container(width:330,height:330,decoration:BoxDecoration(shape:BoxShape.circle,color:const Color(0xff75869d).withOpacity(.10)))),
  SafeArea(child:Column(children:[
   Padding(padding:const EdgeInsets.fromLTRB(22,18,22,10),child:Row(children:[const Text('my wave',style:TextStyle(fontSize:29,fontWeight:FontWeight.w600,letterSpacing:-1.2)),const Spacer(),glassIcon(Icons.graphic_eq_rounded)])),
   Padding(padding:const EdgeInsets.symmetric(horizontal:20,vertical:12),child:glass(child:TextField(controller:search,textInputAction:TextInputAction.search,onSubmitted:find,decoration:InputDecoration(border:InputBorder.none,hintText:'Найти музыку и исполнителя',prefixIcon:const Icon(Icons.search_rounded),suffixIcon:IconButton(icon:const Icon(Icons.arrow_forward_rounded),onPressed:()=>find(search.text)))))),
   Padding(padding:const EdgeInsets.fromLTRB(22,8,22,10),child:Row(children:[const Text('Для тебя',style:TextStyle(fontSize:20,fontWeight:FontWeight.w600)),const Spacer(),Text('${tracks.length} треков',style:TextStyle(color:Colors.white54,fontSize:12))])),
   Expanded(child:loading?const Center(child:CircularProgressIndicator(strokeWidth:2)):error.isNotEmpty?Center(child:Padding(padding:const EdgeInsets.all(28),child:Text(error,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white60)))):tracks.isEmpty?Center(child:Column(mainAxisSize:MainAxisSize.min,children:[Icon(Icons.search_rounded,size:54,color:Colors.white.withOpacity(.25)),const SizedBox(height:14),Text('Ищи музыку прямо здесь',style:TextStyle(color:Colors.white.withOpacity(.65),fontSize:16)),const SizedBox(height:6),Text('Результаты появятся ниже',style:TextStyle(color:Colors.white.withOpacity(.35),fontSize:12))])):ListView.separated(padding:const EdgeInsets.fromLTRB(16,0,16,130),itemCount:tracks.length,separatorBuilder:(_,__)=>const SizedBox(height:7),itemBuilder:(context,i){final t=tracks[i];final active=current?.preview==t.preview;return glass(child:ListTile(contentPadding:const EdgeInsets.symmetric(horizontal:12,vertical:3),leading:ClipRRect(borderRadius:BorderRadius.circular(9),child:t.artwork.isEmpty?const SizedBox(width:48,height:48,child:Icon(Icons.music_note)):Image.network(t.artwork.replaceFirst('100x100','200x200'),width:48,height:48,fit:BoxFit.cover,errorBuilder:(_,__,___)=>const SizedBox(width:48,height:48,child:Icon(Icons.music_note)))),title:Text(t.title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w500,fontSize:14)),subtitle:Text(t.artist,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:Colors.white.withOpacity(.48),fontSize:12)),trailing:IconButton(onPressed:()=>play(t),icon:Icon(active&&playing?Icons.pause_circle_filled_rounded:Icons.play_circle_fill_rounded,size:31))));})),
  ])),
  if(current!=null)Positioned(left:12,right:12,bottom:12,child:glass(child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:9),child:Row(children:[const Icon(Icons.album_rounded,size:35,color:Color(0xffd6dce5)),const SizedBox(width:11),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[Text(current!.title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:13,fontWeight:FontWeight.w600)),Text(current!.artist,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:Colors.white54))])),IconButton(onPressed:()=>play(current!),icon:Icon(playing?Icons.pause_rounded:Icons.play_arrow_rounded))])))),
 ]));
 Widget glass({required Widget child})=>Container(decoration:BoxDecoration(color:Colors.white.withOpacity(.065),borderRadius:BorderRadius.circular(19),border:Border.all(color:Colors.white.withOpacity(.12)),boxShadow:[BoxShadow(color:Colors.black.withOpacity(.22),blurRadius:24,offset:const Offset(0,9))]),child:ClipRRect(borderRadius:BorderRadius.circular(19),child:child));
 Widget glassIcon(IconData icon)=>Container(width:42,height:42,decoration:BoxDecoration(color:Colors.white.withOpacity(.07),shape:BoxShape.circle,border:Border.all(color:Colors.white.withOpacity(.13))),child:Icon(icon,size:20,color:const Color(0xffd9e3f0)));
}
