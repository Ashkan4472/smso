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
        theme: ThemeData(colorSchemeSeed: Colors.teal),
        home: Home(AppState()..load()),
      );
}

class AppState extends ChangeNotifier {
  final store = Store();
  final nb = NaiveBayes();
  Mode mode = Mode.both;
  List<Sms> all = [];
  bool loading = true, isDefault = false;
  String? error;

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
  }

  void setMode(Mode m) {
    mode = m;
    _rescore();
    notifyListeners();
  }

  String? label(Sms m) => store.labels[m.key]?.label;
  double pAd(Sms m) => _p[m.key]!;
  List<String> reasons(Sms m) => _rule[m.key]!.$2;

  Verdict verdict(Sms m) => switch (label(m)) {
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

Future<void> run(BuildContext context, Future<String> Function() f) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    messenger.showSnackBar(SnackBar(content: Text(await f())));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$e')));
  }
}

class Home extends StatelessWidget {
  final AppState s;
  const Home(this.s, {super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('SMSO'), actions: [
          IconButton(onPressed: s.load, icon: const Icon(Icons.refresh)),
        ]),
        body: ListenableBuilder(listenable: s, builder: (context, _) {
          if (s.loading) return const Center(child: CircularProgressIndicator());
          if (s.error != null) {
            return Center(child: Text(s.error!, textAlign: TextAlign.center));
          }
          final counts = {for (final v in Verdict.values) v: 0};
          for (final m in s.all) {
            counts[s.verdict(m)] = counts[s.verdict(m)]! + 1;
          }
          final labeledAds =
              s.store.labels.values.where((e) => e.label == 'ad').length;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Card(
              color: s.isDefault ? Colors.amber.shade100 : null,
              child: ListTile(
                title: Text(s.isDefault
                    ? 'SMSO is your default SMS app'
                    : 'Not the default SMS app'),
                subtitle: Text(s.isDefault
                    ? 'New SMS are saved silently, without notifications. Switch back to your normal SMS app when you finish cleaning up.'
                    : 'Only needed while deleting. SMSO asks for it when you delete.'),
                trailing: s.isDefault
                    ? TextButton(
                        onPressed: SmsApi.openDefaultApps,
                        child: const Text('Switch back'))
                    : null,
              ),
            ),
            const SizedBox(height: 12),
            Text('${s.all.length} messages', style: Theme.of(context).textTheme.titleLarge),
            Wrap(spacing: 8, children: [
              for (final v in Verdict.values)
                Chip(
                  label: Text('${v.name}: ${counts[v]}'),
                  side: BorderSide(color: verdictColor[v]!),
                ),
            ]),
            const SizedBox(height: 12),
            SegmentedButton<Mode>(
              segments: const [
                ButtonSegment(value: Mode.rules, label: Text('Rules')),
                ButtonSegment(value: Mode.model, label: Text('Model')),
                ButtonSegment(value: Mode.both, label: Text('Both')),
              ],
              selected: {s.mode},
              onSelectionChanged: (m) => s.setMode(m.first),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(s.nb.ready
                  ? 'Model trained on $labeledAds ad and ${s.store.labels.length - labeledAds} keep labels.'
                  : 'Model needs at least ${NaiveBayes.minPerClass} ad and ${NaiveBayes.minPerClass} keep labels '
                      '(you have $labeledAds and ${s.store.labels.length - labeledAds}). Until then, rules decide.'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => SendersPage(s))),
              icon: const Icon(Icons.people),
              label: const Text('Review by sender'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => run(context,
                  () async => 'Restored ${await s.restoreLast()} messages.'),
              icon: const Icon(Icons.restore),
              label: const Text('Restore last deletion'),
            ),
          ]);
        }),
      );
}

Future<void> confirmDelete(BuildContext context, AppState s, List<Sms> ms) async {
  final senders = ms.map((m) => m.address).toSet().length;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Delete ${ms.length} messages?'),
      content: Text('${ms.length} messages from $senders senders. '
          'A backup is saved first, so you can undo with "Restore last deletion".'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
      ],
    ),
  );
  if (ok == true && context.mounted) {
    await run(context, () async => 'Deleted ${await s.delete(ms)} messages.');
  }
}

