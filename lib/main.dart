import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'core/audio/audio_engine.dart';
import 'core/audio/heartrace_audio_handler.dart';
import 'core/audio/playback_storage.dart';
import 'core/settings/app_settings.dart';
import 'features/player/player_providers.dart';
import 'features/settings/settings_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final prefs = await SharedPreferences.getInstance();
  final storage = SharedPreferencesPlaybackStorage(prefs);
  final settingsStorage = SharedPreferencesAppSettingsStorage(prefs);

  AudioEngine audioEngine;
  try {
    audioEngine = await HearTraceAudioHandler.init();
  } catch (_) {
    audioEngine = HearTraceAudioHandler();
  }

  runApp(
    ProviderScope(
      overrides: [
        audioEngineProvider.overrideWithValue(audioEngine),
        playbackStorageProvider.overrideWithValue(storage),
        appSettingsStorageProvider.overrideWithValue(settingsStorage),
      ],
      child: const HearTraceApp(),
    ),
  );
}
