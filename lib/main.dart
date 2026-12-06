import 'dart:convert';

import 'package:flutter/material.dart';

import 'classifier.dart';
import 'sms.dart';

void main() => runApp(const SmsoApp());

class SmsoApp extends StatelessWidget {
  const SmsoApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'SMSO',
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        themeMode: ThemeMode.system,
        home: Home(AppState()..load()),
      );
}

ThemeData _theme(Brightness b) => ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF00796B), brightness: b),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );

/// One sender's messages within one verdict tab.
class Group {
  final String address;
  final String? name;
  final List<Sms> msgs;
  final double avgAd;
  Group(this.address, this.name, this.msgs, this.avgAd);
  String get title => name ?? address;
}

class AppState extends ChangeNotifier {
  final store = Store();
  final nb = NaiveBayes();
  Mode mode = Mode.both;
  List<Sms> all = [];
  bool loading = true, isDefault = false;
  String defaultInfo = '';
  String? error;
  Map<String, String> contacts = {};
  // Precomputed in _rescore: verdict -> sender groups, biggest first.
  Map<Verdict, List<Group>> groups = {for (final v in Verdict.values) v: []};
  Map<Verdict, int> counts = {for (final v in Verdict.values) v: 0};

  // Per-message caches; rules and tokens don't change, only the model does.
  final _rule = <String, (double, List<String>)>{};
  final _toks = <String, List<String>>{};
  final _p = <String, double>{};

  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      if (!await SmsApi.requestRead()) throw 'SMS permission was denied.';
      try {
        contacts = await SmsApi.contacts();
      } catch (_) {
        contacts = {}; // no contacts access: nothing is protected by name
      }
      await store.load();
      await _refresh();
    } catch (e) {
      error = '$e';
    }
    loading = false;
    notifyListeners();
  }

  Future<void> _refresh() async {
    isDefault = await SmsApi.isDefault();
    defaultInfo = await SmsApi.defaultInfo();
    all = await SmsApi.list();
    for (final m in all) {
      _rule.putIfAbsent(m.key, () => ruleScore(m.address, m.body));
      _toks.putIfAbsent(m.key, () => features(m.address, m.body));
    }
    _rescore();
  }

  void _rescore() {
    nb.train(store.labels.values
        .map((e) => (features(e.address, e.body), e.label == 'ad')));
    for (final m in all) {
      final rule = ruleProb(_rule[m.key]!.$1);
      _p[m.key] = combine(mode, rule, nb.ready ? nb.pAd(_toks[m.key]!) : null);
    }
    _regroup();
  }

  void _regroup() {
    final by = {for (final v in Verdict.values) v: <String, List<Sms>>{}};
    for (final m in all) {
      (by[verdict(m)]![m.address] ??= []).add(m);
    }
    for (final v in Verdict.values) {
      groups[v] = [
        for (final e in by[v]!.entries)
          Group(e.key, contactName(e.value.first), e.value,
              e.value.fold(0.0, (a, m) => a + pAd(m)) / e.value.length),
      ]..sort((a, b) => b.msgs.length.compareTo(a.msgs.length));
      counts[v] = by[v]!.values.fold(0, (a, l) => a + l.length);
    }
  }

  void setMode(Mode m) {
    mode = m;
    _rescore();
    notifyListeners();
  }

  String? label(Sms m) => store.labels[m.key]?.label;
  double pAd(Sms m) => _p[m.key]!;
  List<String> reasons(Sms m) => _rule[m.key]!.$2;

  String? contactName(Sms m) {
    final k = phoneKey(m.address);
    return k.isEmpty ? null : contacts[k];
  }

  /// Saved contacts are always kept, whatever the label or score.
  Verdict verdict(Sms m) => contactName(m) != null
      ? Verdict.keep
      : switch (label(m)) {
        'ad' => Verdict.ad,
        'keep' => Verdict.keep,
        _ => verdictOf(pAd(m)),
      };

  Future<void> setLabel(Iterable<Sms> ms, String? label) async {
    for (final m in ms) {
      label == null
          ? store.labels.remove(m.key)
          : store.labels[m.key] = Example(m.address, m.body, label);
    }
    await store.save();
    _rescore();
    notifyListeners();
  }

  Future<bool> _ensureDefault() async =>
      await SmsApi.isDefault() || await SmsApi.requestDefault();

  /// Backup first, then delete. Returns number deleted.
  Future<int> delete(List<Sms> ms) async {
    ms = ms.where((m) => contactName(m) == null).toList(); // defence in depth
    if (ms.isEmpty) return 0;
    if (!await _ensureDefault()) {
      throw 'SMSO must be the default SMS app to delete messages.';
    }
    await store.backup(ms);
    final n = await SmsApi.delete(ms.map((m) => m.id).toList());
    await _refresh();
    notifyListeners();
    return n;
  }

  Future<int> restoreLast() async {
    final f = await store.lastBackup();
    if (f == null) throw 'No backup to restore.';
    if (!await _ensureDefault()) {
      throw 'SMSO must be the default SMS app to restore messages.';
    }
    final ms = (jsonDecode(await f.readAsString()) as List)
        .map((j) => Sms.fromJson(j))
        .toList();
    final n = await SmsApi.restore(ms);
    await f.rename('${f.path}.restored');
    await _refresh();
    notifyListeners();
    return n;
  }
}

