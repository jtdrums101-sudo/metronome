import 'metro_engine.dart';
import 'models.dart';

/// In-memory engine for widget/controller tests. Records every call.
class FakeEngine implements MetroEngine {
  final Map<SoundRole, RoleSettings> roles = {};
  List<Section> song = const [];
  bool loop = false;
  bool running = false;
  int startCount = 0;
  final List<SoundRole> previews = [];
  Position pos = const Position();
  bool disposed = false;

  @override
  List<String> get soundNames =>
      const ['Woodblock', 'Click', 'Beep', 'Cowbell', 'Hi-hat'];

  @override
  void setRole(SoundRole role, RoleSettings settings) => roles[role] = settings;

  @override
  void setSong(List<Section> sections, {bool loop = false}) {
    song = sections;
    this.loop = loop;
  }

  @override
  void start() {
    running = true;
    startCount++;
  }

  @override
  void stop() => running = false;

  @override
  bool get isRunning => running;

  @override
  void preview(SoundRole role) => previews.add(role);

  @override
  Position position() => pos;

  @override
  int exportWav(String path, {int bits = 16}) => 0;

  @override
  int get latencyMs => 0;

  @override
  void dispose() => disposed = true;
}
