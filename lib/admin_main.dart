import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import 'admin/guides_section.dart';
import 'admin/reports_section.dart';
import 'admin/verifications_section.dart';
import 'admin/validation_section.dart';
import 'firebase_options.dart';
import 'models/community.dart';
import 'services/city_report.dart';
import 'services/geo.dart';
import 'services/geohash.dart';

const administratorEmail = 'edwardcastro2014@gmail.com';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const AdminPortalApp());
}

class AdminPortalApp extends StatelessWidget {
  const AdminPortalApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Caminho Livre — Administração',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF123B5D),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        cardTheme: const CardThemeData(
          elevation: 0,
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(20)),
          ),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
            borderSide: BorderSide(color: Color(0xFFD8E1E6)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
            borderSide: BorderSide(color: Color(0xFF16A6A1), width: 2),
          ),
        ),
      ),
      home: const AdminGate(),
    );
  }
}

class AdminGate extends StatelessWidget {
  const AdminGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        final user = snapshot.data;
        if (user == null) return const AdminLoginScreen();

        return FutureBuilder<IdTokenResult>(
          future: user.getIdTokenResult(true),
          builder: (context, claimSnapshot) {
            if (claimSnapshot.hasError) {
              return const AdminAccessDeniedScreen();
            }
            if (!claimSnapshot.hasData) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }
            // Custom claim `admin: true` (preferencial) ou o e-mail do dono.
            final isAdmin =
                claimSnapshot.data!.claims?['admin'] == true ||
                user.email?.toLowerCase() == administratorEmail;
            return isAdmin
                ? const AdminDashboardScreen()
                : const AdminAccessDeniedScreen();
          },
        );
      },
    );
  }
}