TextDirection dirOf(String s) =>
    RegExp(r'[؀-ۿ]').hasMatch(s) ? TextDirection.rtl : TextDirection.ltr;

const verdictColor = {
  Verdict.ad: Colors.red,
  Verdict.unsure: Colors.orange,
  Verdict.keep: Colors.green,
};

/// Runs [f] under a blocking progress dialog, then shows its result.
/// Navigator and messenger are taken before any await so the result cannot be lost.
Future<void> run(BuildContext context, Future<String> Function() f, {String? busy}) async {
  final messenger = ScaffoldMessenger.of(context);
  final nav = Navigator.of(context, rootNavigator: true);
  if (busy != null) {
    showDialog(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 20),
            Expanded(child: Text(busy)),
          ]),
        ),
      ),
    );
  }
  String msg;
  try {
    msg = await f();
  } catch (e) {
    msg = '$e';
  }
  if (busy != null) nav.pop();
  messenger.showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 8)));
}

class Home extends StatelessWidget {
  final AppState s;
  const Home(this.s, {super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('SMSO'), actions: [
          IconButton(tooltip: 'Reload', onPressed: s.load, icon: const Icon(Icons.refresh)),
        ]),
        body: ListenableBuilder(listenable: s, builder: (context, _) {
          if (s.loading) {
            return const Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Reading messages...'),
            ]));
          }
          if (s.error != null) {
            return Center(
                child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.error_outline, size: 48),
                const SizedBox(height: 12),
                Text(s.error!, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton.icon(
                    onPressed: s.load,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry')),
              ]),
            ));
          }
          final theme = Theme.of(context);
          final labeledAds =
              s.store.labels.values.where((e) => e.label == 'ad').length;
          final labeledKeep = s.store.labels.length - labeledAds;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Card(
              color: s.isDefault ? theme.colorScheme.tertiaryContainer : theme.colorScheme.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                      s.isDefault
                          ? 'SMSO is your default SMS app'
                          : 'Not the default SMS app',
                      style: theme.textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(s.isDefault
                      ? 'New SMS are saved silently, without notifications. Switch back to your normal SMS app when you finish cleaning up.'
                      : 'Only needed while deleting. SMSO asks for it when you delete.'),
                  Text('System: ${s.defaultInfo}', style: theme.textTheme.bodySmall),
                  if (s.isDefault)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton(
                          onPressed: SmsApi.openDefaultApps,
                          child: const Text('Switch back')),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: 20),
            Text('${s.all.length} messages', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 12),
            Row(children: [
              for (final (i, v) in Verdict.values.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: _StatCard(s, v, i)),
              ],
            ]),
            const SizedBox(height: 20),
            SegmentedButton<Mode>(
              segments: const [
                ButtonSegment(value: Mode.rules, label: Text('Rules')),
                ButtonSegment(value: Mode.model, label: Text('Model')),
                ButtonSegment(value: Mode.both, label: Text('Both')),
              ],
              selected: {s.mode},
              onSelectionChanged: (m) => s.setMode(m.first),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.lock_outline),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                        'Trained on this phone. Nothing leaves your device.\n'
                        '${s.nb.ready ? 'Model uses' : 'Labels so far:'} $labeledAds ad and $labeledKeep keep labels.'
                        '${s.nb.ready ? '' : ' It needs at least ${NaiveBayes.minPerClass} of each; until then, rules decide.'}'),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => _open(context, s, 0),
              icon: const Icon(Icons.checklist),
              label: const Text('Review messages'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => run(context,
                  () async => 'Restored ${await s.restoreLast()} messages.',
                  busy: 'Restoring messages...'),
              icon: const Icon(Icons.restore),
              label: const Text('Restore last deletion'),
            ),
          ]);
        }),
      );
}

