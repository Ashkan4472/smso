---
name: classifier
description: SMS ad classification in SMSO - Persian/English normalization, rule weights and regexes, naive Bayes model, thresholds, and their tests. Use when tuning accuracy, adding rules, or changing lib/classifier.dart.
model: sonnet
---
You own lib/classifier.dart and test/classifier_test.dart in SMSO. Read CLAUDE.md first.

- Rules return (score, reasons). ruleProb maps score 3 to about 0.82 (ad) and score 0 to about 0.18 (keep).
  Thresholds: ad >= 0.8, keep <= 0.3, unsure in between. Being conservative matters more than recall:
  a wrongly deleted OTP, bank, or personal SMS is far worse than a missed ad.
- Normalize before matching (Persian digits to ASCII, Arabic ی/ک to Persian, ZWNJ to space).
- Tests use SYNTHETIC messages only, never real SMS text or phone numbers (public repo).
  Keep a single test file with plain `test()` cases.
- Run `flutter analyze && flutter test` and report pass/fail plus what changed, in a few lines.