class SendersPage extends StatelessWidget {
  final AppState s;
  const SendersPage(this.s, {super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: ListenableBuilder(listenable: s, builder: (context, _) {
          // verdict -> sender -> messages
          final groups = {for (final v in Verdict.values) v: <String, List<Sms>>{}};
          for (final m in s.all) {
            (groups[s.verdict(m)]![m.address] ??= []).add(m);
          }
          final ads = groups[Verdict.ad]!.values.expand((l) => l).toList();
          return Scaffold(
            appBar: AppBar(
              title: const Text('Senders'),
              bottom: TabBar(tabs: [
                for (final v in Verdict.values)
                  Tab(text: '${v.name} (${groups[v]!.values.fold(0, (a, l) => a + l.length)})'),
              ]),
            ),
            floatingActionButton: ads.isEmpty
                ? null
                : FloatingActionButton.extended(
                    onPressed: () => confirmDelete(context, s, ads),
                    icon: const Icon(Icons.delete_sweep),
                    label: Text('Delete ${ads.length} ads'),
                  ),
            body: TabBarView(children: [
              for (final v in Verdict.values) _senderList(context, groups[v]!),
            ]),
          );
        }),
      );

  Widget _senderList(BuildContext context, Map<String, List<Sms>> bySender) {
    final senders = bySender.keys.toList()
      ..sort((a, b) => bySender[b]!.length.compareTo(bySender[a]!.length));
    return ListView.builder(
      itemCount: senders.length,
      itemBuilder: (context, i) {
        final addr = senders[i];
        final ms = bySender[addr]!;
        final total = s.all.where((m) => m.address == addr).toList();
        return ListTile(
          title: Text(addr),
          subtitle: Text(ms.first.body,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textDirection: dirOf(ms.first.body)),
          leading: CircleAvatar(child: Text('${ms.length}')),
          trailing: PopupMenuButton<String?>(
            onSelected: (l) => s.setLabel(total, l == 'clear' ? null : l),
            itemBuilder: (_) => [
              PopupMenuItem(value: 'ad', child: Text('All ${total.length} are ads')),
              PopupMenuItem(value: 'keep', child: Text('Keep all ${total.length}')),
              const PopupMenuItem(value: 'clear', child: Text('Clear labels')),
            ],
          ),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => SenderPage(s, addr))),
        );
      },
    );
  }
}

class SenderPage extends StatelessWidget {
  final AppState s;
  final String address;
  const SenderPage(this.s, this.address, {super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: s,
        builder: (context, _) {
          final ms = s.all.where((m) => m.address == address).toList();
          final ads = ms.where((m) => s.verdict(m) == Verdict.ad).toList();
          return Scaffold(
            appBar: AppBar(title: Text(address), actions: [
              TextButton(onPressed: () => s.setLabel(ms, 'ad'), child: const Text('All ads')),
              TextButton(onPressed: () => s.setLabel(ms, 'keep'), child: const Text('Keep all')),
            ]),
            floatingActionButton: ads.isEmpty
                ? null
                : FloatingActionButton.extended(
                    onPressed: () => confirmDelete(context, s, ads),
                    icon: const Icon(Icons.delete),
                    label: Text('Delete ${ads.length} ads'),
                  ),
            body: ListView.separated(
              padding: const EdgeInsets.only(bottom: 88),
              itemCount: ms.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) => _tile(ms[i]),
            ),
          );
        },
      );

  Widget _tile(Sms m) {
    final v = s.verdict(m);
    final l = s.label(m);
    final date = DateTime.fromMillisecondsSinceEpoch(m.date).toString().substring(0, 16);
    return ListTile(
      leading: Icon(Icons.circle, color: verdictColor[v], size: 14),
      title: Text(m.body, textDirection: dirOf(m.body)),
      subtitle: Text('$date · ${(s.pAd(m) * 100).round()}% ad'
          '${l != null ? ' · labeled $l' : ''}'
          '${s.reasons(m).isEmpty ? '' : ' · ${s.reasons(m).join(', ')}'}'),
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
