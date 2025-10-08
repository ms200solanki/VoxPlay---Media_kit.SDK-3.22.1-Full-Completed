import 'dart:async';
import 'dart:io';

import 'package:bitsdojo_window/bitsdojo_window.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fullscreen_window/fullscreen_window.dart';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:win32/win32.dart';
import 'package:path/path.dart' as p;

void preventSleep()
{
  // ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED
  SetThreadExecutionState(
    ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED,
  );
}

void allowSleep()
{
  // Normal state restore
  SetThreadExecutionState(ES_CONTINUOUS);
}

class Preferences
{
  static SharedPreferences? preferences;

  static prefinit() async {
    preferences = await SharedPreferences.getInstance();
  }
}

String videocodec = 'unknown';
String audiocodec = 'unknown';
String long_codec = '';
String sample_rate = '0 Hz';
String channels = '0';

int framerates = 0;
String bitrate = '0';

// final ffmpegPath = '${Directory.current.path}\\tools\\ffmpeg.exe';

String getFFmpegPath()
{
  // 1) Release build ke liye: exe ke folder ke side
  final exeDir = p.dirname(Platform.resolvedExecutable);
  final releasePath = p.join(exeDir, 'tools', 'ffmpeg.exe');
  if (File(releasePath).existsSync()) return releasePath;

  // 2) Debug / flutter run ke liye: project folder ke tools/
  final debugPath = p.join(Directory.current.path, 'tools', 'ffmpeg.exe');
  if (File(debugPath).existsSync()) return debugPath;

  throw Exception('ffmpeg.exe not found! Place it in tools folder.');
}

final ffmpegPath = getFFmpegPath();

Future<void> getVideoCodec(String videoPath) async
{
 // final ffmpegPath = r'C:\Users\Manish\Desktop\Flutter Windows Projects\voxplay\tools\ffmpeg.exe';

  final result = await Process.run(
    ffmpegPath,
    ['-i', videoPath],
  );

  // ffmpeg output usually stderr me hoti hai
  final output = result.stderr.toString();

  // Video Codec short name
  final videoCodecMatch = RegExp(r'Stream #\d+:\d+.*Video: ([^, ]+)').firstMatch(output);
  final videoCodec = videoCodecMatch?.group(1) ?? 'Not found';

  // Video Codec long name (profile / extra info inside parentheses)
  final videoCodecLongMatch = RegExp(r'Stream #\d+:\d+.*Video: [^,]+ \(([^)]+)\)').firstMatch(output);
  final videoCodecLong = videoCodecLongMatch?.group(1) ?? 'Not found';

  // Audio Codec
  final audioMatch = RegExp(r'Stream #\d+:\d+.*Audio: ([^,]+)').firstMatch(output);
  final audioCodec = audioMatch?.group(1) ?? 'Not found';

  // Frame Rate (look for something like 30 fps or 29.97 fps)
  final fpsMatch = RegExp(r'(\d+(?:\.\d+)?) fps').firstMatch(output);
  final frameRate = fpsMatch?.group(1) ?? 'Not found';

  // Audio Bitrate
  final audioBitrateMatch = RegExp(r'Audio: [^,]+,[^,]+,[^,]+,[^,]+, (\d+ kb/s)').firstMatch(output);
  final audioBitrate = audioBitrateMatch?.group(1) ?? 'Not found';

  // Audio Sample Rate
  final sampleRateMatch = RegExp(r'Audio: [^,]+, (\d+) Hz').firstMatch(output);
  final sampleRate = sampleRateMatch?.group(1) ?? 'Not found';

  // Audio Channels
  final channelMatch = RegExp(r'Audio: [^,]+, [^,]+, ([^,]+),').firstMatch(output);
  final audioChannels = channelMatch?.group(1) ?? 'Not found';

  String frameRateStr = "${frameRate}"; // ye tumhari regex se aati hai
  double frameRateDouble = double.parse(frameRateStr);
  print(frameRateDouble.round());


  videocodec = videoCodec;
  audiocodec = audioCodec;
  framerates = frameRateDouble.round();
  bitrate = audioBitrate;
  sample_rate = sampleRate;
  channels = audioChannels;
  long_codec = videoCodecLong;

  print('🎬 Video Codec: $videoCodec');
  print('🔊 Audio Codec: $audioCodec');
  print('⚡ Frame Rate: $frameRate fps');
  print('⚡ Bite Rate: $bitrate');
  print('⚡ Sample Rate: $sampleRate');
  print('⚡ channels: $channels');
}

void main(List<String> args)
async {

  WidgetsFlutterBinding.ensureInitialized();
  Preferences.prefinit();
  preventSleep(); // app start hote hi screen off nahi hogi

  final exePath = 'ffprobe.exe';
  print('📁 Current directory: ${Directory.current.path}');
  print('⚙️ Exists: ${File(exePath).existsSync()}');

  appWindow.minSize = Size(800, 150);


  appWindow.title = 'VoxPlay Video Player';

  // Media Kit init
  MediaKit.ensureInitialized();

  final filePath = args.isNotEmpty ? args[0] : null;



  runApp(MaterialApp(
    home: Homepage(filePath: filePath,),theme: ThemeData.dark(),
    debugShowCheckedModeBanner: false,
  ));
}

class Homepage extends StatefulWidget
{
  String? filePath;

  Homepage({super.key,this.filePath});

  @override
  State<Homepage> createState() => _HomepageState();
}

class _HomepageState extends State<Homepage> with WidgetsBindingObserver
{
  late Player player;
  late VideoController videoController;

  // String path = r'C:\Users\Manish\Desktop\doona.mkv';
   String path2 = r'C:\Users\Manish\Desktop\pirate.mkv';
  // String path3 = r'C:\Users\Manish\Desktop\moana.mkv';
  // String path4 = r'C:\Users\Manish\Desktop\doonas2.mkv';
  // String path5 = r'C:\Users\Manish\Desktop\VID_20250410170119103.mp4';

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  double _sliderValue = 0;

  bool isplay = true;
  bool playing = true;

  double _volume = 50.0;

  bool isVideoComplete = false;

  int selected = 0;
  bool isDilogShow = false;

  int subindex = -1;

  String str = '';

  List<AudioTrack> audioTrack = [];
  List<SubtitleTrack> subtitleTrack = [];

  AudioTrack? currentAudioTrack;
  SubtitleTrack? currentSubtitle;

  final GlobalKey subtitleButtonKey = GlobalKey();
  VoidCallback? subtitleAction;

  bool _isDialogOpen = false;

  bool mute = false;


  bool isstart = false;


