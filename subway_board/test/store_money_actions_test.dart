// The Money actions behind Settings and the Money pages, end to end through
// AppState: what deleting a category, an account, a goal or a trip budget
// does to the entries that pointed at it, balance updates, review, and the
// Money tab's sections. Each is undoable where the screen offers UNDO.
import 'package:flutter_test/flutter_test.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';

void main() {
  late AppState app;
  late Money m;
  // Wed 2 Dec 2026, noon.
  final t0 = DateTime(2026, 12, 2, 12).millisecondsSinceEpoch;
  late int Function() realNow;

  setUp(() {
    realNow = nowMs;
    nowMs = () => t0;
    app = AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = []
      ..s.settings.notify = false;
    m = app.s.money;
    m.accounts
      ..clear()
      ..addAll([
        Account(id: 'bank', name: 'Bank', color: '#2266ff', opening: 100000, created: 0),
        Account(id: 'card', name: 'Card', type: 'credit', color: '#ff6622', created: 0),
      ]);
    m.defaultAcct = 'bank';
    m.txns.clear();
  });
  tearDown(() {
    app.dispose();
    nowMs = realNow;
  });

  Txn spend(
    String id,
    int amount, {
    String cat = 'food',
    String acct = 'bank',
    String plan = '',
    bool review = false,
  }) =>
      Txn(id: id, title: 'Spend $id', cat: cat, at: t0 - 3600000, amount: amount, acct: acct, plan: plan)
        ..review = review;

  group('deleting a category', () {
    test('its entries move to Other and a bill forgets it', () {
      m.txns.add(spend('a', 5000));
      app.s.tasks = [Task(id: 'k', title: 'Groceries', cat: app.s.lines.first.id, mcat: 'food')];
      m.plans.add(Plan(id: 'p', name: 'Trip', color: '#000000', start: t0, cats: ['food', 'other']));

      app.deleteMCat('food');

      expect(m.cats.any((c) => c.id == 'food'), isFalse);
      expect(m.txns.single.cat, m.fallbackCat);
      expect(app.s.tasks.single.mcat, '');
      expect(m.plans.single.cats, ['other']);
    });

    test('the last spending category can’t be deleted', () {
      m.cats.removeWhere((c) => !c.income && c.id != 'other');
      app.deleteMCat('other');
      expect(m.cats.where((c) => !c.income).single.id, 'other');
    });

    test('UNDO brings it and its entries back', () {
      m.txns.add(spend('a', 5000));
      app.deleteMCat('food');
      app.toast!.action!.fn(); // UNDO
      expect(app.s.money.cats.any((c) => c.id == 'food'), isTrue);
      expect(app.s.money.txns.single.cat, 'food');
    });
  });

  group('deleting an account', () {
    test('its entries stay, pointing nowhere; the default moves on', () {
      m.txns
        ..add(spend('a', 5000))
        ..add(
          Txn(
            id: 't',
            title: 'Pay card',
            cat: 'other',
            at: t0,
            amount: 2000,
            type: 'transfer',
            acct: 'card',
            to: 'bank',
          ),
        );
      app.s.tasks = [Task(id: 'k', title: 'Rent', cat: app.s.lines.first.id, acct: 'bank')];

      app.deleteAccount('bank');

      expect(m.accounts.map((a) => a.id), ['card']);
      expect(m.txns.length, 2, reason: 'entries are kept, in spending and reports');
      expect(m.txns.first.acct, '');
      expect(m.txns.last.to, '');
      expect(app.s.tasks.single.acct, '');
      expect(m.defaultAcct, 'card');
    });
  });

  group('updating a balance', () {
    test('logs the difference as a balance update, not as spending', () {
      m.txns.add(spend('a', 5000)); // bank: 1,000.00 − 50.00 = 950.00
      expect(app.balancesNow()['bank'], 95000);

      app.updateBalance('bank', 90000);

      final adj = m.txns.last;
      expect(adj.type, 'adjust');
      expect(adj.amount, -5000);
      expect(adj.isSpend, isFalse);
      expect(app.balancesNow()['bank'], 90000);
      expect(app.stats().spent, 5000, reason: 'only the real spend counts');
    });

    test('nothing to do when it already matches', () {
      app.updateBalance('bank', 100000);
      expect(m.txns, isEmpty);
      expect(app.toast?.text, 'Balance already matches');
    });
  });

  test('deleting a goal takes its own moves with it, and only those', () {
    m.goals.add(Goal(id: 'g', name: 'Laptop', color: '#00aa00', target: 8000000));
    m.txns
      ..add(Txn(id: 's', title: 'Saved', cat: 'other', at: t0, amount: 10000, type: 'save', acct: 'bank', goal: 'g'))
      ..add(spend('a', 3000)..goal = 'g');

    app.deleteGoal('g');

    expect(m.goals, isEmpty);
    expect(m.txns.map((t) => t.id), ['a'], reason: 'the money moved into it goes; the spend stays');
    expect(m.txns.single.goal, '');
  });

  test('deleting a trip budget leaves its spends, untagged', () {
    m.plans.add(Plan(id: 'p', name: 'Goa', color: '#000000', start: t0 - 86400000));
    m.txns.add(spend('a', 3000, plan: 'p'));
    app.deletePlan('p');
    expect(m.plans, isEmpty);
    expect(m.txns.single.plan, '');
  });

  test('saving a trip budget adds it, then saves over it', () {
    final p = Plan(id: 'p', name: 'Goa', color: '#000000', start: t0, amount: 1500000);
    app.savePlan(p);
    expect(app.toast?.text, 'Budget added');
    app.savePlan(p.copy()..amount = 2000000);
    expect(m.plans.single.amount, 2000000);
    expect(app.toast?.text, 'Budget saved');
  });

  test('reviewing: one at a time, or all with UNDO', () {
    m.txns
      ..add(spend('a', 100, review: true))
      ..add(spend('b', 200, review: true))
      ..add(spend('c', 300, review: true));
    app.markReviewed('a');
    expect(m.txns.where((t) => t.review).length, 2);
    app.markAllReviewed();
    expect(app.toast?.text, '2 marked reviewed');
    expect(m.txns.where((t) => t.review), isEmpty);
    app.toast!.action!.fn(); // UNDO
    expect(app.s.money.txns.where((t) => t.review).length, 2);
  });

  test('Money tab sections: hide, move and reset', () {
    final first = m.sections.first.id;
    app.setSection(first, false);
    expect(m.sections.first.on, isFalse);
    app.moveSection(0, m.sections.length - 1);
    expect(m.sections.last.id, first);
    app.resetSections();
    expect(m.sections.first.id, first);
    expect(m.sections.every((s) => s.on == defaultSections().firstWhere((d) => d.id == s.id).on), isTrue);
  });

  test('the month arrows step whole budget months', () {
    app.setMoneyMonth(t0);
    final start = app.moneyMonth;
    app.shiftMonth(-1);
    expect(DateTime.fromMillisecondsSinceEpoch(app.moneyMonth), DateTime(2026, 11));
    app.shiftMonth(1);
    expect(app.moneyMonth, start);
  });
}
