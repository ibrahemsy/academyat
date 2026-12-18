import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

class VideoPlayerPage extends StatefulWidget {
  const VideoPlayerPage({
    required this.title,
    required this.streamUrl,
    this.accessToken,
    super.key,
  });

  final String title;
  final String streamUrl;
  final String? accessToken;

  @override
  State<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<VideoPlayerPage> {
  late final VideoPlayerController _controller;
  late final Future<void> _initialized;
  String? _error;

  @override
  void initState() {
    super.initState();
    final headers = <String, String>{};
    if (widget.accessToken != null && widget.accessToken!.isNotEmpty) {
      headers['Authorization'] = 'Bearer ${widget.accessToken}';
    }
    _controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.streamUrl),
      httpHeaders: headers,
    );
    _initialized = _controller.initialize().then((_) {
      // The user may leave the player while the platform is still preparing
      // the media. Never issue play() against a disposed controller.
      if (!mounted) return;
      setState(() {});
      return _controller.play();
    }).catchError((Object e) {
      if (mounted) setState(() => _error = e.toString());
    });
  }

  Future<void> _togglePlayback() async {
    if (!mounted || !_controller.value.isInitialized) return;
    try {
      if (_controller.value.isPlaying) {
        await _controller.pause();
      } else {
        await _controller.play();
      }
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          title: Text(widget.title),
          backgroundColor: Colors.black87,
        ),
        body: FutureBuilder<void>(
          future: _initialized,
          builder: (context, snapshot) {
            if (_error != null) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'تعذر تشغيل الفيديو\n$_error',
                    style: const TextStyle(color: Colors.white),
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator(color: Colors.white));
            }
            return Stack(
              alignment: Alignment.center,
              children: [
                AspectRatio(
                  aspectRatio: _controller.value.aspectRatio == 0
                      ? 16 / 9
                      : _controller.value.aspectRatio,
                  child: VideoPlayer(_controller),
                ),
                Positioned(
                  bottom: 48,
                  left: 16,
                  right: 16,
                  child: VideoProgressIndicator(
                    _controller,
                    allowScrubbing: true,
                    colors: const VideoProgressColors(
                      playedColor: Color(0xFF2457A7),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 8,
                  right: 16,
                  child: Text(
                    'أكاديميات | Academiyat',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                      fontSize: 12,
                    ),
                  ),
                ),
                IconButton(
                  iconSize: 64,
                  color: Colors.white70,
                  icon: Icon(
                    _controller.value.isPlaying ? Icons.pause_circle : Icons.play_circle,
                  ),
                  tooltip: _controller.value.isPlaying ? 'إيقاف مؤقت' : 'متابعة التشغيل',
                  onPressed: _togglePlayback,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

Future<void> openLessonVideo(
  BuildContext context, {
  required String title,
  required String streamUrl,
  String? accessToken,
}) async {
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => VideoPlayerPage(
        title: title,
        streamUrl: streamUrl,
        accessToken: accessToken,
      ),
    ),
  );
}