  @override
  void initState()
  {

    super.initState();


    if(widget.filePath != null)
    {
      appWindow.title = '${widget.filePath!.split(RegExp(r'[\\/]+')).last.split('.').first}';


      player = Player();

      videoController = VideoController(player);

      player.open(Media(widget.filePath!));
      player.play();

      _ControlsAfterDelay();
      _startCursorTimer();

      if(Preferences.preferences?.getBool('mute') == true)
      {
        _volume = Preferences.preferences!.getDouble('v')!.toDouble();
        player.setVolume(0.0);

        print('if Condition Working?\n\n');
      }
      else if(Preferences.preferences?.getDouble('v') == null)
      {

        player.setVolume(50);
        print('Else if Condition Working?\n\n');
        print('Else if Condition Chali!');
      }
      else
      {
        _volume = Preferences.preferences!.getDouble('v')!.toDouble();
        player.setVolume(Preferences.preferences!.getDouble('v')!.toDouble());
        print('Else Condition Chali!\n\n');
      }

      player.streams.tracks.listen((tracks)
      {

        List<AudioTrack> temp = [];

        for (var track in tracks.audio)
        {
          // ✅ skip "auto" aur "no"
          if (track.id != null &&
              track.id.toLowerCase() != 'auto' &&
              track.id.toLowerCase() != 'no') {
            temp.add(track); // 👈 Direct AudioTrack object store
          }
        }

        setState(() {
          audioTrack = temp;
        });

        if(isstart == false)
        {
          player.setAudioTrack(audioTrack.first);
          currentAudioTrack = audioTrack.first;

          player.setSubtitleTrack(SubtitleTrack.no());
          currentSubtitle = SubtitleTrack.no();
        }

        isstart = true;

      },);

      player.streams.tracks.listen((tracks)
      {

        List<SubtitleTrack> temp = [];

        for (var track in tracks.subtitle) {
          // ✅ skip "auto" aur "no"
          if (track.id != null &&
              track.id.toLowerCase() != 'auto' &&
              track.id.toLowerCase() != 'no') {
            temp.add(track); // 👈 Direct SubtitleTrack object store
          }
        }

        setState(() {
          subtitleTrack = temp;
        });


      },);


      setState(() {
        selected = 0;
      });

      player.streams.position.listen((pos)
      {
        if (mounted) {
          setState(() {
            _position = pos;
            _sliderValue = pos.inMilliseconds.toDouble();
          });
          setState(() {
            _sliderValue = pos.inMilliseconds.toDouble();
          });
        }
      });

      // Listen for duration updates
      player.streams.duration.listen((dur)
      {
        setState(() {
          _duration = dur;
        });
      });

      player.streams.duration.listen((duration)
      {
        initResolution();
        getFormatFromPath(widget.filePath!);
        getInfo();

        if (duration != Duration.zero) {
          print("✅ Video initialize ho gaya, duration: $duration");
          initilize = true;
        }
      });

      // Video complete hone ka event listen karo
      player.streams.completed.listen((completed)
      {
        if (completed)
        {
          player.pause();
          isplay = false;
          playing = false;
          isVideoComplete = true;
          _showControls = true;
          _showCursor = true;
          print('Video Has Bin Completed!\n\n\n\n\n\n\n\n\n\n');

          if(_isDialogOpen == true)
          {
            Navigator.pop(context);
          }
        }
      });

      getMetadata();

    }

    WidgetsBinding.instance.addObserver(this);

    if(widget.filePath != null)
    {
      _initializePlayer(widget.filePath!);
    }

    RawKeyboard.instance.addListener(_handleSpace);
    RawKeyboard.instance.addListener(_handleF11);
    RawKeyboard.instance.addListener(_handleEsc);
    RawKeyboard.instance.addListener(_handleMute);
    RawKeyboard.instance.addListener(_handleVolume);
    RawKeyboard.instance.addListener(_handleVolumeWS);
    RawKeyboard.instance.addListener(_handleSub);
    RawKeyboard.instance.addListener(_handleKeyEvent);
    RawKeyboard.instance.addListener(_handleseekAD);

  }

  Future<void> _initializePlayer(String path) async
  {
    // ⏹ On complete
    player.streams.completed.listen((completed) {
      if (completed) {
        player.pause();
        isplay = false;
        playing = false;
        isVideoComplete = true;
        _showControls = true;
        _showCursor = true;

        if (_isDialogOpen == true) {
          Navigator.pop(context);
        }
      }
    });
  }

  void _handleSpace(RawKeyEvent event)
  {
    if(widget.filePath != null)
    {
      if (event is RawKeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.space)
      {

        if(mounted)
        {
          if(isVideoComplete == false)
          {
            setState(()
            {
              if(isplay == true)
              {
                isplay = false;
                player.pause();
                playing = false;
              }
              else
              {
                isplay = true;
                player.play();
                playing = true;
              }
              isVideoComplete = false;
            });
            _ControlsAfterDelay();
            _startCursorTimer();
          }
          else
          {
            player.open(Media(
              widget.filePath!,
            ));

            player.streams.position.listen((pos)
            {
              if (mounted) {
                setState(() {
                  _position = pos;
                  print('Else Position = ${_position}');
                  _sliderValue = pos.inMilliseconds.toDouble();
                });
              }
            });

            // Listen for duration updates
            player.streams.duration.listen((dur)
            {
              setState(() {
                _duration = dur;
              });
            });

            isplay = true;
            playing = true;
            player.play();
            setState(() {
              print('Else Condition Working hai?\n\n');
              isVideoComplete = false;
            });
            _ControlsAfterDelay();
            _startCursorTimer();
          }
        }

      }
    }
  }

  void _handleF11(RawKeyEvent event)
  async {

    if (event is RawKeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.f11)
    {
      _toggleFullscreen();
    }
  }

  void _handleEsc(RawKeyEvent event)
  async {

    if (event is RawKeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape)
    {
      FullScreenWindow.setFullScreen(false);
      isFullscreen = false;
    }
  }

  void _handleMute(RawKeyEvent event)
  async {

    if(widget.filePath != null)
    {
      if (event is RawKeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.keyM)
      {
        if(_volume != 0.0)
        {
          if(Preferences.preferences?.getBool('mute') == false || Preferences.preferences?.getBool('mute') == null)
          {
            mute = true;
            player.setVolume(0.0);
            Preferences.preferences?.setBool('mute', true);
            print('mute = ${mute}');
            setState(() {

            });
          }
          else
          {
            mute = false;
            player.setVolume(Preferences.preferences!.getDouble('v')!.toDouble());
            Preferences.preferences?.setBool('mute', false);
            print('mute = ${mute}');
            setState(() {

            });
          }
        }
      }
    }
  }

  bool isSeek = false;
  bool _showvolume = false;
  String volumeType = '';

  void _handleVolume(RawKeyEvent event) async
  {

    if(widget.filePath != null)
    {
      if(isVideoComplete == false || widget.filePath != null)
      {
        if(_isDialogOpen == false)
        {
          if (event is RawKeyDownEvent)
          {
            if (event.logicalKey == LogicalKeyboardKey.arrowUp)
            {

              if(_volume <= 100)
              {
                setState(() {
                  // _volume = _volume.clamp(0, 95) + 5;
                  _volume = (_volume + 5).clamp(0, 100).toDouble();

                  if(Preferences.preferences?.getBool('mute') == false || Preferences.preferences?.getBool('mute') == null)
                  {
                    player.setVolume(_volume);
                  }

                  Preferences.preferences?.setDouble('v', _volume);
                  isSeek = false;
                  print('Seek Volume Type = ${isSeek}');
                  volumeType = 'audio';
                  _showvolume = true;
                  delay();
                });
              }

            }
            else if (event.logicalKey == LogicalKeyboardKey.arrowDown)
            {
              // Volume DOWN
              setState(() {

                if(_volume > 0.0)
                {
                  setState(() {
                    _volume = (_volume - 5).clamp(0, 95).toDouble();
                    if(Preferences.preferences?.getBool('mute') == false || Preferences.preferences?.getBool('mute') == null)
                    {
                      player.setVolume(_volume);
                    }

                    Preferences.preferences?.setDouble('v', _volume);
                    isSeek = false;
                    print('Seek Volume Type = ${isSeek}');
                    volumeType = 'audio';
                    _showvolume = true;
                    delay();
                  });
                }

                isSeek = false;
                volumeType = 'audio';
                _showvolume = true;
                print('Seek Volume Type = ${isSeek}');
                delay();
              });

            }
          }

        }
      }
    }

  }