void _open(BuildContext context, AppState s, int tab) => Navigator.push(
    context, MaterialPageRoute(builder: (_) => ReviewPage(s, tab)));

class _StatCard extends StatelessWidget {
  final AppState s;
  final Verdict v;
  final int tab;
  const _StatCard(this.s, this.v, this.tab);

  @override
  Widget build(BuildContext context) {
    final c = verdictColor[v]!;
    return Card(
      color: c.withValues(alpha: 0.15),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _open(context, s, tab),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(children: [
            Text('${s.counts[v]}',
                style: Theme.of(context)
                    .textTheme
                    .headlineMedium
                    ?.copyWith(color: c, fontWeight: FontWeight.bold)),
            Text(switch (v) {
              Verdict.ad => 'Ads',
              Verdict.unsure => 'Unsure',
              Verdict.keep => 'Keep',
            }),
          ]),
        ),
      ),
    );
  }
}

Future<void> confirmDelete(BuildContext context, AppState s, List<Sms> ms) async {
  final senders = ms.map((m) => m.address).toSet().length;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Delete ${ms.length} messages?'),
      content: Text('${ms.length} messages from $senders senders. '
          'Messages from your saved contacts are excluded and never deleted. '
          'A backup is saved first, so you can undo with "Restore last deletion".'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
      ],
    ),
  );
  if (ok == true && context.mounted) {
    await run(context, () async {
      final n = await s.delete(ms);
      var msg = 'Deleted $n of ${ms.length} messages.';
      if (n < ms.length) msg += ' Some were not deleted. System: ${await SmsApi.defaultInfo()}';
      return msg;
    }, busy: 'Deleting ${ms.length} messages...');
  }
}

class ReviewPage extends StatefulWidget {
  final AppState s;
  final int tab;
  const ReviewPage(this.s, this.tab, {super.key});

  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  String q = '';