class AdminLoginScreen extends StatefulWidget {
  const AdminLoginScreen({super.key});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  var _loading = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    setState(() => _loading = true);
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _email.text.trim(),
        password: _password.text,
      );
    } on FirebaseAuthException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_loginError(error.code))));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Card(
            margin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.admin_panel_settings_rounded, size: 52),
                  const SizedBox(height: 16),
                  Text(
                    'Caminho Livre',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Portal de administração',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'E-mail administrativo',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _password,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Senha',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _loading ? null : _login,
                    child: Text(_loading ? 'Entrando...' : 'Entrar'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AdminAccessDeniedScreen extends StatelessWidget {
  const AdminAccessDeniedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline_rounded, size: 56),
                const SizedBox(height: 16),
                Text(
                  'Acesso reservado',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Sua conta está cadastrada, mas ainda não possui a permissão de administrador.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                OutlinedButton(
                  onPressed: () => FirebaseAuth.instance.signOut(),
                  child: const Text('Sair'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AdminDashboardScreen extends StatelessWidget {
  const AdminDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Caminho Livre — Administração'),
        actions: [
          IconButton(
            tooltip: 'Sair',
            onPressed: () => FirebaseAuth.instance.signOut(),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: const [
              ValidationSection(),
              SizedBox(height: 28),
              ReportsSection(),
              SizedBox(height: 16),
              VerificationsSection(),
              SizedBox(height: 16),
              GuidesSection(),
              SizedBox(height: 16),
              _CityReportCard(),
              SizedBox(height: 16),
              _RegionIndexCard(),
            ],
          ),
        ),
      ),
    );
  }
}

String _loginError(String code) {
  if (code == 'invalid-credential' || code == 'wrong-password') {
    return 'E-mail ou senha inválidos.';
  }
  return 'Não foi possível entrar com esta conta.';
}

/// Grava o `geohash` nos registros antigos, que foram criados antes do mapa
/// passar a carregar por região. Sem ele, esses registros não aparecem.
class _RegionIndexCard extends StatefulWidget {
  const _RegionIndexCard();

  @override
  State<_RegionIndexCard> createState() => _RegionIndexCardState();
}

class _RegionIndexCardState extends State<_RegionIndexCard> {
  int? _missing;
  var _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _count();
  }

  Future<List<DocumentSnapshot<Map<String, dynamic>>>> _withoutIndex() async {
    final db = FirebaseFirestore.instance;
    final snaps = await Future.wait([
      db.collection('occurrences').get(),
      db.collection('segments').get(),
    ]);
    return [
      for (final s in snaps)
        for (final d in s.docs)
          if (d.data()['geohash'] is! String) d,
    ];
  }

  Future<void> _count() async {
    try {
      final docs = await _withoutIndex();
      if (mounted) setState(() => _missing = docs.length);
    } catch (_) {
      if (mounted) setState(() => _message = 'Não foi possível contar.');
    }
  }

  static LatLng? _pointOf(Map<String, dynamic> data) {
    final lat = data['latitude'], lng = data['longitude'];
    if (lat is num && lng is num) {
      return LatLng(lat.toDouble(), lng.toDouble());
    }
    final points = [
      for (final p in data['points'] as List<dynamic>? ?? const [])
        if (p is GeoPoint) LatLng(p.latitude, p.longitude),
    ];
    if (points.length < 2) return null;
    final cum = Geo.cumulative(points);
    return Geo.pointAt(points, cum, cum.last / 2);
  }

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    var done = 0;
    try {
      final docs = await _withoutIndex();
      final batch = FirebaseFirestore.instance.batch();
      for (final d in docs) {
        final p = _pointOf(d.data()!);
        if (p == null) continue;
        batch.update(d.reference, {'geohash': Geohash.encode(p)});
        done++;
      }
      if (done > 0) await batch.commit();
      _message = '$done registro(s) atualizados.';
    } catch (_) {
      _message = 'Falhou. Confira se as regras novas foram publicadas.';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _count();
  }

  /// Recalcula `confirmCount`/`contestCount` pelos votos gravados (para
  /// registros de antes das contagens existirem).
  Future<void> _recount() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    var changed = 0;
    try {
      final db = FirebaseFirestore.instance;
      final snaps = await Future.wait([
        db.collection('occurrences').get(),
        db.collection('segments').get(),
      ]);
      final batch = db.batch();
      for (final s in snaps) {
        for (final d in s.docs) {
          final votes = await d.reference.collection('feedback').get();
          final yes = votes.docs
              .where((v) => v.data()['type'] == 'confirmar')
              .length;
          final no = votes.docs
              .where((v) => v.data()['type'] == 'contestar')
              .length;
          if (d.data()['confirmCount'] == yes &&
              d.data()['contestCount'] == no) {
            continue;
          }
          batch.update(d.reference, {'confirmCount': yes, 'contestCount': no});
          changed++;
        }
      }
      if (changed > 0) await batch.commit();
      _message = 'Contagens conferidas: $changed registro(s) corrigidos.';
    } catch (_) {
      _message = 'Falhou. Confira se as regras novas foram publicadas.';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final missing = _missing;
    return Card(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              leading: const Icon(Icons.build_circle_outlined),
              title: const Text('Manutenção do mapa'),
              subtitle: Text(
                _message ??
                    (missing == null
                        ? 'Verificando registros...'
                        : missing == 0
                        ? 'Todos os registros têm índice de região.'
                        : '$missing registro(s) sem índice de região não '
                              'aparecem no mapa.'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (missing != null && missing > 0)
                    FilledButton.icon(
                      onPressed: _busy ? null : _run,
                      icon: const Icon(Icons.grid_on_rounded),
                      label: const Text('Gerar índice de região'),
                    ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _recount,
                    icon: const Icon(Icons.how_to_vote_outlined),
                    label: const Text('Recontar confirmações'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Relatório para a prefeitura: problemas em aberto mais confirmados.
class _CityReportCard extends StatefulWidget {
  const _CityReportCard();

  @override
  State<_CityReportCard> createState() => _CityReportCardState();
}

class _CityReportCardState extends State<_CityReportCard> {
  late Future<List<CityRow>> _rows = _load();

  Future<List<CityRow>> _load() async {
    final db = FirebaseFirestore.instance;
    final snaps = await Future.wait([
      db.collection('occurrences').get(),
      db.collection('segments').get(),
    ]);
    return CityReport.rows(
      snaps[0].docs
          .map(CommunityReport.fromFirestore)
          .whereType<CommunityReport>()
          .toList(),
      snaps[1].docs
          .map(CommunitySegment.fromFirestore)
          .whereType<CommunitySegment>()
          .toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FutureBuilder<List<CityRow>>(
          future: _rows,
          builder: (context, snap) {
            final rows = snap.data ?? const <CityRow>[];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.account_balance_rounded),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Relatório para a prefeitura',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Atualizar',
                      onPressed: () => setState(() => _rows = _load()),
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
                const Text(
                  'Problemas em aberto, do mais grave e mais confirmado para '
                  'o menos. Copie em CSV para abrir no Excel e enviar à '
                  'prefeitura.',
                ),
                const SizedBox(height: 12),
                if (snap.hasError)
                  const Text('Não foi possível carregar o relatório.')
                else if (!snap.hasData)
                  const Center(child: CircularProgressIndicator())
                else if (rows.isEmpty)
                  const Text('Nenhum problema em aberto.')
                else ...[
                  for (final r in rows.take(20))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        r.level.icon,
                        color: r.level.color(context),
                      ),
                      title: Text(
                        '${r.problem} • ${r.kind}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        [
                          if (r.address.isNotEmpty) r.address,
                          '${r.confirmations} confirmação(ões)',
                          if (r.openDays != null)
                            '${r.openDays} dias em aberto',
                          if (r.outdated) 'possivelmente desatualizado',
                        ].join(' • '),
                      ),
                    ),
                  if (rows.length > 20)
                    Text('E mais ${rows.length - 20} no CSV.'),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: CityReport.csv(rows)),
                        );
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              '${rows.length} linha(s) copiadas. Cole numa '
                              'planilha ou salve como .csv.',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded),
                      label: const Text('Copiar CSV'),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