  void _handleVolumeWS(RawKeyEvent event) async
  {
    if(widget.filePath != null)
    {
      if(isVideoComplete == false || widget.filePath != null)
      {
        if(_isDialogOpen == false)
        {
          if (event is RawKeyDownEvent)
          {
            if (event.logicalKey == LogicalKeyboardKey.keyW)
            {
              if(_volume <= 100)
              {
                setState(()
                {
                  _volume = (_volume + 5).clamp(0, 100).toDouble();
                  if(Preferences.preferences?.getBool('mute') == false || Preferences.preferences?.getBool('mute') == null)
                  {
                    player.setVolume(_volume);
                  }

                  Preferences.preferences?.setDouble('v', _volume);
                  isSeek = false;
                  print('Seek Volume Type = ${isSeek}');
                  volumeType = 'audio';
                  _showvolume = true;
                  delay();
                });
              }

            }
            else if (event.logicalKey == LogicalKeyboardKey.keyS)
            {
              if(_volume > 0.0)
              {
                setState(()
                {
                  _volume = (_volume - 5).clamp(0, 95).toDouble();
                  if(Preferences.preferences?.getBool('mute') == false || Preferences.preferences?.getBool('mute') == null)
                  {
                    player.setVolume(_volume);
                  }

                  Preferences.preferences?.setDouble('v', _volume);
                  isSeek = false;
                  print('Seek Volume Type = ${isSeek}');
                  volumeType = 'audio';
                  _showvolume = true;
                  delay();
                });
              }

            }
          }

        }
      }

    }
  }

