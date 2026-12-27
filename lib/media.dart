import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'github.dart';
import 'screens.dart';

const _images = ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'];
const _playable = ['mp4', 'mov', 'webm', 'mkv', '3gp', 'mp3', 'wav', 'm4a', 'ogg', 'aac'];
String _ext(String p) => p.split('.').last.toLowerCase();
bool isMedia(String p) => _images.contains(_ext(p)) || _playable.contains(_ext(p));

class MediaScreen extends StatefulWidget {
  const MediaScreen(this.gh, this.repo, this.branch, this.path, {super.key});
  final GitHub gh;
  final String repo, branch, path;
  @override
  State<MediaScreen> createState() => _MediaState();
}

class _MediaState extends State<MediaScreen> {
  File? file;
  VideoPlayerController? video;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final f = File(
          '${(await getTemporaryDirectory()).path}/media-${DateTime.now().microsecondsSinceEpoch}.${_ext(widget.path)}');
      await widget.gh.saveRaw(widget.repo, widget.path, widget.branch, f);
      file = f;
      if (!mounted) {
        await f.delete();
        return;
      }
      if (_playable.contains(_ext(widget.path))) {
        final v = video = VideoPlayerController.file(f);
        await v.initialize();
        if (mounted) await v.play();
      }
    } catch (e) {
      error = '$e';
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    video?.dispose();
    file?.delete().ignore();
    super.dispose();
  }

  Widget player(VideoPlayerController v) => Column(mainAxisSize: MainAxisSize.min, children: [
        if (v.value.size.height > 0)
          Flexible(child: AspectRatio(aspectRatio: v.value.aspectRatio, child: VideoPlayer(v)))
        else
          const Icon(Icons.music_note, size: 96),
        VideoProgressIndicator(v, allowScrubbing: true, padding: const EdgeInsets.all(20)),
        ValueListenableBuilder(
          valueListenable: v,
          builder: (_, s, __) => IconButton.filled(
              iconSize: 36,
              onPressed: () async {
                if (s.isPlaying) return v.pause();
                if (s.position >= s.duration) await v.seekTo(Duration.zero);
                await v.play();
              },
              icon: Icon(s.isPlaying ? Icons.pause : Icons.play_arrow)),
        ),
      ]);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.path.split('/').last)),
        body: SafeArea(
          child: Center(
            child: error != null
                ? Text(error!, style: soft)
                : video != null && video!.value.isInitialized
                    ? player(video!)
                    : video == null && file != null
                        ? InteractiveViewer(
                            maxScale: 8,
                            child: Image.file(file!,
                                errorBuilder: (_, __, ___) =>
                                    const Text('Cannot show this image.', style: soft)))
                        : const CircularProgressIndicator(),
          ),
        ),
      );
}