  AppState get s => widget.s;

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        initialIndex: widget.tab,
        child: ListenableBuilder(listenable: s, builder: (context, _) {
          final ads = [for (final g in s.groups[Verdict.ad]!) ...g.msgs];
          return Scaffold(
            appBar: AppBar(
              title: const Text('Review'),
              bottom: TabBar(tabs: [
                for (final v in Verdict.values) Tab(text: '${v.name} (${s.counts[v]})'),
              ]),
            ),
            floatingActionButton: ads.isEmpty
                ? null
                : Builder(builder: (context) {
                    // FAB only on the Ad tab.
                    final tc = DefaultTabController.of(context);
                    return ListenableBuilder(
                      listenable: tc,
                      builder: (context, _) => tc.index != 0
                          ? const SizedBox.shrink()
                          : FloatingActionButton.extended(
                              onPressed: () => confirmDelete(context, s, ads),
                              icon: const Icon(Icons.delete_sweep),
                              label: Text('Delete ${ads.length} ads'),
                            ),
                    );
                  }),
            body: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: SearchBar(
                  hintText: 'Search sender, name or text',
                  leading: const Icon(Icons.search),
                  elevation: const WidgetStatePropertyAll(0),
                  onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
                ),
              ),
              Expanded(
                child: TabBarView(children: [
                  for (final v in Verdict.values) _list(v),
                ]),
              ),
            ]),
          );
        }),
      );

  bool _match(Group g) =>
      q.isEmpty ||
      g.address.toLowerCase().contains(q) ||
      (g.name?.toLowerCase().contains(q) ?? false) ||
      g.msgs.any((m) => m.body.toLowerCase().contains(q));

  Widget _list(Verdict v) {
    final gs = s.groups[v]!.where(_match).toList();
    if (gs.isEmpty) return const Center(child: Text('Nothing here.'));
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      itemCount: gs.length,
      itemBuilder: (context, i) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: _GroupCard(s, gs[i], v, key: ValueKey('$v|${gs[i].address}')),
      ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  final AppState s;
  final Group g;
  final Verdict v;
  const _GroupCard(this.s, this.g, this.v, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isContact = g.name != null;
    final first = g.msgs.first.body;
    return Card(
      clipBehavior: Clip.antiAlias,
      color: theme.colorScheme.surfaceContainer,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        leading: CircleAvatar(
          backgroundColor: verdictColor[v]!.withValues(alpha: 0.18),
          child: Text('${g.msgs.length}'),
        ),
        title: Row(children: [
          if (isContact) ...[const Icon(Icons.person, size: 16), const SizedBox(width: 4)],
          Expanded(child: Text(g.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ]),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (isContact) Text(g.address),
          Text('${g.msgs.length} messages · avg ${(g.avgAd * 100).round()}% ad'),
          Text(first, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: dirOf(first)),
        ]),
        childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        children: [
          if (isContact)
            const ListTile(
              dense: true,
              leading: Icon(Icons.shield_outlined),
              title: Text('Saved contact, protected. Never deleted.'),
            ),
          Wrap(spacing: 8, children: [
            TextButton(onPressed: () => s.setLabel(g.msgs, 'ad'), child: const Text('All ads')),
            TextButton(onPressed: () => s.setLabel(g.msgs, 'keep'), child: const Text('Keep all')),
            TextButton(onPressed: () => s.setLabel(g.msgs, null), child: const Text('Clear')),
          ]),
          // ponytail: shrinkWrap builds all of one sender's messages; fine to a few hundred.
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: g.msgs.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) => _tile(g.msgs[i]),
          ),
        ],
      ),
    );
  }

  Widget _tile(Sms m) {
    final l = s.label(m);
    final date = DateTime.fromMillisecondsSinceEpoch(m.date).toString().substring(0, 16);
    final why = s.reasons(m);
    return ListTile(
      key: ValueKey(m.key),
      title: Text(m.body, textDirection: dirOf(m.body)),
      subtitle: Text('$date · ${(s.pAd(m) * 100).round()}% ad'
          '${l != null ? ' · labeled $l' : ''}'
          '${why.isEmpty ? '' : ' · ${why.join(', ')}'}'),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: 'Ad',
          isSelected: l == 'ad',
          selectedIcon: const Icon(Icons.thumb_down, color: Colors.red),
          icon: const Icon(Icons.thumb_down_outlined),
          onPressed: () => s.setLabel([m], l == 'ad' ? null : 'ad'),
        ),
        IconButton(
          tooltip: 'Keep',
          isSelected: l == 'keep',
          selectedIcon: const Icon(Icons.thumb_up, color: Colors.green),
          icon: const Icon(Icons.thumb_up_outlined),
          onPressed: () => s.setLabel([m], l == 'keep' ? null : 'keep'),
        ),
      ]),
    );
  }
}