  void _handleSub(RawKeyEvent event) async
  {
    if(widget.filePath != null && initilize == true)
    {
      if (event is RawKeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.keyV &&
          !_isDialogOpen)
      {

        print('length = ${subtitleTrack.length}');
        _isDialogOpen = true; // mark dialog as open

        await showDialog(barrierColor: Colors.transparent,
          context: context,
          builder: (context) {
            return Align(
              alignment: Alignment.bottomCenter, // bottom center me align
              child: Padding(
                padding: const EdgeInsets.only(bottom: 30), // thoda upar uthane ke liye
                child: StatefulBuilder(builder: (context, setModemState) {

                  return LayoutBuilder(builder: (context, constraints) {

                    return SafeArea(child: Container(height: MediaQuery.of(context).size.height*0.4,decoration: BoxDecoration(border: Border(left: BorderSide(color: Colors.white24,width: 1),right: BorderSide(color: Colors.white24,width: 1),top: BorderSide(color: Colors.white24,width: 1),bottom: BorderSide(color: Colors.white24,width: 1),)),width: MediaQuery.of(context).size.width*0.4,
                      child: Material(
                        child: CustomScrollView(slivers: [
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.all(16.0),
                              child: Column(children: [
                                SizedBox(height: 5),
                                Text('Audio Track & Subtitle', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                                SizedBox(height: 10),
                                DefaultTabController(length: 2, child: Column(children: [
                                  TabBar(
                                    indicatorColor: Colors.orange,
                                    labelColor: Colors.orange,
                                    unselectedLabelColor: Colors.white,
                                    tabs: [
                                      Tab(text: 'Audio'),
                                      Tab(text: 'Subtitle'),
                                    ],onTap: (value) {
                                    setModemState(() {
                                      selected = value;
                                      print('Selected = ${selected}');
                                      setState(() {
                                        print('SubtitleTrack list length = ${subtitleTrack.length}');
                                      });
                                    });
                                  },
                                  ),
                                ],),),
                              ],),
                            ),
                          ),
                          selected == 0 ? SliverList(delegate: SliverChildBuilderDelegate(
                                (context, index) {

                              return ListTile(title: Text('Disable Audio:'),trailing: Preferences.preferences?.getBool('mute') == true || _volume == 0.0 ? Icon(Icons.check) : null,onTap: () {
                                setState(() {
                                  player.setVolume(0.0);
                                  mute = true;
                                  Preferences.preferences?.setBool('mute', true);
                                });
                                Navigator.of(context).pop();
                              },);
                            },
                            childCount: 1, // jitne chaho utne items
                          ),) : SliverList(delegate: SliverChildBuilderDelegate(
                                (context, index) {

                              return ListTile(title: Text('Disable Subtitle:'),onTap: () {
                                setState(() {
                                  player.setSubtitleTrack(SubtitleTrack.no());
                                  currentSubtitle = SubtitleTrack.no();
                                  print('null subtitlese =m ${SubtitleTrack.no()}');
                                });
                                Navigator.of(context).pop();
                              },trailing: currentSubtitle == SubtitleTrack.no() ? Icon(Icons.check) : null,);
                            },
                            childCount: 1, // jitne chaho utne items
                          ),),
                          selected == 0 ? SliverList(
                            delegate: SliverChildBuilderDelegate(
                                  (context, index) {

                                return audioTrack.isEmpty ? Center(child: Text('No AudioTrack Found!'),) :  ListTile(title: Text('Track ${index+1} - [${audioTrack[index].language == null ? 'Unknow' : audioTrack[index].language}]'),onTap: ()
                                {

                                  player.setAudioTrack(
                                    audioTrack[index],
                                  );
                                  print('AudioTrack list = ${audioTrack[index]}');
                                  setModemState((){});
                                  setState(() {
                                    currentAudioTrack = audioTrack[index];
                                  });
                                  Navigator.pop(context);


                                },trailing: currentAudioTrack == audioTrack[index] ? Icon(Icons.check, color: Colors.greenAccent) : null,);
                              },
                              childCount: audioTrack.isEmpty ? 1 : audioTrack.length, // jitne chaho utne items
                            ),
                          ) : SliverList(
                            delegate: SliverChildBuilderDelegate(
                                  (context, index) {

                                return subtitleTrack.isEmpty ? Center(child: Text('No AudioTrack Found!'),) :  ListTile(title: Text('${subtitleTrack[index].language}'),onTap: () {
                                  setState(() {
                                    setModemState(() {
                                      player.setSubtitleTrack(subtitleTrack[index]);
                                      print('Selected Subtitles = ${subtitleTrack[index]}');
                                      currentSubtitle = subtitleTrack[index];

                                    });
                                  });
                                  Navigator.of(context).pop();
                                },trailing: currentSubtitle == subtitleTrack[index] ? Icon(Icons.check,color: Colors.greenAccent,) : null,);
                              },
                              childCount: subtitleTrack.isEmpty ? 1 : subtitleTrack.length, // jitne chaho utne items
                            ),
                          ),

                        ]),),),);

                  },);

                },),
              ),
            );
          },
        ).then((value) {
          setState(() {
            selected = 0;
          });
        },);

        _isDialogOpen = false; // mark dialog as closed after it is dismissed

      }
    }
  }

  Timer? _seekTimer;

  Future<void> _seekBy(Duration offset) async
  {
    final pos = player.state.position;
    final dur = player.state.duration;

    if (dur == Duration.zero) return; // video not loaded yet

    final newPos = pos + offset;

    _showvolume = true;
    isSeek = true;
    delay();

    if(isVideoComplete == false)
    {
      if (newPos < Duration.zero)
      {
        await player.seek(Duration.zero);
      } else if (newPos > dur) {
        await player.seek(dur);
      } else {
        await player.seek(newPos);
      }
    }

  }

  void _handleKeyEvent(RawKeyEvent event)
  {
    final stepMs =
    (_duration.inMilliseconds * 0.003).round().clamp(8000, 27000);
    final step = Duration(milliseconds: stepMs);

    if(isVideoComplete == false)
    {
      // Right arrow
      if (event.logicalKey == LogicalKeyboardKey.arrowRight)
      {
        if (event is RawKeyDownEvent && _seekTimer == null) {
          // single jump
          _seekBy(step);

          // start smooth seek
          _seekTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
            _seekBy(step);
          });
        } else if (event is RawKeyUpEvent) {
          _seekTimer?.cancel();
          _seekTimer = null;
        }
      }
      // Left arrow
      if (event.logicalKey == LogicalKeyboardKey.arrowLeft)
      {
        if (event is RawKeyDownEvent && _seekTimer == null) {
          // single jump
          _seekBy(const Duration(seconds: -5));

          // start smooth seek
          _seekTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
            _seekBy(const Duration(seconds: -2));
          });
        } else if (event is RawKeyUpEvent) {
          _seekTimer?.cancel();
          _seekTimer = null;
        }
      }

    }

  }

  void _handleseekAD(RawKeyEvent event)
  {
    final stepMs =
    (_duration.inMilliseconds * 0.003).round().clamp(8000, 27000);
    final step = Duration(milliseconds: stepMs);

    if(isVideoComplete == false)
    {
      // Right arrow
      if (event.logicalKey == LogicalKeyboardKey.keyD)
      {
        if (event is RawKeyDownEvent && _seekTimer == null) {
          // single jump
          _seekBy(step);

          // start smooth seek
          _seekTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
            _seekBy(step);
          });
        } else if (event is RawKeyUpEvent) {
          _seekTimer?.cancel();
          _seekTimer = null;
        }
      }
      // Left arrow
      if (event.logicalKey == LogicalKeyboardKey.keyA)
      {
        if (event is RawKeyDownEvent && _seekTimer == null) {
          // single jump
          _seekBy(const Duration(seconds: -5));

          // start smooth seek
          _seekTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
            _seekBy(const Duration(seconds: -2));
          });
        } else if (event is RawKeyUpEvent) {
          _seekTimer?.cancel();
          _seekTimer = null;
        }
      }

    }

  }


  Timer? sv;
  void delay()
  {
    sv?.cancel();

    sv = Timer(const Duration(milliseconds: 200), () {
      if (_showvolume == true) {
        setState(() {
          _showvolume = false;
        });
      }
    });
  }

  bool _showControls = true;

  Timer? _hideTimer;
  void _ControlsAfterDelay()
  {
    _hideTimer?.cancel();
    _hideTimer = Timer(Duration(seconds: 2), () async {
      if (mounted && isplay == true) {
        setState(() {
          _showControls = false;
        });

      }
    });

  }

  bool _showCursor = true; // Cursor visibility
  Timer? _cursorHideTimer;
  // Restart cursor timer
  void _startCursorTimer()
  {
    _cursorHideTimer?.cancel();
    setState(() => _showCursor = true);
    if(playing == true)
    {
      _cursorHideTimer = Timer(const Duration(seconds: 2), () {
        setState(() => _showCursor = false);
      });
    }
  }

  bool isFullscreen = false;

  void _toggleFullscreen() async
  {

    if(isFullscreen)
    {
      FullScreenWindow.setFullScreen(false);
    }
    else
    {
      FullScreenWindow.setFullScreen(true);
    }

    setState(() {
      isFullscreen = !isFullscreen;
      _ControlsAfterDelay();
      _startCursorTimer();
    });
  }


  String _formatDuration(Duration duration)
  {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final twoDigitMinutes = twoDigits(duration.inMinutes.remainder(60));
    final twoDigitSeconds = twoDigits(duration.inSeconds.remainder(60));
    return '${duration.inHours > 0 ? '${twoDigits(duration.inHours)}:' : ''}$twoDigitMinutes:$twoDigitSeconds';
  }

  bool initilize = false;
  Future<void> _pickVideo() async
  {
    FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.video,
    );

    if (result != null && result.files.single.path != null)
    {
      if(widget.filePath != null)
      {
        isplay = true;
        playing = true;
        isVideoComplete = false;
        initilize = false;
        fileSize = '';
        player.dispose();

        // if(mounted)
        // {
        //   Navigator.pop(context);
        // }
      }

      widget.filePath = result.files.single.path!;

      appWindow.title = '${widget.filePath!.split(RegExp(r'[\\/]+')).last.split('.').first}';

      player = Player();


      videoController = VideoController(player);

      player.open(Media(widget.filePath!));
      player.play();

      _ControlsAfterDelay();
      _startCursorTimer();


      if(Preferences.preferences?.getBool('mute') == true)
      {
        _volume = Preferences.preferences!.getDouble('v')!.toDouble();
        player.setVolume(0.0);

        print('if Condition Working?\n\n');
      }
      else if(Preferences.preferences?.getDouble('v') == null)
      {
        Preferences.preferences?.setDouble('v', 50);
        player.setVolume(50);
        print('Else if Condition Working?\n\n');
        print('Else if Condition Chali!');
      }
      else
      {
        _volume = Preferences.preferences!.getDouble('v')!.toDouble();
        player.setVolume(Preferences.preferences!.getDouble('v')!.toDouble());
        print('Else Condition Chali!\n\n');
      }

      player.streams.tracks.listen((tracks)
      {

        List<AudioTrack> temp = [];

        for (var track in tracks.audio)
        {
          // ✅ skip "auto" aur "no"
          if (track.id != null &&
              track.id.toLowerCase() != 'auto' &&
              track.id.toLowerCase() != 'no') {
            temp.add(track); // 👈 Direct AudioTrack object store
          }
        }

        setState(() {
          audioTrack = temp;
        });

        if(isstart == false)
        {
          player.setAudioTrack(audioTrack.first);
          currentAudioTrack = audioTrack.first;

          player.setSubtitleTrack(SubtitleTrack.no());
          currentSubtitle = SubtitleTrack.no();
        }

        isstart = true;

      },);

      player.streams.tracks.listen((tracks)
      {

        List<SubtitleTrack> temp = [];

        for (var track in tracks.subtitle) {
          // ✅ skip "auto" aur "no"
          if (track.id != null &&
              track.id.toLowerCase() != 'auto' &&
              track.id.toLowerCase() != 'no') {
            temp.add(track); // 👈 Direct SubtitleTrack object store
          }
        }

        setState(() {
          subtitleTrack = temp;
        });


      },);


      setState(() {
        selected = 0;
      });

      player.streams.position.listen((pos)
      {
        if (mounted) {
          setState(() {
            _position = pos;
            _sliderValue = pos.inMilliseconds.toDouble();
          });
          setState(() {
            _sliderValue = pos.inMilliseconds.toDouble();
          });
        }
      });

      // Listen for duration updates
      player.streams.duration.listen((dur)
      {
        setState(() {
          _duration = dur;
        });
      });

      player.streams.duration.listen((duration)
      {
        initResolution();
        getFormatFromPath(widget.filePath!);
        getInfo();
        if (duration != Duration.zero) {
          print("✅ Video initialize ho gaya, duration: $duration");
          initilize = true;
        }
      });


      _initializePlayer(widget.filePath!);

      getMetadata();
    }


  }

  Future<void> getMetadata()
  async {
    await getVideoCodec(widget.filePath!);

  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state)
  {
    if (state == AppLifecycleState.detached)
    {
      // Jab app band hone wali hai
      debugPrint("Windows app close hone wali hai");
      if(mounted)
      {
        player.dispose();
      }
      // Yahan apna save/cleanup ka code likho
      allowSleep();
    }
  }

  double _speed = 1.0;

  int quarterTurns = 0; // 0 = normal, 1 = 90°, 2 = 180°, 3 = 270°

  void rotateVideo()
  {
    setState(() {
      quarterTurns = (quarterTurns + 1) % 4; // 90° rotate each time
      _rotate = true;
    });

    if(quarterTurns == 0)
    {
      Rotate = 'Portrait Down';
    }
    else if(quarterTurns == 1)
    {
      Rotate = 'Landscape Left';
    }
    else if(quarterTurns == 3)
    {
      Rotate = 'Landscape Right';
    }
    else if(quarterTurns == 2)
    {
      Rotate = 'Portrait Up';
    }

    rotates();

  }

  String Rotate = '';
  bool _rotate = false;

  Timer? rt;
  void rotates()
  {
    rt?.cancel();

    rt = Timer(const Duration(milliseconds: 300), () {
      if (_rotate == true) {
        setState(() {
          _rotate = false;
        });
      }
    });
  }

  String quality = '';
  void initResolution()
  {
    print('\n\n initResolution Call Hua!\n');

    if (player.state.height == 1280 && player.state.width == 720) {
      quality = '720P/HD';
      print('Quality = ${quality}');
    } else if (player.state.height == 720 && player.state.width == 1280) {
      quality = '720P/HD';
      print('Quality = ${quality}');
    } else if (player.state.height == 720 && player.state.width == 1278) {
      quality = '720P/HD';
      print('Quality = ${quality}');
    } else if (player.state.height == 1278 && player.state.width == 720) {
      quality = '720P/HD';
      print('Quality = ${quality}');
    } else if (player.state.height == 1280 && player.state.width == 718) {
      quality = '720P/HD';
      print('Quality = ${quality}');
    } else if (player.state.height == 718 && player.state.width == 1280) {
      quality = '720P/HD';
      print('Quality = ${quality}');
    } else if (player.state.height == 720 && player.state.width == 960) {
      quality = '720P';
    } else if (player.state.height == 960 && player.state.width == 720) {
      quality = '720P';
    } else if (player.state.height == 720 && player.state.width == 800) {
      quality = '720P';
    } else if (player.state.height == 800 && player.state.width == 720) {
      quality = '720P';
    } else if (player.state.height == 1080 && player.state.width == 1920) {
      quality = '1080P/FULL HD';
      print('Quality = ${quality}');
    } else if (player.state.height == 1920 && player.state.width == 1080) {
      quality = '1080P/FULL HD';
      print('Quality = ${quality}');
    }
    else if (player.state.height == 800 && player.state.width == 1920)
    {
      quality = '1080P/FULL HD';
    }
    else if (player.state.height == 1920 && player.state.width == 800) {
      quality = '1080P/FULL HD';
    }
    else if (player.state.height == 1906 && player.state.width == 1080) {
      quality = '1080P/FULL HD';
      print('Quality = ${quality}');
    } else if (player.state.height == 1080 && player.state.width == 1906) {
      quality = '1080P/FULL HD';
      print('Quality = ${quality}');
    } else if (player.state.height == 1080 && player.state.width == 1440) {
      quality = '1080P';
      print('Quality = ${quality}');
    } else if (player.state.height == 1440 && player.state.width == 1080) {
      quality = '1080P';
      print('Quality = ${quality}');
    } else if (player.state.height == 1080 && player.state.width == 2048) {
      quality = '2k';
    } else if (player.state.height == 2048 && player.state.width == 1080) {
      quality = '2k';
    } else if (player.state.height == 2560 && player.state.width == 1440) {
      quality = '1440P/QHD';
    } else if (player.state.height == 1440 && player.state.width == 2560) {
      quality = '1440P/QHD';
    } else if (player.state.height == 3840 && player.state.width == 2160) {
      quality = '4k/UHD';
    } else if (player.state.height == 2160 && player.state.width == 3840) {
      quality = '4k/UHD';
    } else if (player.state.height == 2160 && player.state.width == 4096) {
      quality = '4k/DCI';
    } else if (player.state.height == 4096 && player.state.width == 2160) {
      quality = '4k/DCI';
    } else if (player.state.height == 2880 && player.state.width == 5120) {
      quality = '5k';
    } else if (player.state.height == 5120 && player.state.width == 2880) {
      quality = '5k';
    } else if (player.state.height == 4320 && player.state.width == 7680) {
      quality = '8k/UHD';
    } else if (player.state.height == 7680 && player.state.width == 4320) {
      quality = '8k/UHD';
    } else if (player.state.height == 8640 && player.state.width == 15360) {
      quality = '16k';
    } else if (player.state.height == 15360 && player.state.width == 8640) {
      quality = '16k';
    } else if (player.state.height == 480 && player.state.width == 640) {
      quality = '480P';
    } else if (player.state.height == 640 && player.state.width == 480) {
      quality = '480P';
    } else if (player.state.height == 480 && player.state.width == 854) {
      quality = '480P/SD';
    } else if (player.state.height == 854 && player.state.width == 480) {
      quality = '480P/SD';
    } else if (player.state.height == 480 && player.state.width == 480) {
      quality = '480P/SD';
    } else if (player.state.height == 144 && player.state.width == 256) {
      quality = '144P/LOW SD';
    } else if (player.state.height == 256 && player.state.width == 144) {
      quality = '144P/LOW SD';
    } else if (player.state.height == 240 && player.state.width == 426) {
      quality = '240P/SD';
    } else if (player.state.height == 426 && player.state.width == 240) {
      quality = '240P/SD';
    } else if (player.state.height == 360 && player.state.width == 640) {
      quality = '360P/SD';
    } else if (player.state.height == 640 && player.state.width == 360) {
      quality = '360P/SD';
    } else if (player.state.height == 424 && player.state.width == 240) {
      quality = '240P';
    } else if (player.state.height == 240 && player.state.width == 424) {
      quality = '360P/SD';
    } else {
      quality = 'Unknown';
    }

    setState(() {

    });

  }

  String extension = '';

  void getFormatFromPath(String path)
  {
    extension = p.extension(path).replaceFirst('.', '').toLowerCase();
  }

  String fileSize = "";
  Future<void> getInfo() async
  {
    final file = File(widget.filePath!);

    if (await file.exists()) {
      int sizeInBytes = await file.length();
      String readableSize = formatBytes(sizeInBytes);

      setState(() {
        fileSize = readableSize;
        print('Filesize = ${fileSize}');
      });
    } else {
      setState(() {
        fileSize = "File not found!";
      });
    }
  }

  String formatBytes(int bytes, [int decimals = 2])
  {
    if (bytes <= 0) return "0 B";
    const suffixes = ["B", "KB", "MB", "GB", "TB"];
    int i = (bytes != 0) ? (bytes.bitLength - 1) ~/ 10 : 0;
    double size = bytes / (1 << (10 * i));
    return "${size.toStringAsFixed(decimals)} ${suffixes[i]}";
  }

  bool only = false;

  @override
  Widget build(BuildContext context)
  {

    if(Preferences.preferences?.getDouble('v') == null && widget.filePath != null)
    {
      Preferences.preferences?.setDouble('v', _volume);
      print('Preferencess Volume = ${Preferences.preferences?.getDouble('v')}');
      player.setVolume(50);
      print('Else if Condition Working?\n\n');
      print('Else if Condition Chali!');
    }


    return FocusScope(child: Scaffold(backgroundColor: Colors.black87,
      body: SafeArea(child: LayoutBuilder(builder: (context, constraints)
      {

        return widget.filePath != null ? MouseRegion(cursor: _showCursor ? SystemMouseCursors.basic : SystemMouseCursors.none,onHover: (event)
        {
          setState(() {
            _showControls = true;
            _showCursor = true;
          });
          _ControlsAfterDelay();
          _startCursorTimer();
        },child: Stack(
          children: [
            Listener(onPointerSignal: (event)
            {
              if (event is PointerScrollEvent)
              {
                setState(() {
                  if (event.scrollDelta.dy < 0)
                  {
                    // Scroll up -> Volume up
                    //_volume = _volume.clamp(0, 95) + 5;
                    _volume = (_volume + 5).clamp(0, 100).toDouble();

                    isSeek = false;
                    print('Seek Volume Type = ${isSeek}');
                    volumeType = 'audio';
                    _showvolume = true;
                    delay();
                    Preferences.preferences?.setDouble('v', _volume);
                  }
                  else if (event.scrollDelta.dy > 0)
                  {
                    // Scroll down -> Volume down
                    if((_volume).round() >= 5)
                    {
                      // _volume = _volume.clamp(0, 95) - 5;
                      _volume = (_volume - 5).clamp(0, 100).toDouble();
                    }
                    isSeek = false;
                    print('Seek Volume Type = ${isSeek}');
                    volumeType = 'audio';
                    _showvolume = true;
                    delay();
                    Preferences.preferences?.setDouble('v', _volume);
                  }
                  if(Preferences.preferences?.getBool('mute') == false || Preferences.preferences?.getBool('mute') == null)
                  {
                    player.setVolume(_volume);
                  }
                  print("Volume: $_volume");
                });
              }

            },child: GestureDetector(
              onDoubleTap: ()
              {
                setState(() {
                  _toggleFullscreen();
                });
              },
              onTap: ()
              {
                setState(() {
                  if(_showControls == true)
                  {
                    _showControls = false;
                  }
                  else
                  {
                    _showControls = true;
                  }
                  print('hello!');
                });
              },onScaleUpdate: (details)
            {
              // केवल 2 उंगलियाँ
              if (details.pointerCount != 2) return;

              double dx = details.focalPointDelta.dx.abs();
              double dy = details.focalPointDelta.dy.abs();

              // बहुत छोटा vertical movement ignore करें
              if (dy < 1.0) return;

              // Horizontal movement ज्यादा हो तो ignore करें
              if (dx > 2.0 || dx / dy > 0.05) return;

              print('दो उंगलियों से बिल्कुल vertical swipe!');

              setState(()
              {

                if (details.focalPointDelta.dy < 0)
                {
                  if((_volume).round() <= 100)
                  {
                    // Swipe up
                    // _volume = _volume.clamp(0, 95) + 5;
                    _volume = (_volume + 5).clamp(0, 100).toDouble();

                    player.setVolume(_volume);
                  }
                  Preferences.preferences?.setDouble('v', _volume);
                  isSeek = false;
                  volumeType = 'audio';
                  _showvolume = true;
                }
                else
                {
                  if((_volume).round() >= 5)
                  {
                    // _volume = _volume.clamp(0, 95) - 5;
                    _volume = (_volume - 5).clamp(0, 100).toDouble();

                    player.setVolume(_volume);
                  }

                  Preferences.preferences?.setDouble('v', _volume);
                  isSeek = false;
                  volumeType = 'audio';
                  _showvolume = true;
                }

                delay();
              });

            },
              child: Stack(children: [RotatedBox(quarterTurns: quarterTurns,child: SizedBox.expand(
                child: Video(
                  controller: videoController,
                  fit: BoxFit.contain,
                ),
              ),),Center(child: _rotate == true ? Container(decoration: BoxDecoration(color: Colors.black87,borderRadius: BorderRadius.all(Radius.circular(5))),alignment: Alignment.center,child: Text('${Rotate}',style: TextStyle(fontSize: 18,color: Colors.white),overflow: TextOverflow.ellipsis,),width: 160,height: 40,) : Text(''),)],),),),
            _showControls == true ? Positioned(bottom: 0,
                left: 0,
                right: 0,child: Container(padding: EdgeInsets.symmetric(vertical: 10, horizontal: 8),height: 100,child: Center(child: Column(mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                  SliderTheme(data: SliderTheme.of(context).copyWith(
                      trackHeight: 4,
                      thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 6.0,elevation: 0),
                      overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 16.0),
                    ), child: Slider(
                    activeColor: initilize == true ? Colors.lightBlueAccent : Colors.white38,
                    inactiveColor: initilize == true ? Colors.white38 : Colors.white24,
                    min: 0,
                    max: _duration.inMilliseconds.toDouble(),
                    value: _sliderValue.clamp(
                      0,
                      _duration.inMilliseconds.toDouble(),
                    ),
                    onChangeStart: (value) async
                    {
                      if (playing == true)
                      {
                        await player.pause();
                        isplay = false;
                      }
                      setState(() {

                      });
                    },
                    onChanged: (value)
                    {
                      setState(() {
                        _sliderValue = value;
                        _position = Duration(milliseconds: value.toInt());

                        if (isVideoComplete)
                        {
                          isVideoComplete = false; // reset complete state
                          player.pause();     // 👈 slider move par wapas play
                          isplay = false;
                          playing = false;
                        }
                      });

                    },
                    onChangeEnd: (value) async
                    {
                      setState(() {
                        _sliderValue = value;
                        player
                            .seek(Duration(milliseconds: value.toInt()));
                      });

                      if (playing == true)
                      {
                        player.play();
                        isplay = true;
                      }

                    },
                  ),),
                    Stack(children: [Row(children: [
                      IconButton(
                        onPressed: () {

                          if(isVideoComplete == false)
                          {
                            setState(() {
                              if (isplay) {
                                isplay = false;
                                playing = false;
                                player.pause();
                              } else {
                                playing = true;
                                isplay = true;
                                player.play();
                              }
                            });
                          }
                          else
                          {
                            player.open(Media(
                              widget.filePath!,
                            ));

                            player.streams.position.listen((pos)
                            {
                              if (mounted) {
                                setState(() {
                                  _position = pos;
                                  print('Else Position = ${_position}');
                                  _sliderValue = pos.inMilliseconds.toDouble();
                                });
                              }
                            });

                            // Listen for duration updates
                            player.streams.duration.listen((dur)
                            {
                              setState(() {
                                _duration = dur;
                              });
                            });

                            isplay = true;
                            playing = true;
                            player.play();
                            setState(() {
                              print('Else Condition Working hai?\n\n');
                              isVideoComplete = false;
                            });
                          }
                          _ControlsAfterDelay();
                          _startCursorTimer();

                        },
                        icon: Icon(
                          isplay == true ? Icons.pause : Icons.play_arrow,
                          size: 30,color: Colors.white,
                        ),
                      ),
                      Flexible(child: Text(
                        '${_formatDuration(_position)} / ${_formatDuration(_duration)}',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white,fontSize: 13),
                      ),),
                      Flexible(child: IconButton(
                        onPressed: () async
                        {

                          if(_volume != 0.0)
                          {
                            if(Preferences.preferences?.getBool('mute') == false || Preferences.preferences?.getBool('mute') == null)
                            {
                              mute = true;
                              player.setVolume(0.0);
                              Preferences.preferences?.setBool('mute', true);
                              print('mute = ${mute}');
                            }
                            else
                            {
                              mute = false;
                              player.setVolume(Preferences.preferences!.getDouble('v')!.toDouble());
                              Preferences.preferences?.setBool('mute', false);
                              print('mute = ${mute}');
                            }
                          }

                          setState(() {
                            //   if(mute == true)
                            //     {
                            //         mute = false;
                            //         player.setVolume(_volume*100);
                            //     }
                            //   else
                            //   {
                            //       mute = true;
                            //       player.setVolume(0);
                            //   }
                            // _showControls = true;
                            //   _showCursor = true;
                          });
                          _ControlsAfterDelay();
                          _startCursorTimer();
                        },
                        icon: Icon(_volume == 0.0 || Preferences.preferences?.getBool('mute') == true || Preferences.preferences?.getDouble('v') == 0.0 ? Icons.volume_off : Icons.volume_up,size: 30,color: Colors.white,),
                      ),),
                      Flexible(child: Container(width: 25,alignment: Alignment.center,child: Text('${(_volume).clamp(0, 100).round()}',style: TextStyle(fontSize: 14),),),),
                      Container(width: 100,alignment: Alignment.center,child: SliderTheme(
                                            data: SliderTheme.of(context).copyWith(
                                              trackHeight: 0.5,
                                              thumbShape:
                                              const RoundSliderThumbShape(enabledThumbRadius: 6.0),
                                              overlayShape:
                                              const RoundSliderOverlayShape(overlayRadius: 16.0),
                                            ),
                                            child: Listener(onPointerSignal: (event)
                                            {
                                              _showControls = true;
                                              _showCursor = true;
                                              if (event is PointerScrollEvent)
                                              {
                                                setState(() {
                                                  // Scroll up -> volume बढ़ेगा
                                                  if (event.scrollDelta.dy < 0)
                                                  {
                                                    // _volume = _volume.clamp(0, 95) + 5;
                                                    _volume = (_volume + 5).clamp(0, 100).toDouble();
                                                  }
                                                  // Scroll down -> volume घटेगा
                                                  else if (event.scrollDelta.dy > 0)
                                                  {
                                                    if((_volume).round() >= 5)
                                                    {
                                                      // _volume = _volume.clamp(0, 95) - 5;
                                                      _volume = (_volume - 5).clamp(0, 100).toDouble();
                                                    }
                                                  }

                                                  if(Preferences.preferences?.getBool('mute') == false || Preferences.preferences?.getBool('mute') == null)
                                                  {
                                                    player.setVolume(_volume);
                                                  }
                                                  Preferences.preferences?.setDouble('v', _volume);

                                                  isSeek = false;
                                                  volumeType = 'audio';
                                                  _showvolume = true;

                                                  print("Volume = ${( _volume * 100 ).round()}%");
                                                  delay();
                                                });
                                              }
                                              _ControlsAfterDelay();
                                              _startCursorTimer();

                                            },child: Slider(
                                              activeColor: Colors.white,
                                              inactiveColor: Colors.white60,
                                              min: 0,
                                              max: 100,
                                              value: _volume.clamp(0, 100).toDouble(),
                                              onChanged: (value)
                                              {

                                                setState(() {
                                                  _showControls = true;
                                                  _showCursor = true;
                                                  _volume = value;

                                                  if(Preferences.preferences?.getBool('mute') == false || Preferences.preferences?.getBool('mute') == null)
                                                  {
                                                    player.setVolume(value);
                                                  }
                                                  if(_volume <= 100)
                                                  {
                                                    Preferences.preferences?.setDouble('v', _volume);
                                                  }

                                                  _ControlsAfterDelay();
                                                  _startCursorTimer();
                                                });

                                              },
                                              onChangeEnd: (value)
                                              {
                                                _ControlsAfterDelay();
                                                _startCursorTimer();
                                              },
                                            ),),
                                          ),),
                      Flexible(child: SizedBox(width: 10,),),
                      Flexible(child: IconButton(onPressed: initilize == true ? () async
                      {

                        print('length = ${subtitleTrack.length}');
                        _isDialogOpen = true; // mark dialog as open

                        await showDialog(barrierColor: Colors.transparent,
                          context: context,
                          builder: (context) {
                            return Align(
                              alignment: Alignment.bottomCenter, // bottom center me align
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 30), // thoda upar uthane ke liye
                                child: StatefulBuilder(builder: (context, setModemState) {

                                  return LayoutBuilder(builder: (context, constraints) {

                                    return SafeArea(child: Container(height: MediaQuery.of(context).size.height*0.4,decoration: BoxDecoration(border: Border(left: BorderSide(color: Colors.white24,width: 1),right: BorderSide(color: Colors.white24,width: 1),top: BorderSide(color: Colors.white24,width: 1),bottom: BorderSide(color: Colors.white24,width: 1),)),width: MediaQuery.of(context).size.width*0.4,
                                      child: Material(
                                        child: CustomScrollView(slivers: [
                                          SliverToBoxAdapter(
                                            child: Padding(
                                              padding: const EdgeInsets.all(16.0),
                                              child: Column(children: [
                                                SizedBox(height: 5),
                                                Text('Audio Track & Subtitle', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                                                SizedBox(height: 10),
                                                DefaultTabController(length: 2, child: Column(children: [
                                                  TabBar(
                                                    indicatorColor: Colors.orange,
                                                    labelColor: Colors.orange,
                                                    unselectedLabelColor: Colors.white,
                                                    tabs: [
                                                      Tab(text: 'Audio'),
                                                      Tab(text: 'Subtitle'),
                                                    ],onTap: (value) {
                                                    setModemState(() {
                                                      selected = value;
                                                      print('Selected = ${selected}');
                                                      setState(() {
                                                        print('SubtitleTrack list length = ${subtitleTrack.length}');
                                                      });
                                                    });
                                                  },
                                                  ),
                                                ],),),
                                              ],),
                                            ),
                                          ),
                                          selected == 0 ? SliverList(delegate: SliverChildBuilderDelegate(
                                                (context, index) {

                                              return ListTile(title: Text('Disable Audio:'),trailing: Preferences.preferences?.getBool('mute') == true || _volume == 0.0 ? Icon(Icons.check) : null,onTap: () {
                                                setState(() {
                                                  player.setVolume(0.0);
                                                  mute = true;
                                                  Preferences.preferences?.setBool('mute', true);
                                                });
                                                Navigator.of(context).pop();
                                              },);
                                            },
                                            childCount: 1, // jitne chaho utne items
                                          ),) : SliverList(delegate: SliverChildBuilderDelegate(
                                                (context, index) {

                                              return ListTile(title: Text('Disable Subtitle:'),onTap: () {
                                                setState(() {
                                                  player.setSubtitleTrack(SubtitleTrack.no());
                                                  currentSubtitle = SubtitleTrack.no();
                                                  print('null subtitlese =m ${SubtitleTrack.no()}');
                                                });
                                                Navigator.of(context).pop();
                                              },trailing: currentSubtitle == SubtitleTrack.no() ? Icon(Icons.check) : null,);
                                            },
                                            childCount: 1, // jitne chaho utne items
                                          ),),
                                          selected == 0 ? SliverList(
                                            delegate: SliverChildBuilderDelegate(
                                                  (context, index) {

                                                return audioTrack.isEmpty ? Center(child: Text('No AudioTrack Found!'),) :  ListTile(title: Text('Track ${index+1} - [${audioTrack[index].language == null ? 'Unknow' : audioTrack[index].language}]'),onTap: ()
                                                {

                                                  player.setAudioTrack(
                                                    audioTrack[index],
                                                  );
                                                  print('AudioTrack list = ${audioTrack[index]}');
                                                  setModemState((){});
                                                  setState(() {
                                                    currentAudioTrack = audioTrack[index];
                                                  });
                                                  Navigator.pop(context);


                                                },trailing: currentAudioTrack == audioTrack[index] ? Icon(Icons.check, color: Colors.greenAccent) : null,);
                                              },
                                              childCount: audioTrack.isEmpty ? 1 : audioTrack.length, // jitne chaho utne items
                                            ),
                                          ) : SliverList(
                                            delegate: SliverChildBuilderDelegate(
                                                  (context, index) {

                                                return subtitleTrack.isEmpty ? Center(child: Text('No AudioTrack Found!'),) :  ListTile(title: Text('${subtitleTrack[index].language}'),onTap: () {
                                                  setState(() {
                                                    setModemState(() {
                                                      player.setSubtitleTrack(subtitleTrack[index]);
                                                      print('Selected Subtitles = ${subtitleTrack[index]}');
                                                      currentSubtitle = subtitleTrack[index];

                                                    });
                                                  });
                                                  Navigator.of(context).pop();
                                                },trailing: currentSubtitle == subtitleTrack[index] ? Icon(Icons.check,color: Colors.greenAccent,) : null,);
                                              },
                                              childCount: subtitleTrack.isEmpty ? 1 : subtitleTrack.length, // jitne chaho utne items
                                            ),
                                          ),

                                        ]),),),);

                                  },);

                                },),
                              ),
                            );
                          },
                        ).then((value) {
                          setState(() {
                            selected = 0;
                          });
                        },);

                        _isDialogOpen = false;

                      } : null, icon: Icon(Icons.subtitles,color: isVideoComplete== true ? Colors.white38 : Colors.white,),),),
                    ],),Row(mainAxisAlignment: MainAxisAlignment.end,children: [PopupMenuButton(tooltip: '',iconSize: 27,itemBuilder: (contextt) {

                      return [PopupMenuItem(child: Row(children: [Icon(Icons.upload),SizedBox(width: 12,),Text('Import Video'),],),onTap: () {
                        setState(() {
                          _pickVideo();
                        });
                      },),PopupMenuItem(child: Row(children: [Icon(Icons.speed),SizedBox(width: 12,),Text('Speed'),],),onTap: () {

                        showDialog(barrierColor: Colors.transparent,context: contextt, builder: (context)
                        {
                          return StatefulBuilder(builder: (context, setModamState) {

                            return Align(alignment: Alignment.bottomRight,child: Padding(padding: EdgeInsets.only(bottom: 8,right: 115),child: Container(height: 50,width: MediaQuery.of(context).size.width*0.2,child: Center(child: Material(child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 0.8,
                                thumbShape:
                                const RoundSliderThumbShape(enabledThumbRadius: 6.0),
                                overlayShape:
                                const RoundSliderOverlayShape(overlayRadius: 16.0),
                              ), child: Slider(
                              activeColor: Colors.lightBlueAccent.shade100,
                              inactiveColor: Colors.white60,
                              value: _speed,
                              min: 0.25,
                              max: 3.0,
                              divisions: 11,
                              label: '${_speed.toStringAsFixed(1)}',
                              onChanged: (value) {
                                setModamState(() {
                                  _speed = value;
                                });
                                player.setRate(_speed);
                              },
                            ),),color: Colors.white10,borderRadius: BorderRadius.all(Radius.circular(6)),),),),),);

                          },);
                        },);

                        setState(() {

                        });
                      },),PopupMenuItem(child: Row(children: [Icon(CupertinoIcons.info),SizedBox(width: 12,),Text('Information'),],),onTap: () {




                        Future.delayed(Duration.zero,() {

                          return showDialog(barrierColor: Colors.transparent,context: context, builder: (context) {

                            return Align(alignment: Alignment.center,
                              child: Container(height: MediaQuery.of(context).size.height*0.5,width: MediaQuery.of(context).size.width*0.5,decoration: BoxDecoration(color: Colors.black87,borderRadius: BorderRadius.all(Radius.circular(10)),border: Border.all(width: 0.7,color: Colors.white38)),
                                alignment: Alignment.center,
                                child: Container(height: MediaQuery.of(context).size.height*0.48,width: MediaQuery.of(context).size.width*0.47,
                                  child: SingleChildScrollView(child: Column(
                                    children: [
                                      Center(child: Text('Information',style: TextStyle(fontSize: 20),),),
                                      SizedBox(height: 5,),
                                      Align(alignment: Alignment.centerLeft,child: Text('Name:  ${widget.filePath!.split(RegExp(r'[\\/]+')).last.split('.').first}'),),
                                      SizedBox(height: 10,),
                                      Align(alignment: Alignment.centerLeft,child: Text('Path location:  ${widget.filePath}'),),
                                      SizedBox(height: 25,),
                                      Align(alignment: Alignment.centerLeft,child: Row(children: [Icon(CupertinoIcons.time,size: 20,),SizedBox(width: 10,),Text('Length:  ${_formatDuration(_duration)}'),],),),
                                      SizedBox(height: 5,),
                                      Align(alignment: Alignment.centerLeft,child: Row(children: [Icon(Icons.file_present_outlined,size: 20,),SizedBox(width: 10,),Text('Size:  ${fileSize}'),],),),
                                      SizedBox(height: 20,),
                                      Align(alignment: Alignment.centerLeft,child: Text('Resolutions: ${player.state.width}/${player.state.height} - ${quality}'),),
                                      SizedBox(height: 10,),
                                      Align(alignment: Alignment.centerLeft,child: Text('Format type: ${extension}'),),
                                      SizedBox(height: 10,),
                                      Align(alignment: Alignment.centerLeft,child: Text('Audio Codec: ${audiocodec}'),),
                                      SizedBox(height: 10,),
                                      Align(alignment: Alignment.centerLeft,child: Text('Video Codec: ${videocodec} - ${long_codec}'),),
                                      SizedBox(height: 10,),
                                      Align(alignment: Alignment.centerLeft,child: Text('Framerate: ${framerates} FPS'),),
                                      SizedBox(height: 10,),
                                      Align(alignment: Alignment.centerLeft,child: Text('Biterate: ${bitrate}'),),
                                      SizedBox(height: 10,),
                                      Align(alignment: Alignment.centerLeft,child: Text('Samplerate: ${sample_rate} Hz'),),
                                      SizedBox(height: 10,),
                                      Align(alignment: Alignment.centerLeft,child: Text('Channels: ${channels}'),),
                                    ],),),),),);
                          },);

                        },);

                        setState(()
                        {
                          if(fileSize == '' || extension == '' || quality == '')
                          {
                            getFormatFromPath(widget.filePath!);

                            getInfo();
                          }

                          if(quality == 'Unknown')
                          {
                            initResolution();
                          }

                          print('quality = ${quality}');
                        });

                      },),PopupMenuItem(child: Row(children: [Icon(CupertinoIcons.rotate_right),SizedBox(width: 12,),Text('Rotate'),],),onTap: () {

                        setState(() {
                          rotateVideo();

                          print('quarterTurns = ${quarterTurns}');
                        });

                      },),];

                    },),IconButton(onPressed: () {
                      setState(() {
                        _toggleFullscreen();
                      });
                    }, icon: Icon( isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen,size: 30,color: Colors.white,)),SizedBox(width: 10,),],),],)
                  ],),))) : SizedBox(),
            Align(alignment: Alignment.topRight,child: Padding(padding: EdgeInsets.only(right: MediaQuery.of(context).size.width*0.1,top: MediaQuery.of(context).size.height*0.1),child: _showvolume == true ? Container(height: 50,child: isSeek == true ? Text('${_formatDuration(_position)}/${_formatDuration(_duration)}',style: TextStyle(color: Colors.white,fontSize: 25),) : Text('Volume: ${(_volume).round()}',style: TextStyle(color: Colors.white,fontSize: 25),),) : SizedBox(),),),
          ],),) : Center(child: Column(mainAxisAlignment: MainAxisAlignment.center,children: [FloatingActionButton(onPressed: () => _pickVideo(),child: Icon(CupertinoIcons.plus_app,color: Colors.white,),backgroundColor: Colors.white10,),SizedBox(height: 10,),Text('Import Your Favorites Video.'),],),);

      },),),),canRequestFocus: false,);
  }

  @override
  void dispose()
  {
    player.dispose();
    allowSleep();
    WidgetsBinding.instance.removeObserver(this);
    print('\nApp has bin Closed!\n');
    super.dispose();
  }

}