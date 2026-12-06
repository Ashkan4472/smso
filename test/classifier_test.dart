import 'package:flutter_test/flutter_test.dart';
import 'package:smso/classifier.dart';

Verdict rules(String addr, String body) =>
    verdictOf(ruleProb(ruleScore(addr, body).$1));

void main() {
  test('normalize', () {
    expect(normalize('۱۲۳'), '123');
    expect(normalize('٤٥'), '45');
    expect(normalize('علي'), 'علی');
    expect(normalize('می‌شود'), 'می شود');
  });

  test('senderKind', () {
    expect(senderKind('09121234567'), SenderKind.person);
    expect(senderKind('+989121234567'), SenderKind.person);
    expect(senderKind('30001234'), SenderKind.panel);
    expect(senderKind('Digikala'), SenderKind.brand);
  });

  test('rules: panel ad', () {
    expect(
        rules('30001234',
            'جشنواره تخفیف ویژه فروشگاه نمونه https://shop.example.com لغو11'),
        Verdict.ad);
    expect(rules('30001234', 'Big sale, 50% discount! Reply stop or unsubscribe'),
        Verdict.ad);
  });

  test('rules: keep OTP / bank / person', () {
    expect(rules('Digikala', 'کد تایید شما: ۴۵۶۷۸'), Verdict.keep);
    expect(rules('Bank', 'برداشت 500,000 ریال مانده 1,200,000'), Verdict.keep);
    expect(rules('09121234567', 'سلام، فردا ساعت 5 میای؟ https://x.com'), Verdict.keep);
  });

  test('threshold boundary', () {
    expect(verdictOf(0.5), Verdict.ad);
    expect(verdictOf(0.49), Verdict.unsure);
    expect(verdictOf(0.3), Verdict.keep);
    expect(verdictOf(0.31), Verdict.unsure);
    // Panel sender alone scores exactly 0.5.
    expect(ruleProb(1.5), closeTo(0.5, 1e-9));
    expect(rules('30001234', 'سلام'), Verdict.ad);
    // Panel + OTP/bank stays out of ad; person needs heavy ad text.
    expect(rules('30001234', 'کد تایید شما: 45678'), Verdict.keep);
    expect(rules('30001234', 'واریز 500 ریال مانده 100'), Verdict.keep);
    expect(rules('09121234567', 'تخفیف ویژه https://x.com'), Verdict.keep);
    expect(
        rules('09121234567',
            'جشنواره تخفیف ویژه https://x.com لغو11 رایگان'),
        Verdict.ad);
  });

  test('naive bayes', () {
    final ads = [
      for (var i = 0; i < 10; i++)
        features('30001234', 'جشنواره تخفیف ویژه فروش $i https://shop.example.com')
    ];
    final keeps = [
      for (var i = 0; i < 10; i++)
        features('09121234567', 'سلام فردا ساعت $i میای خونه شام')
    ];
    final nb = NaiveBayes();
    expect(nb.ready, isFalse);
    nb.train([...ads.map((f) => (f, true)), ...keeps.map((f) => (f, false))]);
    expect(nb.ready, isTrue);
    expect(nb.pAd(features('30001234', 'تخفیف ویژه جشنواره فروش https://a.example.com')),
        greaterThan(0.5));
    expect(nb.pAd(features('09121234567', 'سلام فردا میای خونه شام')),
        lessThan(0.5));
  });

  test('combine', () {
    expect(combine(Mode.rules, 0.9, 0.1), 0.9);
    expect(combine(Mode.model, 0.9, 0.1), 0.1);
    expect(combine(Mode.both, 0.9, 0.1), closeTo(0.5, 1e-9));
    expect(combine(Mode.both, 0.9, null), 0.9);
    expect(combine(Mode.model, 0.9, null), 0.9);
  });
}
