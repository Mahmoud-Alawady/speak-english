import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:video_over_app/core/di.dart';
import 'package:video_over_app/features/player_page/cubit/position_cubit.dart';
import 'package:video_over_app/features/player_page/cubit/transcript_cubit.dart';
import 'package:video_over_app/features/player_page/model/transcript.dart';
import 'package:video_over_app/features/player_page/cubit/loop_cubit.dart';
import 'package:video_over_app/features/player_page/presentation/widgets/transcript_widget.dart';
import 'package:video_over_app/features/videos/models/video.dart';
import 'dart:async';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

class PlayerPage extends StatelessWidget {
  final Video video;
  const PlayerPage({super.key, required this.video});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (context) => getIt<TranscriptCubit>()
            ..loadTranscript(
              video.transcriptKey ?? '',
              video.startSeconds,
              video.endSeconds,
            ),
        ),
        BlocProvider(create: (context) => PositionCubit()),
        BlocProvider(create: (context) => LoopCubit()),
      ],
      child: _PlayerPageView(video: video),
    );
  }
}

class _PlayerPageView extends StatefulWidget {
  final Video video;
  const _PlayerPageView({required this.video});

  @override
  State<_PlayerPageView> createState() => _PlayerPageViewState();
}

class _PlayerPageViewState extends State<_PlayerPageView> {
  YoutubePlayerController? _controller;
  StreamSubscription? _videoStateSubscription;
  StreamSubscription? _playerStateSubscription;

  @override
  void dispose() {
    _videoStateSubscription?.cancel();
    _playerStateSubscription?.cancel();
    _controller?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<TranscriptCubit, TranscriptState>(
      builder: (context, state) {
        if (state is TranscriptLoading) {
          Widget buildCont(double h) => Container(
            width: double.infinity,
            height: h,
            decoration: BoxDecoration(
              color: Theme.of(context).dividerColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16),
            ),
          );
          return Scaffold(
            body: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Column(
                children: [
                  const SizedBox(height: 40),
                  buildCont(300),
                  const SizedBox(height: 24),
                  buildCont(80),
                  const SizedBox(height: 24),
                  buildCont(80),
                  const SizedBox(height: 24),
                  buildCont(80),
                ],
              ),
            ),
          );
        }

        if (state is TranscriptLoaded) {
          final isReel = (widget.video.aspectRatio ?? 16 / 9) < 1.0;
          return Scaffold(
            body: SafeArea(
              child: Column(
                children: [
                  Expanded(flex: isReel ? 6 : 2, child: _buildVideo(context)),
                  Expanded(
                    flex: 4,
                    child: TranscriptWidget(
                      transcript: state.transcript,
                      onSentenceTap: (Sentence sentence) {
                        final loopCubit = context.read<LoopCubit>();
                        if (loopCubit.state != null &&
                            loopCubit.state != sentence) {
                          loopCubit.clearLoop();
                        }
                        seekToMs(sentence.start);
                      },
                      onSentenceLongPress: (Sentence sentence) {
                        context.read<LoopCubit>().toggleLoop(sentence);
                        seekToMs(sentence.start);
                      },
                      onVoiceNotePlay: () {
                        _controller?.pauseVideo();
                      },
                      onTranslation: () {
                        _controller?.pauseVideo();
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        if (state is TranscriptError) {
          return Scaffold(
            body: Center(
              child: Text(
                'Error: ${state.message}',
                style: const TextStyle(color: Colors.white),
              ),
            ),
          );
        }

        return const Scaffold();
      },
    );
  }

  Widget _buildVideo(BuildContext context) {
    if (Platform.isLinux) return const SizedBox();

    final videoId = YoutubePlayerController.convertUrlToId(widget.video.url);
    if (videoId == null) return const SizedBox();

    if (_controller == null) {
      _controller = YoutubePlayerController.fromVideoId(
        videoId: videoId,
        autoPlay: true,
        startSeconds: widget.video.startSeconds,
        endSeconds: widget.video.endSeconds,
        params: const YoutubePlayerParams(
          origin: 'https://www.youtube-nocookie.com',
          mute: false,
          showControls: false,
          showFullscreenButton: false,
          showVideoAnnotations: false,
          enableCaption: false,
          playsInline: true,
          strictRelatedVideos: true,
          loop: true,

          color: 'white',
        ),
      );

      _videoStateSubscription = _controller!.videoStateStream.listen((state) {
        if (!context.mounted) return;
        final positionMs = state.position.inMilliseconds;
        context.read<PositionCubit>().emitNewPosition(state.position);

        final loopSentence = context.read<LoopCubit>().state;
        if (loopSentence != null && positionMs >= loopSentence.end) {
          seekToMs(loopSentence.start);
        }
      });

      _playerStateSubscription = _controller!.listen((value) {
        final loopSentence = context.read<LoopCubit>().state;
        if (loopSentence != null && value.playerState == PlayerState.ended) {
          seekToMs(loopSentence.start);
        }
      });
    }

    return SizedBox(
      width: double.infinity,
      child: YoutubePlayer(
        controller: _controller!,
        enableFullScreenOnVerticalDrag: false,
      ),
    );
  }

  void seekToMs(int ms) {
    if (_controller == null) return;
    final wasPlaying = _controller!.value.playerState == PlayerState.playing;
    _controller!.seekTo(seconds: ms / 1000.0, allowSeekAhead: true);
    if (!wasPlaying) {
      _controller!.pauseVideo();
    }
    context.read<PositionCubit>().emitNewPosition(Duration(milliseconds: ms));
  }
}
