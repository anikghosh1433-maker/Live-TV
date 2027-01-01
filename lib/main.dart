import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

void main() => runApp(const TVApp());

class TVApp extends StatelessWidget {
  const TVApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Live TV',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const HomeScreen(),
    );
  }
}

class Channel {
  final String name;
  final String url;
  final String logo;
  final String group;

  Channel({
    required this.name,
    required this.url,
    this.logo = '',
    this.group = 'General',
  });
}

class M3UParser {
  static List<Channel> parse(String content) {
    final lines = content.split('\n');
    final channels = <Channel>[];
    String name = '';
    String logo = '';
    String group = 'General';

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.startsWith('#EXTINF')) {
        final nameMatch = RegExp(r',(.+)$').firstMatch(trimmed);
        name = nameMatch?.group(1)?.trim() ?? 'Unknown';
        final logoMatch = RegExp(r'tvg-logo="([^"]*)"').firstMatch(trimmed);
        logo = logoMatch?.group(1) ?? '';
        final groupMatch = RegExp(r'group-title="([^"]*)"').firstMatch(trimmed);
        group = groupMatch?.group(1) ?? 'General';
      } else if (trimmed.startsWith('http') && name.isNotEmpty) {
        channels.add(Channel(
          name: name,
          url: trimmed,
          logo: logo,
          group: group,
        ));
        name = '';
        logo = '';
        group = 'General';
      }
    }
    return channels;
  }
}

class PlaylistService {
  static const String defaultUrl =
      'https://iptv-org.github.io/iptv/countries/bd.m3u';
  static const String _prefKey = 'playlist_url';

  Future<String> getPlaylistUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefKey) ?? defaultUrl;
  }

  Future<void> setPlaylistUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, url);
  }

  Future<List<Channel>> loadChannels() async {
    final url = await getPlaylistUrl();
    final response = await http.get(Uri.parse(url));
    if (response.statusCode != 200) {
      throw Exception('Playlist load failed: ${response.statusCode}');
    }
    return M3UParser.parse(response.body);
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _service = PlaylistService();
  late Future<List<Channel>> _channelsFuture;

  @override
  void initState() {
    super.initState();
    _channelsFuture = _service.loadChannels();
  }

  void _reload() {
    setState(() {
      _channelsFuture = _service.loadChannels();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Live TV'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SettingsScreen()),
              );
              _reload();
            },
          ),
        ],
      ),
      body: FutureBuilder<List<Channel>>(
        future: _channelsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Text('Error: ${snapshot.error}'),
            );
          }
          final channels = snapshot.data ?? [];
          if (channels.isEmpty) {
            return const Center(child: Text('No channels found'));
          }
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: GridView.builder(
              padding: const EdgeInsets.all(8),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                childAspectRatio: 0.85,
              ),
              itemCount: channels.length,
              itemBuilder: (context, i) {
                final c = channels[i];
                return Card(
                  child: InkWell(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PlayerScreen(channel: c),
                        ),
                      );
                    },
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (c.logo.isNotEmpty)
                          Image.network(
                            c.logo,
                            height: 50,
                            errorBuilder: (_, __, ___) =>
                                const Icon(Icons.tv, size: 50),
                          )
                        else
                          const Icon(Icons.tv, size: 50),
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            c.name,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class PlayerScreen extends StatefulWidget {
  final Channel channel;
  const PlayerScreen({super.key, required this.channel});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late VideoPlayerController _controller;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initPlayer();
  }

  Future<void> _initPlayer() async {
    try {
      _controller = VideoPlayerController.networkUrl(
        Uri.parse(widget.channel.url),
      );
      await _controller.initialize();
      await _controller.play();
      setState(() => _loading = false);
    } catch (e) {
      setState(() {
        _loading = false;
        _error = 'Stream unavailable: $e';
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(widget.channel.name),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: _loading
            ? const CircularProgressIndicator()
            : _error != null
                ? Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.white),
                      textAlign: TextAlign.center,
                    ),
                  )
                : AspectRatio(
                    aspectRatio: _controller.value.aspectRatio,
                    child: VideoPlayer(_controller),
                  ),
      ),
    );
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _service = PlaylistService();
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _service.getPlaylistUrl().then((url) {
      _controller.text = url;
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Playlist URL (M3U/M3U8)'),
            const SizedBox(height: 8),
            TextField(
              controller: _controller,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: 'https://example.com/playlist.m3u',
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () async {
                await _service.setPlaylistUrl(_controller.text.trim());
                if (mounted) Navigator.pop(context);
              },
              child: const Text('Save'),
            ),
            const SizedBox(height: 24),
            const Text(
              'Default: iptv-org Bangladesh playlist\n'
              'Free-to-air channels only.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}
