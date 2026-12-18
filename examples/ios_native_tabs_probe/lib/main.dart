import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'stream_probe.dart';

const bridge = MethodChannel('probe/tabs');
const labels = ['Home', 'Follow', 'Category', 'Profile'];
const colors = [0xff14555b, 0xff493e79, 0xff984036, 0xff21518a];

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final mode = await bridge.invokeMethod<String>('mode');
  final video = await bridge.invokeMethod<bool>('video') ?? false;
  final fixedVideo = await bridge.invokeMethod<bool>('fixed') ?? false;
  final source = await bridge.invokeMethod<String>('source') ?? '';
  if (video) MediaKit.ensureInitialized();
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Probe(
        native: mode == 'C',
        video: video,
        fixedVideo: fixedVideo,
        source: source,
      ),
    ),
  );
}

class Probe extends StatefulWidget {
  const Probe({
    super.key,
    required this.native,
    this.video = false,
    this.fixedVideo = false,
    this.source = '',
  });
  final bool native;
  final bool video;
  final bool fixedVideo;
  final String source;
  @override
  State<Probe> createState() => _ProbeState();
}

class _ProbeState extends State<Probe> with WidgetsBindingObserver {
  int index = 0, changes = 0, repeats = 0;
  EdgeInsets margin = EdgeInsets.zero;
  final events = <String>[];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    bridge.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'select':
          select(call.arguments as int);
          await WidgetsBinding.instance.endOfFrame;
          return stats;
        case 'insets':
          final a = (call.arguments as List).cast<num>();
          setState(
            () => margin = EdgeInsets.fromLTRB(
              a[0].toDouble(),
              a[1].toDouble(),
              a[2].toDouble(),
              a[3].toDouble(),
            ),
          );
          return null;
        case 'begin':
          events.clear();
          return stats;
        default:
          throw MissingPluginException();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      bridge.invokeMethod<void>('ready');
    });
  }

  Map<String, Object> get stats => {
    'index': index,
    'changes': changes,
    'repeats': repeats,
    'events': events.toList(),
  };
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    events.add(state.name);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    bridge.setMethodCallHandler(null);
    super.dispose();
  }

  void select(int next) {
    if (next < 0 || next >= labels.length) throw RangeError.index(next, labels);
    setState(() {
      if (index == next) {
        repeats++;
      } else {
        changes++;
      }
      index = next;
    });
  }

  Future<void> detail() async {
    if (widget.native) await bridge.invokeMethod<void>('hidden', true);
    if (!mounted) return;
    final route = MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Detail')),
        body: const Center(child: Text('Player placeholder')),
      ),
    );
    await Navigator.push(context, route);
    await route.completed;
    if (mounted && widget.native)
      await bridge.invokeMethod<void>('hidden', false);
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.viewPaddingOf(context);
    return Scaffold(
      backgroundColor: Color(colors[index]),
      body: Padding(
        padding: EdgeInsets.fromLTRB(
          margin.left.clamp(safe.left, double.infinity),
          margin.top.clamp(safe.top, double.infinity),
          margin.right.clamp(safe.right, double.infinity),
          margin.bottom.clamp(safe.bottom, double.infinity),
        ),
        child: Column(
          children: [
            if (widget.video)
              Expanded(
                flex: 2,
                child: StreamProbe(
                  channel: bridge,
                  fixed: widget.fixedVideo,
                  source: widget.source,
                ),
              ),
            const SizedBox(height: 12),
            Text(
              '${widget.native ? "C" : "B"}  /  ${labels[index]}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              'Changes $changes    Repeats $repeats',
              style: const TextStyle(color: Colors.white),
            ),
            const Padding(
              padding: EdgeInsets.all(12),
              child: LinearProgressIndicator(color: Colors.amber),
            ),
            FilledButton(onPressed: detail, child: const Text('Open detail')),
            Expanded(
              child: IndexedStack(
                index: index,
                children: [
                  for (int i = 0; i < 4; i++)
                    TickerMode(
                      enabled: index == i,
                      child: ListView.builder(
                        key: PageStorageKey(labels[i]),
                        itemCount: 61,
                        padding: const EdgeInsets.all(14),
                        itemBuilder: (_, n) => n == 0
                            ? const TextField(
                                decoration: InputDecoration(
                                  filled: true,
                                  hintText: 'Remember this text',
                                ),
                              )
                            : Card(
                                child: ListTile(
                                  title: Text('${labels[i]} · $n'),
                                  leading: const Icon(Icons.live_tv),
                                ),
                              ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: widget.native
          ? null
          : NavigationBar(
              selectedIndex: index,
              onDestinationSelected: select,
              destinations: [
                for (final title in labels)
                  NavigationDestination(
                    icon: const Icon(Icons.circle_outlined),
                    label: title,
                  ),
              ],
            ),
    );
  }
}
