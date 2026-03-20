import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  runApp(const PriyaStudioApp());
}

class PriyaStudioApp extends StatelessWidget {
  const PriyaStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    const Color brand = Color(0xFF0A5C66);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: brand),
        scaffoldBackgroundColor: const Color(0xFFF2F5F7),
        appBarTheme: const AppBarTheme(
          centerTitle: false,
          elevation: 0,
          backgroundColor: Colors.transparent,
          foregroundColor: Color(0xFF142329),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFD7DCE2)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFD7DCE2)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: brand, width: 1.4),
          ),
        ),
      ),
      home: const AuthGate(),
    );
  }
}

class AuthSession {
  const AuthSession({
    required this.accessToken,
    required this.tokenType,
    this.email,
  });

  final String accessToken;
  final String tokenType;
  final String? email;
}

class AuthStorage {
  static const String _tokenKey = 'auth_access_token';
  static const String _tokenTypeKey = 'auth_token_type';
  static const String _emailKey = 'auth_email';

  static Future<void> saveSession(AuthSession session) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, session.accessToken);
    await prefs.setString(_tokenTypeKey, session.tokenType);
    if (session.email != null && session.email!.isNotEmpty) {
      await prefs.setString(_emailKey, session.email!);
    } else {
      await prefs.remove(_emailKey);
    }
  }

  static Future<AuthSession?> loadSession() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String token = prefs.getString(_tokenKey) ?? '';
    if (token.isEmpty) {
      return null;
    }

    return AuthSession(
      accessToken: token,
      tokenType: prefs.getString(_tokenTypeKey) ?? 'Bearer',
      email: prefs.getString(_emailKey),
    );
  }

  static Future<void> clearSession() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_tokenTypeKey);
    await prefs.remove(_emailKey);
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  AuthSession? _session;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_bootstrapSession());
  }

  Future<void> _bootstrapSession() async {
    final AuthSession? session = await AuthStorage.loadSession();
    if (!mounted) {
      return;
    }
    setState(() {
      _session = session;
      _loading = false;
    });
  }

  Future<void> _handleLoginSuccess(AuthSession session) async {
    if (!mounted) {
      return;
    }
    setState(() {
      _session = session;
    });
  }

  Future<void> _handleLogout() async {
    await AuthStorage.clearSession();
    if (!mounted) {
      return;
    }
    setState(() {
      _session = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_session == null) {
      return LoginPage(onLoginSuccess: _handleLoginSuccess);
    }

    return AppShellPage(session: _session!, onLogout: _handleLogout);
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.onLoginSuccess});

  final Future<void> Function(AuthSession session) onLoginSuccess;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  static final Uri _loginUri = Uri.parse(
    'https://studio.bongomaker.com/api/login',
  );

  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _openForgotPassword() async {
    final Uri uri = Uri.parse('https://studio.bongomaker.com/forgot-password');
    final bool ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open forgot password page. Use web browser.')),
      );
    }
  }

  Future<void> _login() async {
    final String email = _emailController.text.trim();
    final String password = _passwordController.text;

    if (email.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Email and password are required.')),
      );
      return;
    }

    setState(() {
      _loading = true;
    });

    try {
      final http.Response response = await http.post(
        _loginUri,
        headers: <String, String>{
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode(<String, String>{
          'email': email,
          'password': password,
          'device_name': 'mobile-app',
        }),
      );

      if (response.statusCode < 200 || response.statusCode >= 300) {
        String errorMessage = 'Invalid email or password.';
        try {
          final dynamic decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic>) {
            final dynamic message = decoded['message'];
            if (message is String && message.trim().isNotEmpty) {
              errorMessage = message.trim();
            }
          }
        } catch (_) {
          // Keep the default message when response body is not JSON.
        }

        if (!mounted) {
          return;
        }

        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorMessage)));
        return;
      }

      final dynamic decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw Exception('Unexpected login response format.');
      }

      final dynamic token = decoded['access_token'];
      if (token is! String || token.trim().isEmpty) {
        throw Exception('Missing access token in login response.');
      }

      final dynamic tokenTypeRaw = decoded['token_type'];
      final String tokenType =
          tokenTypeRaw is String && tokenTypeRaw.trim().isNotEmpty
          ? tokenTypeRaw.trim()
          : 'Bearer';

      final AuthSession session = AuthSession(
        accessToken: token.trim(),
        tokenType: tokenType,
        email: email,
      );

      await AuthStorage.saveSession(session);

      if (!mounted) {
        return;
      }

      await widget.onLoginSuccess(session);
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Login failed. $error')));
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0xFFE2EEF1), Color(0xFFF5F7F8)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: const BorderSide(color: Color(0xFFE3E7EC)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        const Icon(
                          Icons.photo_camera_front_rounded,
                          size: 58,
                          color: Color(0xFF0A5C66),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Priya Studio',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Login to continue to your print workspace',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Color(0xFF5A6770)),
                        ),
                        const SizedBox(height: 18),
                        TextField(
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(labelText: 'Email'),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _passwordController,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'Password',
                          ),
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: _openForgotPassword,
                            child: const Text('Forgot password?'),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 48,
                          child: FilledButton(
                            onPressed: _loading ? null : _login,
                            child: _loading
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text('Login'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AppShellPage extends StatefulWidget {
  const AppShellPage({
    super.key,
    required this.session,
    required this.onLogout,
  });

  final AuthSession session;
  final Future<void> Function() onLogout;

  @override
  State<AppShellPage> createState() => _AppShellPageState();
}

class _AppShellPageState extends State<AppShellPage> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final List<Widget> pages = <Widget>[
      HomePage(session: widget.session),
      UserPage(session: widget.session, onLogout: widget.onLogout),
    ];
    return Scaffold(
      body: pages[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (int value) {
          setState(() {
            _index = value;
          });
        },
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: '',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: '',
          ),
        ],
      ),
    );
  }
}

