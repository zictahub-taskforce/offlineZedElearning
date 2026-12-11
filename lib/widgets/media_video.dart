import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '/data/local_media.dart';
import '/theme.dart';

/// A lesson video. Nothing is loaded until the learner presses play, because a
/// lesson can have many. Plays the downloaded copy, or streams if there is none.
class MediaVideo extends StatefulWidget {
  const MediaVideo(this.url, {super.key, this.title = ''});

  final String url;
  final String title;

  @override
  State<MediaVideo> createState() => _MediaVideoState();
}

class _MediaVideoState extends State<MediaVideo> {
  VideoPlayerController? _video;
  ChewieController? _controls;
  bool _loading = false;
  bool _failed = false;

  late final _file = LocalMedia.find(widget.url);

  Future<void> _play() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    final file = _file;
    final video = file != null
        ? VideoPlayerController.file(file)
        : VideoPlayerController.networkUrl(Uri.parse(widget.url));
    try {
      await video.initialize();
      if (!mounted) {
        await video.dispose();
        return;
      }
      setState(() {
        _video = video;
        _controls = ChewieController(
          videoPlayerController: video,
          autoPlay: true,
          aspectRatio: video.value.aspectRatio,
        );
        _loading = false;
      });
    } on Object catch (e) {
      debugPrint('Video ${widget.url}: $e');
      await video.dispose();
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  @override
  void dispose() {
    _controls?.dispose();
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controls = _controls;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: ColoredBox(
            color: controls == null ? Brand.navy : Colors.black,
            child: controls != null
                ? Chewie(controller: controls)
                : _loading
                ? const Center(
                    child: CircularProgressIndicator(color: Brand.green),
                  )
                : _poster(),
          ),
        ),
      ),
    );
  }

  Widget _poster() => Material(
    type: MaterialType.transparency,
    child: InkWell(
      onTap: _play,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              _failed ? Icons.wifi_off : Icons.play_circle_fill,
              size: 64,
              color: Brand.green,
              semanticLabel: 'Play video',
            ),
            const SizedBox(height: 10),
            Flexible(
              child: Text(
                _failed
                    ? 'This video is not on this computer and could not be '
                          'reached online. Connect to the internet and try again.'
                    : _file == null
                    ? 'Play video (needs internet)'
                    : 'Play video',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 15),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
