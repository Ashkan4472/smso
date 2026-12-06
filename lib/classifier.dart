import 'dart:math';

enum Verdict { ad, unsure, keep }

enum Mode { rules, model, both }

const adThreshold = 0.8;
const keepThreshold = 0.3;

Verdict verdictOf(double pAd) => pAd >= adThreshold
    ? Verdict.ad
    : pAd <= keepThreshold
        ? Verdict.keep
        : Verdict.unsure;

const _charMap = {
  'ي': 'ی', 'ى': 'ی', 'ك': 'ک', 'ة': 'ه', 'أ': 'ا', 'إ': 'ا', 'آ': 'ا', //
  'ؤ': 'و', '٪': '%', '‌': ' ',
};

/// Lowercase, Arabic->Persian letters, Persian/Arabic digits->ASCII,
/// drop diacritics and tatweel, ZWNJ->space.
String normalize(String s) {
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    if (r >= 0x06F0 && r <= 0x06F9) {
      b.writeCharCode(r - 0x06F0 + 48);
    } else if (r >= 0x0660 && r <= 0x0669) {
      b.writeCharCode(r - 0x0660 + 48);
    } else if ((r >= 0x064B && r <= 0x065F) || r == 0x0640) {
      continue;
    } else {
      final c = String.fromCharCode(r);
      b.write(_charMap[c] ?? c);
    }
  }
  return b.toString();
}

enum SenderKind { person, panel, brand, number }

SenderKind senderKind(String address) {
  final a = normalize(address).replaceAll(RegExp(r'[\s\-()]'), '');
  if (RegExp(r'^(\+98|0098|0)?9\d{9}$').hasMatch(a)) return SenderKind.person;
  if (RegExp(r'^\+\d{10,}$').hasMatch(a)) return SenderKind.person;
  // Iranian bulk-SMS panel lines.
  if (RegExp(r'^(\+98)?(1000|2000|3000|5000|9821)\d{3,}$').hasMatch(a)) {
    return SenderKind.panel;
  }
  if (RegExp(r'\p{L}', unicode: true).hasMatch(a)) return SenderKind.brand;
  return SenderKind.number;
}

final _optOut = RegExp(
    r'لغو\s*[=:]?\s*\d|ارسال\s*عدد|انصراف|لغو\s*عضویت|unsubscribe|\bstop\b|opt.?out');
final _link = RegExp(r'https?://|www\.|\.ir\b|\.com\b|bit\.ly|t\.me/');
final _adWords = RegExp(
    r'تخفیف|جشنواره|حراج|رایگان|هدیه|قرعه|جایزه|ویژه|فروش|پیشنهاد|اشانتیون|discount|sale|offer|free|promo|%');
final _otp = RegExp(
    r'کد\s*(تایید|ورود|یکبار|فعال)|رمز|otp|verification code|your code|password|passcode');
final _bank = RegExp(
    r'برداشت|واریز|مانده|موجودی|انتقال\s*وجه|withdraw|deposit|balance');

/// Hand-written rule score; higher = more ad-like. Reasons are shown in the UI.
(double, List<String>) ruleScore(String address, String body) {
  final t = normalize(body);
  var s = 0.0;
  final why = <String>[];
  void add(double w, String r) {
    s += w;
    why.add(r);
  }

  switch (senderKind(address)) {
    case SenderKind.person:
      add(-4, 'personal number');
    case SenderKind.panel:
      add(1.5, 'bulk panel sender');
    default:
  }
  if (_optOut.hasMatch(t)) add(3, 'opt-out text');
  if (_link.hasMatch(t)) add(1, 'link');
  final ads = _adWords.allMatches(t).map((m) => m[0]).toSet().length;
  if (ads > 0) add(min(ads, 3).toDouble(), 'ad words ×$ads');
  if (_otp.hasMatch(t)) add(-3, 'code/password');
  if (_bank.hasMatch(t)) add(-3, 'bank transaction');
  return (s, why);
}

double ruleProb(double score) => 1 / (1 + exp(-(score - 1.5)));

/// Tokens for the model: words, digit runs collapsed, plus sender features.
List<String> features(String address, String body) {
  final words = normalize(body)
      .split(RegExp(r'[^\p{L}\p{N}%]+', unicode: true))
      .where((w) => w.length > 1)
      .map((w) => RegExp(r'^\d+$').hasMatch(w) ? '<n${min(w.length, 6)}>' : w);
  return [
    ...words,
    '@${normalize(address)}',
    '@kind:${senderKind(address).name}',
    if (_link.hasMatch(normalize(body))) '<link>',
  ];
}

/// Multinomial naive Bayes over token sets, trained on the user's own labels.
class NaiveBayes {
  static const minPerClass = 10;
  final _counts = [<String, int>{}, <String, int>{}]; // 0 keep, 1 ad
  final _tokens = [0, 0];
  final docs = [0, 0];
  int _vocab = 0;

  bool get ready => docs[0] >= minPerClass && docs[1] >= minPerClass;

  void train(Iterable<(List<String>, bool)> examples) {
    for (final c in _counts) {
      c.clear();
    }
    _tokens.setAll(0, [0, 0]);
    docs.setAll(0, [0, 0]);
    for (final (toks, ad) in examples) {
      final k = ad ? 1 : 0;
      docs[k]++;
      for (final t in toks.toSet()) {
        _counts[k][t] = (_counts[k][t] ?? 0) + 1;
        _tokens[k]++;
      }
    }
    _vocab = {..._counts[0].keys, ..._counts[1].keys}.length;
  }

  double pAd(List<String> toks) {
    var lo = log((docs[1] + 1) / (docs[0] + 1));
    for (final t in toks.toSet()) {
      lo += log(((_counts[1][t] ?? 0) + 1) / (_tokens[1] + _vocab)) -
          log(((_counts[0][t] ?? 0) + 1) / (_tokens[0] + _vocab));
    }
    return 1 / (1 + exp(-lo));
  }
}

/// Combines rules and model. Mode.both averages them, which is deliberately
/// conservative: both must lean "ad" to reach the ad threshold.
double combine(Mode mode, double rule, double? model) {
  if (model == null || mode == Mode.rules) return rule;
  return mode == Mode.model ? model : (rule + model) / 2;
}