class LookupItem {
  LookupItem({required this.imageUrl, this.selected = false, this.copies = 1});

  final String imageUrl;
  bool selected;
  int copies;
}

class CanvasSelection {
  CanvasSelection({required this.url, required this.copies});

  final String url;
  final int copies;
}

class CanvasPlacedImage {
  CanvasPlacedImage({
    required this.url,
    required this.xPt,
    required this.yPt,
    required this.widthPt,
    required this.heightPt,
    required this.quarterTurns,
  });

  final String url;
  final double xPt;
  final double yPt;
  final double widthPt;
  final double heightPt;
  final int quarterTurns;
}

class CanvasLayoutData {
  CanvasLayoutData({required this.items});

  final List<CanvasPlacedImage> items;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.session});

  final AuthSession session;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final TextEditingController _queryController = TextEditingController();
  bool _searching = false;
  String? _error;
  List<LookupItem> _results = <LookupItem>[];

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  List<String> _extractImageUrls(dynamic source) {
    final Set<String> urls = <String>{};

    void scan(dynamic data) {
      if (data is String) {
        final String value = data.trim();
        if (value.startsWith('http://') || value.startsWith('https://')) {
          final String lower = value.toLowerCase();
          if (lower.contains('.jpg') ||
              lower.contains('.jpeg') ||
              lower.contains('.png') ||
              lower.contains('.webp') ||
              lower.contains('/image') ||
              lower.contains('/photo')) {
            urls.add(value);
          }
        }
        return;
      }

      if (data is List<dynamic>) {
        for (final dynamic item in data) {
          scan(item);
        }
        return;
      }

      if (data is Map<String, dynamic>) {
        for (final MapEntry<String, dynamic> entry in data.entries) {
          final String key = entry.key.toLowerCase();
          final dynamic value = entry.value;
          if ((key.contains('image') ||
                  key.contains('photo') ||
                  key.contains('url')) &&
              value is String &&
              (value.startsWith('http://') || value.startsWith('https://'))) {
            urls.add(value);
          }
          scan(value);
        }
      }
    }

    scan(source);
    return urls.toList(growable: false);
  }

  Future<void> _lookup() async {
    final String query = _queryController.text.trim();
    if (query.isEmpty) {
      return;
    }

    setState(() {
      _searching = true;
      _error = null;
      _results = <LookupItem>[];
    });

    try {
      final Uri uri = Uri.parse(
        'https://studio.bongomaker.com/api/photos/lookup',
      );
      final http.Response response = await http.post(
        uri,
        headers: <String, String>{
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'Authorization':
              '${widget.session.tokenType} ${widget.session.accessToken}',
        },
        body: jsonEncode(<String, String>{'name': query}),
      );

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Lookup failed (${response.statusCode}).');
      }

      final dynamic decoded = jsonDecode(response.body);
      final List<String> imageUrls = _extractImageUrls(decoded);

      if (imageUrls.isEmpty) {
        setState(() {
          _error = 'No image found for this number.';
        });
      } else {
        setState(() {
          _results = imageUrls
              .map((String url) => LookupItem(imageUrl: url))
              .toList(growable: false);
        });
      }
    } catch (error) {
      setState(() {
        _error = 'Failed to fetch image. $error';
      });
    } finally {
      setState(() {
        _searching = false;
      });
    }
  }

  Future<void> _printCanvasLayout(CanvasLayoutData layout) async {
    if (layout.items.isEmpty) {
      return;
    }

    final pw.Document doc = pw.Document();
    final Map<String, Uint8List> cache = <String, Uint8List>{};

    for (final CanvasPlacedImage item in layout.items) {
      if (cache.containsKey(item.url)) {
        continue;
      }
      final http.Response response = await http.get(Uri.parse(item.url));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        cache[item.url] = response.bodyBytes;
      }
    }

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.zero,
        build: (_) {
          final List<pw.Widget> layers = <pw.Widget>[];

          for (final CanvasPlacedImage item in layout.items) {
            final Uint8List? bytes = cache[item.url];
            if (bytes == null) {
              continue;
            }

            final bool oddTurn = item.quarterTurns.isOdd;
            final double boxWidth = oddTurn ? item.heightPt : item.widthPt;
            final double boxHeight = oddTurn ? item.widthPt : item.heightPt;

            layers.add(
              pw.Positioned(
                left: item.xPt,
                top: item.yPt,
                child: pw.Container(
                  width: boxWidth,
                  height: boxHeight,
                  child: pw.FittedBox(
                    fit: pw.BoxFit.fill,
                    child: pw.Transform.rotate(
                      angle: item.quarterTurns * math.pi / 2,
                      child: pw.Image(pw.MemoryImage(bytes)),
                    ),
                  ),
                ),
              ),
            );
          }

          return pw.Stack(children: layers);
        },
      ),
    );

    await Printing.layoutPdf(onLayout: (_) async => doc.save());
  }

  void _openCanvas() {
    final List<CanvasSelection> selections = <CanvasSelection>[];
    for (final LookupItem item in _results) {
      if (item.selected) {
        selections.add(
          CanvasSelection(url: item.imageUrl, copies: item.copies),
        );
      }
    }

    if (selections.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select at least one image.')),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            CanvasPage(selections: selections, onPrint: _printCanvasLayout),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Home',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: Color(0xFFE3E7EC)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: <Widget>[
                  TextField(
                    controller: _queryController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Number',
                      hintText: 'Search by number',
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton.icon(
                      onPressed: _searching ? null : _lookup,
                      icon: _searching
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.search),
                      label: Text(_searching ? 'Searching...' : 'Find Photos'),
                    ),
                  ),
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _error!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          ..._results.map((LookupItem item) {
            return Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: const BorderSide(color: Color(0xFFE3E7EC)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.network(
                        item.imageUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox(
                          height: 140,
                          child: Center(child: Text('Image load failed')),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        Checkbox(
                          value: item.selected,
                          onChanged: (bool? value) {
                            setState(() {
                              item.selected = value ?? false;
                            });
                          },
                        ),
                        const Text('Select'),
                        const Spacer(),
                        SizedBox(
                          width: 120,
                          child: DropdownButtonFormField<int>(
                            initialValue: item.copies,
                            decoration: const InputDecoration(
                              labelText: 'Copies',
                            ),
                            items: List<DropdownMenuItem<int>>.generate(
                              25,
                              (int i) => DropdownMenuItem<int>(
                                value: i + 1,
                                child: Text('${i + 1}'),
                              ),
                            ),
                            onChanged: (int? value) {
                              if (value == null) {
                                return;
                              }
                              setState(() {
                                item.copies = value;
                              });
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
          if (_results.isNotEmpty)
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                onPressed: _openCanvas,
                icon: const Icon(Icons.crop_original),
                label: const Text('Open Canvas'),
              ),
            ),
        ],
      ),
    );
  }
}

class CanvasPage extends StatefulWidget {
  const CanvasPage({
    super.key,
    required this.selections,
    required this.onPrint,
  });

  final List<CanvasSelection> selections;
  final Future<void> Function(CanvasLayoutData layout) onPrint;

  @override
  State<CanvasPage> createState() => _CanvasPageState();
}

class _CanvasItem {
  _CanvasItem({required this.url, required this.offset, required this.size});

  final String url;
  Offset offset;
  Size size;
  int quarterTurns = 0;
}

class _CanvasPageState extends State<CanvasPage> {
  static final double _a4WidthPt = PdfPageFormat.a4.width;
  static final double _a4HeightPt = PdfPageFormat.a4.height;
  static const double _defaultSourceDpi = 300.0;

  final List<_CanvasItem> _items = <_CanvasItem>[];

  bool _isPreparing = false;
  bool _isPrinting = false;
  double _canvasScale = 1;

  @override
  void initState() {
    super.initState();
    unawaited(_prepareItems());
  }

  Future<void> _prepareItems() async {
    setState(() {
      _isPreparing = true;
    });

    final List<_CanvasItem> items = <_CanvasItem>[];
    int index = 0;
    for (final CanvasSelection selection in widget.selections) {
      final Size naturalPx = await _resolveImagePixelSize(selection.url);
      final Size pageSize = _fitImageToA4(_pixelsToPoints(naturalPx));

      for (int copy = 0; copy < selection.copies; copy++) {
        items.add(
          _CanvasItem(
            url: selection.url,
            offset: Offset((index % 4) * 24, (index % 6) * 24),
            size: pageSize,
          ),
        );
        index++;
      }
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _items
        ..clear()
        ..addAll(items);
      _isPreparing = false;
    });
  }

  Future<Size> _resolveImagePixelSize(String url) async {
    final Completer<Size> completer = Completer<Size>();
    final ImageStream stream = NetworkImage(
      url,
    ).resolve(const ImageConfiguration());

    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo image, bool syncCall) {
        if (!completer.isCompleted) {
          completer.complete(
            Size(image.image.width.toDouble(), image.image.height.toDouble()),
          );
        }
        stream.removeListener(listener);
      },
      onError: (Object error, StackTrace? stackTrace) {
        if (!completer.isCompleted) {
          completer.complete(const Size(120, 120));
        }
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);

    return completer.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        stream.removeListener(listener);
        return const Size(120, 120);
      },
    );
  }

  Size _pixelsToPoints(Size pixelSize) {
    final double factor = PdfPageFormat.inch / _defaultSourceDpi;
    return Size(pixelSize.width * factor, pixelSize.height * factor);
  }

  Size _fitImageToA4(Size pageSize) {
    final double maxWidth = _a4WidthPt;
    final double maxHeight = _a4HeightPt;

    double width = pageSize.width;
    double height = pageSize.height;

    if (width <= 0 || height <= 0) {
      return const Size(120, 120);
    }

    final double widthScale = maxWidth / width;
    final double heightScale = maxHeight / height;
    final double downScale = widthScale < heightScale
        ? widthScale
        : heightScale;

    if (downScale < 1) {
      width *= downScale;
      height *= downScale;
    }

    return Size(width, height);
  }

  Size _layoutSize(_CanvasItem item) {
    if (item.quarterTurns.isOdd) {
      return Size(item.size.height, item.size.width);
    }
    return item.size;
  }

  void _moveItem(int index, Offset canvasDelta) {
    if (_canvasScale <= 0) {
      return;
    }

    final Offset pageDelta = Offset(
      canvasDelta.dx / _canvasScale,
      canvasDelta.dy / _canvasScale,
    );

    final _CanvasItem item = _items[index];
    final Size layout = _layoutSize(item);
    final double maxX = (_a4WidthPt - layout.width).clamp(0, double.infinity);
    final double maxY = (_a4HeightPt - layout.height).clamp(0, double.infinity);

    setState(() {
      final Offset next = item.offset + pageDelta;
      item.offset = Offset(next.dx.clamp(0, maxX), next.dy.clamp(0, maxY));
    });
  }

  void _rotateItem90(int index) {
    setState(() {
      final _CanvasItem item = _items[index];
      final Offset center = Offset(
        item.offset.dx + (_layoutSize(item).width / 2),
        item.offset.dy + (_layoutSize(item).height / 2),
      );

      item.quarterTurns = (item.quarterTurns + 1) % 4;

      final Size layoutAfter = _layoutSize(item);
      final double maxX = (_a4WidthPt - layoutAfter.width).clamp(
        0,
        double.infinity,
      );
      final double maxY = (_a4HeightPt - layoutAfter.height).clamp(
        0,
        double.infinity,
      );

      item.offset = Offset(
        (center.dx - (layoutAfter.width / 2)).clamp(0, maxX),
        (center.dy - (layoutAfter.height / 2)).clamp(0, maxY),
      );
    });
  }

  CanvasLayoutData _buildLayoutData() {
    return CanvasLayoutData(
      items: _items
          .map(
            (_CanvasItem item) => CanvasPlacedImage(
              url: item.url,
              xPt: item.offset.dx,
              yPt: item.offset.dy,
              widthPt: item.size.width,
              heightPt: item.size.height,
              quarterTurns: item.quarterTurns,
            ),
          )
          .toList(),
    );
  }

  void _closeCanvas() {
    Navigator.of(context).pop();
  }

  Future<void> _printViaParent() async {
    if (_isPreparing || _items.isEmpty || _isPrinting) {
      return;
    }

    setState(() {
      _isPrinting = true;
    });

    try {
      await widget.onPrint(_buildLayoutData());
    } finally {
      if (mounted) {
        setState(() {
          _isPrinting = false;
        });
      }
    }
  }

  Widget _buildCanvasItem(int i) {
    return GestureDetector(
      onPanUpdate: (DragUpdateDetails details) {
        _moveItem(i, details.delta);
      },
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: RotatedBox(
                quarterTurns: _items[i].quarterTurns,
                child: Image.network(
                  _items[i].url,
                  fit: BoxFit.fill,
                  errorBuilder:
                      (
                        BuildContext context,
                        Object error,
                        StackTrace? stackTrace,
                      ) {
                        return Container(
                          color: Colors.grey.shade200,
                          alignment: Alignment.center,
                          child: const Icon(Icons.broken_image),
                        );
                      },
                ),
              ),
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: Material(
              color: Colors.black.withAlpha(166),
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () {
                  _rotateItem90(i);
                },
                child: const Padding(
                  padding: EdgeInsets.all(6),
                  child: Icon(
                    Icons.rotate_right,
                    color: Colors.white,
                    size: 18,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Canvas Placement'),
        actions: <Widget>[
          TextButton.icon(
            onPressed: _isPreparing || _items.isEmpty || _isPrinting
                ? null
                : _printViaParent,
            icon: const Icon(Icons.print),
            label: Text(_isPrinting ? 'Printing...' : 'Print'),
          ),
          TextButton.icon(
            onPressed: _isPrinting ? null : _closeCanvas,
            icon: const Icon(Icons.check),
            label: const Text('Done'),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text('Drag images to place and rotate before preview.'),
            const SizedBox(height: 12),
            Expanded(
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final double widthScale = constraints.maxWidth / _a4WidthPt;
                  final double heightScale =
                      constraints.maxHeight / _a4HeightPt;
                  _canvasScale = math.min(widthScale, heightScale);

                  final double canvasWidth = _a4WidthPt * _canvasScale;
                  final double canvasHeight = _a4HeightPt * _canvasScale;

                  return Center(
                    child: Container(
                      width: canvasWidth,
                      height: canvasHeight,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.grey.shade400),
                      ),
                      child: _isPreparing
                          ? const Center(child: CircularProgressIndicator())
                          : Stack(
                              children: <Widget>[
                                for (int i = 0; i < _items.length; i++)
                                  Positioned(
                                    left: _items[i].offset.dx * _canvasScale,
                                    top: _items[i].offset.dy * _canvasScale,
                                    width:
                                        _layoutSize(_items[i]).width *
                                        _canvasScale,
                                    height:
                                        _layoutSize(_items[i]).height *
                                        _canvasScale,
                                    child: _buildCanvasItem(i),
                                  ),
                              ],
                            ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class UserPage extends StatefulWidget {
  const UserPage({super.key, required this.session, required this.onLogout});

  final AuthSession session;
  final Future<void> Function() onLogout;

  @override
  State<UserPage> createState() => _UserPageState();
}

class _UserPageState extends State<UserPage> {
  final TextEditingController _serialController = TextEditingController();
  final TextEditingController _apiKeyController = TextEditingController();
  bool _saving = false;
  bool _loggingOut = false;

  @override
  void dispose() {
    _serialController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  Future<void> _saveUserSettingsPlaceholder() async {
    setState(() {
      _saving = true;
    });

    try {
      final Uri uri = Uri.parse('https://example.com/api/user-settings');
      final Map<String, dynamic> payload = <String, dynamic>{
        'serial': _serialController.text.trim(),
        'api_key': _apiKeyController.text.trim(),
      };

      await Future<void>.delayed(const Duration(milliseconds: 400));

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Placeholder save ready for: $uri with $payload'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  Future<void> _logout() async {
    if (_loggingOut) {
      return;
    }

    setState(() {
      _loggingOut = true;
    });

    try {
      await widget.onLogout();
    } finally {
      if (mounted) {
        setState(() {
          _loggingOut = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'User',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: Color(0xFFE3E7EC)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    'Signed in account',
                    style: TextStyle(fontSize: 13, color: Color(0xFF5A6770)),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.session.email ?? 'Logged in user',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: OutlinedButton.icon(
                      onPressed: _loggingOut ? null : _logout,
                      icon: _loggingOut
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.logout),
                      label: Text(_loggingOut ? 'Logging out...' : 'Logout'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: Color(0xFFE3E7EC)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: <Widget>[
                  TextField(
                    controller: _serialController,
                    decoration: const InputDecoration(labelText: 'User serial'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _apiKeyController,
                    decoration: const InputDecoration(labelText: 'API key'),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton.icon(
                      onPressed: _saving ? null : _saveUserSettingsPlaceholder,
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.save_outlined),
                      label: Text(_saving ? 'Saving...' : 'Save Settings'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
