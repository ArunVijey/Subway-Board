// Quick add templates: keeping them (in settings.extra) and dropping one on a day.
part of 'store.dart';

mixin _StoreTemplates on _AppStateBase, _StoreMoney {
  List<Template> get templates => templatesFrom(s.settings.extra[kTemplatesKey]);

  void _putTemplates(List<Template> list) {
    if (list.isEmpty) {
      s.settings.extra.remove(kTemplatesKey);
    } else {
      s.settings.extra[kTemplatesKey] = [for (final t in list) t.toJson()];
    }
    _prefsChanged();
  }

  /// Keeps [items] as a new template. False, with a toast, when it can't.
  bool addTemplate(String name, List<TplItem> items) {
    final clean = cleanTemplateName(name);
    final list = templates;
    if (clean.isEmpty || items.isEmpty) return false;
    if (list.length >= kMaxTemplates) {
      showToast('$kMaxTemplates templates is the most · delete one first');
      return false;
    }
    _putTemplates([...list, Template(id: uid(), name: clean, items: items.take(kMaxTemplateItems).toList())]);
    showToast(items.length > kMaxTemplateItems ? 'Template saved · first $kMaxTemplateItems items' : 'Template saved');
    return true;
  }

  void renameTemplate(String id, String name) {
    if (cleanTemplateName(name).isEmpty) return;
    _putTemplates([for (final t in templates) t.id == id ? t.renamed(name) : t]);
  }

  /// Settings aren't in [UndoSnap], so this has its own UNDO: the template
  /// goes back where it was.
  void deleteTemplate(String id) {
    final list = templates;
    final at = list.indexWhere((t) => t.id == id);
    if (at < 0) return;
    final gone = list.removeAt(at);
    _putTemplates(list);
    showToast(
      'Template deleted',
      ToastAction('UNDO', () {
        final now = templates;
        if (now.any((t) => t.id == id) || now.length >= kMaxTemplates) return;
        _putTemplates(now..insert(at.clamp(0, now.length), gone));
        showToast('Undone');
      }),
    );
  }

  /// Adds [items] on [day] (YYYY-MM-DD) as one edit: a single UNDO takes all
  /// of it off again.
  void applyTemplateItems(String name, List<TplItem> items, String day) {
    if (items.isEmpty) return;
    final sn = snap();
    final spends = <(Txn, MonthStats)>[];
    for (final i in items) {
      switch (i.kind) {
        case TplKind.event:
          final ev = templateEvent(i, day, s);
          if (i.todo) {
            final t = _templateTask(i, day);
            ev.task = t.id;
            s.tasks.add(t);
          }
          s.events = [...s.events, ev];
        case TplKind.task:
          s.tasks.add(_templateTask(i, day));
        case TplKind.spend:
          final t = _templateTxn(i, day);
          spends.add((t, stats(cycleMonth(t.at, startDay: moneyPrefs.budgetStartDay))));
      }
    }
    s.money.txns.addAll([for (final (t, _) in spends) t]);
    if (items.any((i) => i.kind == TplKind.event)) sel = day;
    final n = items.length;
    commit(sn, '$name added · $n ${n == 1 ? 'item' : 'items'} · ${dueLabel(day, nowMs()).toLowerCase()}');
    // One heads-up per category, against the figures from before any of it.
    final seen = <String>{};
    for (final (t, before) in spends) {
      if (seen.add(t.cat)) _budgetAlert(t, before);
    }
  }

  Task _templateTask(TplItem i, String day) {
    final m = s.money;
    final bill = i.amount > 0;
    final t = Task(
      id: uid(),
      title: i.title,
      cat: templateLineId(i, s),
      due: day,
      time: i.time,
      amount: i.amount,
      mcat: bill ? templateCatId(i, m, (title) => titleMemory().guess(title).cat) : '',
      acct: bill && m.acctOf(i.acct)?.archived == false ? i.acct : '',
    );
    applyDefaultTaskReminder(t);
    return t;
  }

  Txn _templateTxn(TplItem i, String day) {
    final m = s.money;
    final cat = templateCatId(i, m, (title) => titleMemory().guess(title).cat);
    bool live(String id) => m.acctOf(id)?.archived == false;
    var acct = i.acct;
    if (!live(acct)) acct = titleMemory().acctFor(i.title, cat, fallbackAcct: moneyPrefs.defaultSpendAcct);
    if (!live(acct)) acct = live(effectiveSpendAcct) ? effectiveSpendAcct : '';
    final now = nowMs();
    return Txn(
      id: uid(),
      title: i.title,
      cat: cat,
      at: day == dstr(now) ? now : dms(day) + 13 * kHour,
      amount: i.amount,
      acct: acct,
      excluded: i.excluded,
    );
  }
}
